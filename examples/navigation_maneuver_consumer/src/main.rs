//! Disconnected what-ifs. No admission or firing authority outside this example.
mod design;
mod evaluation;
mod navigation;
mod dense {
    include!("../dense.rs");
}

use design::{Design, TOL};
use navigation::{Event, Nav};
use orbital_foundation_estimate_tag::{Gps, Quality, Source};
use orbital_maneuver_design_budget::{
    Balance, Cost, Demand, Failure, Margin, Measure, Mode, OperatingPoint, Report, Unit, Vector3,
    replay,
};
use orbital_maneuver_design_targeting::Status;
use std::{fmt::Write, time::Instant};

const SYSTEM: &str = "33f1bac4a3e9cf4e2ad597afbc79dad96e91fe8156ac6c238ac21b17fba989e0";
const FLOW: f64 = 0.001854029478141688;
const CASES: [(&str, usize); 10] = [
    ("fresh", 2),
    ("exhausted", 2),
    ("boundary", 7),
    ("restart", 13),
    ("expired", 8),
    ("skipped", 2),
    ("early", 2),
    ("uninitialized", 0),
    ("no-solution", 2),
    ("duty", 2),
];

fn budget(name: &str, dv: f64) -> Report {
    let point = OperatingPoint::checked(
        3.939231012048832,
        216.65770566268574,
        FLOW,
        Vector3([1., 0., 0.]),
        f64::sqrt,
    )
    .unwrap();
    let units = (0..4)
        .map(|index| Unit {
            index,
            thrust_n: 1.,
            minimum_impulse_ns: Some(0.01),
            max_firing_s: Some(3000.),
            qualified_impulse_ns: Some(50000.),
            max_duty_fraction: Some(0.8),
        })
        .collect();
    let initial = Balance::checked(29. + 1., 71. - 1.).unwrap();
    let prior = if name == "exhausted" { 69.99 } else { 1. };
    let demands = [
        Demand {
            entry: 0,
            mode: 0,
            window_s: None,
            cost: Cost::Allocation {
                measure: Measure::Propellant(prior),
                margin: Margin::None,
            },
        },
        Demand {
            entry: 1,
            mode: 0,
            window_s: (name == "duty").then_some(1.),
            cost: Cost::Impulse {
                key: 0,
                before_kg: initial.mass_kg(),
                delta_v_m_s: dv * 1000.,
            },
        },
    ];
    replay(initial, &[Mode { point, units }], &demands, None).unwrap()
}

fn admit(nav: &Nav, now: Gps) -> Result<orbital_estimation_navigation::Prior, &'static str> {
    let tag = nav.tag();
    if tag.source != Source::RecordedEstimate {
        return Err("source");
    }
    match tag.quality {
        Quality::Missing => Err("missing"),
        Quality::Invalid => Err("invalid"),
        Quality::Valid if !tag.covers(now) => Err(if now < tag.sample { "early" } else { "stale" }),
        Quality::Valid => Ok(nav.estimate().unwrap().orbit),
    }
}

fn record(out: &mut String, name: &str, design: &Design, report: Option<&Report>) {
    let status = match design.status {
        Status::Converged => "converged",
        Status::BoundStall(ref ids) if ids == &[0] => "bound_stall",
        _ => panic!("unexpected solve {:?}", design.status),
    };
    writeln!(out, "{name} {status} {}", design.trials.len()).unwrap();
    for (u, residual, slope) in &design.trials {
        writeln!(out, "{name} trial {u:?} {residual:?} {slope:?}").unwrap();
    }
    if let Some(b) = report {
        let row = &b.rows[1];
        let (result, kg, speed) = match row.failure {
            None => ("pass", 0., 0.),
            Some(Failure::Exhausted {
                shortfall_kg,
                shortfall_m_s,
            }) => ("exhausted", shortfall_kg, shortfall_m_s),
            Some(Failure::Limit) => ("duty", 0., 0.),
        };
        writeln!(
            out,
            "{name} {result} {:?} {:?} {:?} {:?} {:?} {kg:?} {speed:?}",
            row.mass_before_kg,
            row.required_kg,
            row.charged_kg,
            row.after.usable_kg(),
            row.duration_s
        )
        .unwrap();
    }
}

fn run(events: &[Event], verbose: bool) -> (String, [u128; 5]) {
    let begin = Instant::now();
    let mut times = [0; 5];
    let mut out = format!("v1 bol {SYSTEM}\n");
    for (name, count) in CASES {
        let start = Instant::now();
        let nav = navigation::replay(&events[..count]);
        let tag = nav.tag();
        let now = match name {
            "early" => Gps(tag.sample.0 - 1),
            "skipped" => Gps(tag.valid_through.0 + 1),
            _ => tag.sample,
        };
        let admitted = admit(&nav, now);
        times[0] += start.elapsed().as_nanos();
        writeln!(
            out,
            "{name} gate {count} {} {} {} {}",
            tag.sample.0,
            tag.valid_through.0,
            now.0,
            admitted.as_ref().err().unwrap_or(&"valid")
        )
        .unwrap();
        let Ok(p) = admitted else { continue };
        let goal = if name == "no-solution" { 7100. } else { 6800. };
        let start = Instant::now();
        let design = design::solve(p.state, goal);
        times[1] += start.elapsed().as_nanos();
        let start = Instant::now();
        let report = (design.status == Status::Converged)
            .then(|| budget(name, design::norm(design.impulse)));
        times[2] += start.elapsed().as_nanos();
        let start = Instant::now();
        evaluation::check(name, p, goal, &design, report.as_ref(), verbose);
        times[3] += start.elapsed().as_nanos();
        record(&mut out, name, &design, report.as_ref());
    }
    times[4] = begin.elapsed().as_nanos();
    (out, times)
}

fn compare(trace: &str) {
    let expected = include_str!("trace.txt");
    assert_eq!(trace.lines().count(), expected.lines().count());
    for (a, b) in trace.lines().zip(expected.lines()) {
        let fields = |line: &str| {
            line.split_whitespace()
                .map(String::from)
                .collect::<Vec<_>>()
        };
        let (a, b) = (fields(a), fields(b));
        let tolerances: &[f64] = match b[1].as_str() {
            "trial" => &[
                2. * TOL / b[4].parse::<f64>().unwrap().abs(),
                2. * TOL,
                1e-5,
            ],
            "pass" | "duty" | "exhausted" => &[0., 1e-6, 1e-6, 1e-6, 1e-6 / FLOW, 1e-6, 1e-4],
            _ => {
                assert_eq!(a, b);
                continue;
            }
        };
        assert_eq!(a.len(), 2 + tolerances.len());
        assert_eq!(a[..2], b[..2]);
        for (i, t) in tolerances.iter().enumerate() {
            assert!(
                (a[i + 2].parse::<f64>().unwrap() - b[i + 2].parse::<f64>().unwrap()).abs() <= *t
            );
        }
    }
}

fn main() {
    let events = navigation::inputs();
    evaluation::navigation(&events);
    let (trace, _) = run(&events, true);
    print!("{trace}");
    if std::env::args().nth(1).as_deref() != Some("--emit") {
        compare(&trace)
    }
    assert_eq!(run(&events, false).0, trace);
    if std::env::var_os("REPLAY_TIME").is_some() {
        let samples: Vec<_> = (0..11)
            .map(|_| {
                let (result, t) = run(std::hint::black_box(&events), false);
                assert_eq!(result, trace);
                t
            })
            .collect();
        for (i, label) in ["navigation", "design", "budget", "evaluation", "total"]
            .iter()
            .enumerate()
        {
            let mut ns: Vec<_> = samples.iter().map(|t| t[i]).collect();
            ns.sort_unstable();
            eprintln!("{label} ns min/median/max {} {} {}", ns[0], ns[5], ns[10]);
        }
    }
}
