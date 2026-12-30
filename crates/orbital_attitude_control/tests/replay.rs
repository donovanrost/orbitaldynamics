use orbital_foundation_rotation::{Reference, Vector3};
mod support;
use orbital_attitude_control::*;
use support::*;

fn exact(at: &str, field: &str, actual: &[f64], expected: &[f64]) {
    assert_eq!(actual.len(), expected.len(), "{at} {field}");
    for (i, (a, b)) in actual.iter().zip(expected).enumerate() {
        assert_eq!(
            a.to_bits(),
            b.to_bits(),
            "{at} {field}[{i}] actual {a:?} expected {b:?}"
        );
    }
}
fn norm(Vector3([x, y, z]): Vector3) -> f64 {
    (x * x + y * y + z * z).sqrt()
}
fn close(at: &str, field: &str, a: f64, b: f64) {
    assert!(
        (a - b).abs() <= 1e-8 + 1e-9 * b.abs(),
        "{at} {field} actual {a:?} ({:x}) expected {b:?} ({:x})",
        a.to_bits(),
        b.to_bits()
    );
}

#[derive(Clone, Default)]
struct Stats {
    clips: [[f64; 2]; 3],
    peak: f64,
    momentum: f64,
}
// Independent magnitude-domain oracle for the corpus curves (flat up to
// the knee, then linear). The histories record only aggregate clip counts.
fn causes(w: &Wheel<'_>, h: f64, u: f64, dt: f64) -> Clips {
    let rated = u.abs().min(w.rated_nm);
    let initial = h * u.signum();
    let reach = (initial + rated * dt).min(w.capacity_nms);
    let bound = match w.curve {
        [] => w.rated_nm,
        [.., (knee, top), (last, bottom)] => {
            let fraction = ((reach / w.rotor_kg_m2 - knee) / (last - knee)).clamp(0., 1.);
            top - (top - bottom) * fraction
        }
        _ => unreachable!(),
    };
    Clips {
        rating: u.abs() > rated,
        envelope: rated > bound,
        momentum: rated.min(bound) > (w.capacity_nms - initial) / dt,
    }
}

fn replay(name: &str) -> usize {
    let case = Case::load(name);
    let wheels = case.wheels();
    let cfg = case.config(&wheels).unwrap();
    if case.gains.is_none() && case.open.is_none() {
        assert!(matches!(name, "free" | "gyrostat" | "bias"));
        return 0;
    }
    let n = wheels.len();
    let mut stats = vec![Stats::default(); n];
    let mut stage = vec![Staged::default(); n];
    let mut out = Output::new(n);
    for (i, row) in case.rows.iter().enumerate() {
        let at = format!("{name} sample {i}");
        let interval = case.interval(i);
        let reference = row.reference.map(decode_reference);
        let demand = match &reference {
            Some(r) => Demand::Track(r),
            None => Demand::OpenLoop(case.open.as_ref().unwrap()),
        };
        let terminal = i + 1 == case.rows.len();
        let prev = terminal.then(|| out.clone());
        let obs = prepare(
            &cfg,
            &row.estimate,
            demand,
            &row.feedback,
            interval,
            out.held(true),
        )
        .and_then(|p| p.evaluate(&mut stage))
        .unwrap_or_else(|e| panic!("{at}: {e:?}"));
        let stored: [f64; 3] = std::array::from_fn(|k| {
            wheels
                .iter()
                .zip(&row.feedback)
                .fold(0., |sum, (w, h)| sum + w.axis_body.0[k] * h)
        });
        exact(&at, "stored", &obs.stored_nms.0, &stored);
        exact(&at, "command", &out.command.0, &row.command.0);
        exact(&at, "reaction", &out.reaction.0, &row.reaction.0);
        exact(&at, "requested", &out.requested, &row.requested);
        exact(&at, "limited", &out.limited, &row.limited);
        assert_eq!(obs.tracking.is_some(), reference.is_some(), "{at}");
        if let Some(e) = obs.tracking {
            close(
                &at,
                "angle",
                (2. * norm(e.vector).atan2(e.abs_scalar)).to_degrees(),
                row.angle,
            );
            close(&at, "rate", norm(e.delta_rate).to_degrees(), row.rate);
            assert_eq!(
                e.half_turn,
                i == 0 && matches!(name, "tie" | "negative_initial" | "negative_reference"),
                "{at}"
            );
            if i == 0
                && matches!(
                    name,
                    "tie" | "negative_initial" | "negative_reference" | "before_pi" | "after_pi"
                )
            {
                assert_eq!(
                    e.negated,
                    matches!(name, "negative_initial" | "negative_reference" | "after_pi"),
                    "{at}"
                );
            }
        }
        if let Some(prev) = prev {
            assert_eq!(obs.status, Status::Terminal, "{at}");
            assert_eq!(prev.clips, out.clips, "{at}");
            let bits =
                |e: Option<Envelope>| e.map(|e| [e.reach_rad_s.to_bits(), e.bound_nm.to_bits()]);
            assert!(
                prev.trace
                    .into_iter()
                    .map(bits)
                    .eq(out.trace.iter().copied().map(bits)),
                "{at}"
            );
        } else {
            assert_eq!(
                obs.status,
                Status::Commanded {
                    hold_s: interval.hold_s
                },
                "{at}"
            );
        }
        for (k, s) in stats.iter_mut().enumerate() {
            s.momentum = s.momentum.max(row.feedback[k].abs());
            if let Status::Commanded { hold_s } = obs.status {
                let c = out.clips[k];
                assert_eq!(
                    c,
                    causes(&wheels[k], row.feedback[k], row.requested[k], hold_s),
                    "{at} wheel {k}"
                );
                for (total, flag) in s.clips.iter_mut().zip([c.rating, c.envelope, c.momentum]) {
                    if flag {
                        total[0] += 1.;
                        total[1] += hold_s;
                    }
                }
                s.peak = s.peak.max(out.limited[k].abs());
                let next = (row.feedback[k] + out.limited[k] * hold_s)
                    .clamp(-wheels[k].capacity_nms, wheels[k].capacity_nms);
                exact(
                    &at,
                    &format!("next momentum wheel {k}"),
                    &[next],
                    &[case.rows[i + 1].feedback[k]],
                );
            }
        }
    }
    assert_eq!(case.summary().len(), n);
    for (k, (s, w)) in stats.iter().zip(case.summary()).enumerate() {
        let at = format!("{name} summary wheel {k}");
        for (key, total) in ["torque", "envelope", "momentum"].into_iter().zip(s.clips) {
            exact(&at, key, &total, &w[key].numbers());
        }
        for (key, v) in [
            ("peak_torque_nm", s.peak),
            ("peak_momentum_nms", s.momentum),
            ("margin_nms", wheels[k].capacity_nms - s.momentum),
        ] {
            exact(&at, key, &[v], &[w[key].number()]);
        }
    }
    case.rows.len()
}

#[test]
fn frozen_controller_samples() {
    let names = [
        "free",
        "bias",
        "gyrostat",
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
    ];
    assert_eq!(names.into_iter().map(replay).sum::<usize>(), 51);
    assert_eq!(replay("acquisition_6"), 301);
    for name in ["above_bound", "unstable"] {
        let case = Case::load(name);
        assert_eq!(
            case.config(&case.wheels()).unwrap_err(),
            ConfigError::Gains,
            "{name}"
        );
    }
}

#[test]
#[ignore = "release host benchmark"]
fn recorded_cost() {
    use orbital_attitude_wheel_plant::Plant;
    use std::{
        hint::black_box,
        mem::{align_of, size_of},
        time::Instant,
    };
    fn layout<T>() {
        println!(
            "{} {}/{}",
            std::any::type_name::<T>(),
            size_of::<T>(),
            align_of::<T>()
        );
    }
    layout::<Estimate>();
    layout::<Reference>();
    layout::<Prepared>();
    layout::<Held>();
    layout::<Staged>();
    layout::<Observation>();
    layout::<Plant>();
    for name in ["tie", "acquisition_6", "reversal"] {
        let case = Case::load(name);
        let wheels = case.wheels();
        let cfg = case.config(&wheels).unwrap();
        let mut stage = vec![Staged::default(); wheels.len()];
        let mut out = Output::new(wheels.len());
        let repeats = 500_000_usize.div_ceil(case.rows.len());
        let count = repeats * case.rows.len();
        let mut times = [0.; 8];
        for time in &mut times {
            let start = Instant::now();
            for _ in 0..repeats {
                for (i, row) in black_box(&case.rows).iter().enumerate() {
                    let r = row.reference.map(decode_reference);
                    let demand = match &r {
                        Some(r) => Demand::Track(r),
                        None => Demand::OpenLoop(case.open.as_ref().unwrap()),
                    };
                    let p = prepare(
                        &cfg,
                        &row.estimate,
                        demand,
                        &row.feedback,
                        case.interval(i),
                        out.held(false),
                    )
                    .unwrap();
                    black_box((p.evaluate(&mut stage).unwrap(), &out));
                }
            }
            *time = start.elapsed().as_secs_f64() * 1e9 / count as f64;
        }
        times[1..].sort_by(f64::total_cmp);
        println!("{name} {count} ns/sample {:?}", &times[1..]);
    }
}
