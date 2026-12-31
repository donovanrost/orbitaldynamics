//! Fixed-time, two-body transfer injection from a labelled J2000 estimate.
use orbital_astro_numerical::{Cartesian, Cursor, Gravity, Settings};
use orbital_foundation_estimate_tag::{Quality, Scenario, Source, TagV1};
use orbital_maneuver_design_targeting::{Action, Control, Row, Status, Trial, start};
use std::f64::consts::PI;

const MU: f64 = 398_600.4415;
const R: f64 = 6378.1363 + 191.3411;
const APOGEE: f64 = 6378.1363 + 35_781.34857;
const A: f64 = (R + APOGEE) / 2.0;
const EXHAUST_M_S: f64 = 300.0 * 9.80665;
const DRY_KG: f64 = 30.0;

struct Estimate {
    tag: TagV1<Scenario>,
    state: Cartesian,
}

fn coast(state: Cartesian, seconds: f64) -> Cartesian {
    let settings = Settings {
        abs_position_km: 1e-11,
        abs_velocity_km_s: 1e-14,
        rel: 1e-13,
        max_step_s: 30.,
        ..Settings::default()
    };
    Cursor::new(
        Gravity {
            mu_km3_s2: MU,
            zonal: None,
        },
        state,
        0.,
        seconds,
        settings,
        &[],
    )
    .unwrap()
    .sample(seconds)
    .unwrap()
}

fn injected(mut state: Cartesian, t: f64, n: f64) -> Cartesian {
    // At this equatorial ascending reference point RTN coincides with XYZ.
    state.velocity_km_s[1] += t;
    state.velocity_km_s[2] += n;
    state
}

fn evaluate(case: &str, state: Cartesian, x: &[f64], wet: f64) -> Option<Vec<Row>> {
    let (t, n) = match case {
        "stall" => (1., x[0]),
        "active" => (x[0], x[1]),
        _ => (x[0], 0.),
    };
    if wet * (-1000. * t.hypot(n) / EXHAUST_M_S).exp() < DRY_KG {
        return None;
    }
    if matches!(case, "rank" | "stall") {
        let z = |u| {
            let (t, n) = if case == "stall" { (t, u) } else { (u, n) };
            coast(injected(state, t, n), 60.).position_km[2]
        };
        let h = 1e-5;
        let derivative = (z(x[0] + h) - z(x[0] - h)) / (2. * h);
        let value = z(x[0]);
        // Reflection about the equator fixes z=0 and the in-plane partial.
        assert_eq!(value, 0.);
        assert_eq!(derivative == 0., case == "rank");
        let targets: &[f64] = if case == "rank" { &[1.] } else { &[1., -1.] };
        return Some(
            targets
                .iter()
                .map(|target| Row {
                    residual: value - target,
                    gradient: vec![derivative],
                })
                .collect(),
        );
    }
    // Energy is invariant between injection and the observation at 60 s.
    let v = state.velocity_km_s[1] + t;
    let a = 1. / (2. / state.position_km[0] - (v * v + n * n) / MU);
    let factor = 2. * a * a / MU;
    let mut gradient = vec![factor * v];
    if case == "active" {
        gradient.push(factor * n)
    }
    Some(vec![Row {
        residual: a - A,
        gradient,
    }])
}

fn verify_history(case: &str, history: &[(Vec<f64>, f64, Vec<usize>)]) {
    let expected: Vec<_> = include_str!("reference.txt")
        .lines()
        .map(|l| l.split_whitespace().collect::<Vec<_>>())
        .filter(|r| r[0] == case)
        .collect();
    assert_eq!(history.len(), expected.len());
    for ((x, residual, active), r) in history.iter().zip(expected) {
        let value = |i: usize| r[i].parse::<f64>().unwrap();
        assert!((x[0] - value(1)).abs() < 1e-8);
        assert!((x.get(1).copied().unwrap_or(0.) - value(2)).abs() < 1e-8);
        assert!((residual - value(3)).abs() < 1e-5);
        assert_eq!(*active, if r[4] == "1" { vec![1] } else { vec![] });
    }
}

fn verify_burn(state: Cartesian, t: f64, n: f64, wet: f64) -> f64 {
    let arrival = coast(injected(state, t, n), PI * (A.powi(3) / MU).sqrt());
    let norm = |v: [f64; 3]| v.iter().map(|x| x * x).sum::<f64>().sqrt();
    let radius = norm(arrival.position_km);
    assert!((radius - APOGEE).abs() < 1e-3);
    let speed = norm(arrival.velocity_km_s);
    assert!((1. / (2. / radius - speed * speed / MU) - A).abs() < 1e-5);
    let reference_speed = (MU / R).sqrt() * (2. * APOGEE / (R + APOGEE)).sqrt();
    let expected = (reference_speed.powi(2) - n * n).sqrt() - state.velocity_km_s[1];
    assert!((t - expected).abs() < 1e-8);
    if n == 0. {
        assert_eq!((1000. * t).round(), 2457.);
        // Arrival speed deficit only. No circularization burn is scheduled.
        assert_eq!((1000. * ((MU / APOGEE).sqrt() - speed)).round(), 1478.);
    }
    let used = -wet * (-1000. * t.hypot(n) / EXHAUST_M_S).exp_m1();
    assert!((wet - used - wet / ((1000. * expected.hypot(n) / EXHAUST_M_S).exp())).abs() < 1e-6);
    assert!(wet - used >= DRY_KG);
    used
}

fn run(case: &str, estimate: &Estimate) {
    assert_eq!(estimate.tag.source, Source::RecordedEstimate);
    assert!(estimate.tag.covers(Scenario(0)));
    let state = estimate.state;
    let wet = DRY_KG + if case == "dry" { 1e-6 } else { 70. };
    let t = Control {
        lower: 0.,
        upper: if case == "bound" { 2. } else { 3.14159 },
        scale: 1.,
        max_step: 0.5,
    };
    let n = Control {
        lower: -1.,
        upper: 0.1,
        ..t
    };
    let (controls, mut x, tols) = match case {
        "active" => (vec![t, n], vec![1., 0.1], vec![1e-5]),
        "rank" => (vec![t], vec![1.], vec![0.5]),
        "stall" => (vec![n], vec![0.], vec![0.5; 2]),
        "dry" => (vec![t], vec![1e-8], vec![1e-5]),
        "converged" => (
            vec![t],
            vec![(MU * (2. / R - 1. / A)).sqrt() - state.velocity_km_s[1]],
            vec![1e-5],
        ),
        _ => (vec![t], vec![1.], vec![1e-5]),
    };
    let limit = if matches!(case, "limit" | "converged") {
        0
    } else {
        16
    };
    let rows = evaluate(case, state, &x, wet).unwrap();
    let mut residual = rows[0].residual;
    let mut step = start(controls, tols, limit, x.clone(), rows).unwrap();
    let mut history = vec![];
    let status = loop {
        match step.action {
            Action::Done(status) => break status,
            Action::Evaluate(p) => {
                let trial = evaluate(case, state, p.point(), wet);
                let next = trial.as_ref().map(|r| r[0].residual);
                if trial.is_none() {
                    assert_eq!(case, "dry");
                    assert!(p.point()[0] * 1000. > EXHAUST_M_S * (wet / DRY_KG).ln());
                }
                step = p
                    .supply(trial.map_or(Trial::Failed { reportable: true }, Trial::Evaluated))
                    .unwrap();
                if let Some(a) = step.accepted.take() {
                    assert_eq!((a.rank, a.alpha), (1, 1.));
                    history.push((x, residual, a.active));
                    x = p.point().to_vec();
                    residual = next.unwrap();
                }
            }
        }
    };
    history.push((x.clone(), residual, vec![]));
    let (expected, attempts, evaluations) = match case {
        "dry" => (Status::InfeasibleTrial, 21, 1),
        "bound" => (Status::BoundStall(vec![0]), 3, 3),
        "rank" => (
            Status::RankDeficient {
                rank: 0,
                controls: vec![0],
            },
            1,
            1,
        ),
        "stall" => (Status::LineSearchStalled, 21, 21),
        "limit" => (Status::MaxIterations, 1, 1),
        "converged" => (Status::Converged, 1, 1),
        _ => (Status::Converged, 7, 7),
    };
    assert_eq!(status, expected);
    assert_eq!(
        (step.counts.attempts, step.counts.evaluations),
        (attempts, evaluations)
    );
    if matches!(case, "transfer" | "active") {
        verify_history(case, &history)
    }
    if case == "bound" {
        assert_eq!(x, [2.]);
    }
    let used = if status == Status::Converged {
        verify_burn(state, x[0], x.get(1).copied().unwrap_or(0.), wet)
    } else {
        0.
    };
    println!(
        "{case}: {status:?}, {attempts} attempts, {evaluations} evaluations, {x:?} km/s, {used} kg used"
    );
}

fn main() {
    let estimate = Estimate {
        tag: TagV1 {
            sample: Scenario(0),
            valid_through: Scenario(300_000_000_000),
            quality: Quality::Valid,
            source: Source::RecordedEstimate,
        },
        state: Cartesian {
            position_km: [R, 0., 0.],
            velocity_km_s: [0., (MU / R).sqrt(), 0.],
        },
    };
    for case in [
        "transfer",
        "dry",
        "bound",
        "rank",
        "stall",
        "limit",
        "converged",
        "active",
    ] {
        run(case, &estimate)
    }
}
