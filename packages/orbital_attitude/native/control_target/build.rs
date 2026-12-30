#[allow(dead_code)]
#[path = "../../../../crates/orbital_attitude_control/tests/support/mod.rs"]
mod support;
#[path = "src/words.rs"]
mod words;
use orbital_attitude_control::*;
use std::{env, fmt::Write, fs, path::PathBuf};

fn main() {
    println!("cargo:rerun-if-changed=link.x");
    println!("cargo:rerun-if-changed=../../test/fixtures/dynamics_baseline");
    println!("cargo:rerun-if-changed=../../../../crates/orbital_attitude_control/tests");
    println!("cargo:rerun-if-changed=src/words.rs");

    let dir = PathBuf::from(env::var_os("OUT_DIR").unwrap());
    println!("cargo:rerun-if-env-changed=TICK_PROBE");
    let mut script = fs::read_to_string("link.x").unwrap();
    if env::var_os("TICK_PROBE").is_some() {
        script = script.replace("reset", "tick");
        println!("cargo:rustc-link-arg=--undefined=configure");
    }
    let path = dir.join("image.x");
    fs::write(&path, script).unwrap();
    println!("cargo:rustc-link-arg=-T{}", path.display());
    let mut source = String::from("static CASES: &[Case] = &[\n");
    let mut tape = Vec::new();
    for name in [
        "tie",
        "before_pi",
        "after_pi",
        "negative_initial",
        "negative_reference",
        "stable",
        "regulation",
        "nadir",
        "rated",
        "below_rating",
        "envelope",
        "below_envelope",
        "capacity",
        "tiny",
        "reversal",
        "acquisition_6",
    ] {
        let case = support::Case::load_from("../..", name);
        let wheels = case.wheels();
        let cfg = case.config(&wheels).unwrap();
        let n = wheels.len();
        let mut stage = vec![Staged::default(); n];
        let mut out = support::Output::new(n);
        // Rust literals for the small, immutable borrowed model. Rows and
        // expectations are little-endian u64 words, independent of Rust ABI.
        writeln!(
            source,
            "Case {{ spec: Spec {{ period_s: 1., gains: {:?}, allocation:Allocation{{rows_body:&{:?}}}, vehicle:Vehicle{{inertia_kg_m2: {:?}, wheels: &[",
            case.gains,case.allocation,case.inertia
        )
        .unwrap();
        for w in wheels.iter() {
            writeln!(source,"Wheel {{axis_body:{:?},capacity_nms:{:?},rated_nm:{:?},rotor_kg_m2:{:?},curve:&{:?}}},",w.axis_body,w.capacity_nms,w.rated_nm,w.rotor_kg_m2,w.curve).unwrap();
        }
        writeln!(
            source,
            "]}}}}, open: &{:?}, rows: {} }},",
            case.open.as_deref().unwrap_or_default(),
            case.rows.len()
        )
        .unwrap();
        for (i, r) in case.rows.iter().enumerate() {
            let interval = case.interval(i);
            let reference = r.reference.map(decode_reference);
            let demand = match &reference {
                Some(r) => Demand::Track(r),
                None => Demand::OpenLoop(case.open.as_ref().unwrap()),
            };
            let obs = prepare(
                &cfg,
                &r.estimate,
                demand,
                &r.feedback,
                interval,
                out.held(true),
            )
            .unwrap()
            .evaluate(&mut stage)
            .unwrap();
            for v in [interval.elapsed_s, interval.hold_s]
                .into_iter()
                .chain(r.estimate.attitude.0)
                .chain(r.estimate.body_rate.0)
                .chain(r.feedback.iter().copied())
                .chain(r.reference.into_iter().flatten())
            {
                tape.extend(v.to_le_bytes());
            }
            words::outputs(out.held(true), Some(obs), |v| tape.extend(v.to_le_bytes()));
        }
    }
    source.push_str("];\n");
    let history = support::Case::load_from("../..", "history_limit");
    writeln!(source, "static OVER: [Wheel;64] = [").unwrap();
    for w in history.wheels() {
        assert!(w.curve.is_empty());
        writeln!(
            source,
            "Wheel {{axis_body:{:?},capacity_nms:{:?},rated_nm:{:?},rotor_kg_m2:{:?},curve:&[]}},",
            w.axis_body, w.capacity_nms, w.rated_nm, w.rotor_kg_m2
        )
        .unwrap();
    }
    source.push_str("];\n");
    writeln!(
        source,
        "static OVER_ROWS: [Vector3;64] = {:?};",
        history.allocation
    )
    .unwrap();
    for line in
        include_str!("../../../../crates/orbital_attitude_control/tests/data/closed_loop.txt")
            .lines()
    {
        let row: Vec<_> = line
            .split_whitespace()
            .map(|s| u64::from_str_radix(s, 16).unwrap())
            .collect();
        tape.extend((row.len() as u64).to_le_bytes());
        for w in row {
            tape.extend(w.to_le_bytes());
        }
    }
    fs::write(dir.join("cases.rs"), source).unwrap();
    fs::write(dir.join("tape"), tape).unwrap();
}
