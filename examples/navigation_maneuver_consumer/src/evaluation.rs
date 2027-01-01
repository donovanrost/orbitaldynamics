//! Post-decision checks. Only this module reads the synthetic trajectory.
use crate::{
    FLOW, Failure, Report, dense,
    design::*,
    navigation::{Event, Nav, apply},
};
use orbital_estimation_navigation::{Prior, Scratch, State, Status};
use std::array::from_fn;

pub fn navigation(events: &[Event]) {
    let mut nav = Nav::gnss_minute();
    let mut scratch = Scratch::default();
    let mut expected = include_str!("../expected.txt")
        .lines()
        .filter(|l| l.starts_with("expiry "));
    for (i, event) in events.iter().enumerate() {
        let mut coast = nav;
        let result = apply(&mut nav, event, &mut scratch);
        let e = nav.estimate().unwrap();
        let p = e.orbit;
        let tag = nav.tag();
        if result.status == Status::Accepted {
            let Event::Tick(t, Some(f)) = event else {
                panic!()
            };
            coast.step(*t, None, &mut scratch);
            dense::verify(&coast.estimate().unwrap().orbit, f, e);
            assert!(result.nis.unwrap() <= 20.06);
        }
        let nis = |n: Option<f64>| n.map_or_else(|| "-".into(), |v| format!("{v:?}"));
        let values = p
            .state
            .into_iter()
            .chain(p.factor)
            .map(|x| format!("{x:?}"))
            .collect::<Vec<_>>()
            .join(" ");
        let row = format!(
            "expiry {i} {:?} {} {:?} {:?} {} {} {} {} {:?} {} {} {} {} {} {} {values}",
            result.status,
            nis(result.nis),
            tag.source,
            tag.quality,
            tag.sample.0,
            tag.valid_through.0,
            e.version,
            e.valid,
            e.outcome.status,
            nis(e.outcome.nis),
            p.tag,
            p.last_accepted,
            e.accepted,
            e.rejected,
            e.missing
        );
        assert_eq!(row, expected.next().unwrap());
    }
    assert!(expected.next().is_none());
}

fn derivative([x, y, z, vx, vy, vz]: State) -> State {
    let r2 = x * x + y * y + z * z;
    let c = -MU / (r2 * r2.sqrt());
    let q = 1.5 * J2 * RE * RE / r2;
    let xy = 1. + q * (1. - 5. * z * z / r2);
    [vx, vy, vz, c * x * xy, c * y * xy, c * z * (xy + 2. * q)]
}

fn coast(mut x: State, dv: Vector, n: usize) -> Vector {
    let h = TIME / n as f64;
    for i in 0..3 {
        x[i + 3] += dv[i];
    }
    for _ in 0..n {
        let stage = |k: State, f: f64| derivative(from_fn(|i| x[i] + h * f * k[i]));
        let a = derivative(x);
        let b = stage(a, 0.5);
        let c = stage(b, 0.5);
        let d = stage(c, 1.);
        x = from_fn(|i| x[i] + h * (a[i] + 2. * b[i] + 2. * c[i] + d[i]) / 6.);
    }
    x[..3].try_into().unwrap()
}

fn cross([a, b, c]: Vector, [d, e, f]: Vector) -> Vector {
    [b * f - c * e, c * d - a * f, a * e - b * d]
}
fn distance(a: Vector, b: Vector) -> f64 {
    norm(from_fn(|i| a[i] - b[i]))
}

fn diagnostics(p: Prior, dv: Vector, goal: f64, verbose: bool) {
    let gps = p.tag / 1_000_000_000;
    let epoch = include_str!("epochs.txt")
        .lines()
        .find(|line| line.starts_with(&format!("{gps} ")))
        .unwrap();
    let utc = epoch
        .split_whitespace()
        .nth(1)
        .unwrap()
        .parse::<i64>()
        .unwrap();
    assert_eq!(gps - utc, 18);
    let mut fields = include_str!("../full_force_pv.csv")
        .lines()
        .find(|l| l.starts_with(&format!("{utc},")))
        .unwrap()
        .split(',')
        .skip(1);
    let truth: State = from_fn(|_| fields.next().unwrap().parse().unwrap());
    let mut white = [0.; 6];
    let mut projected = [0.; 6];
    for i in 0..6 {
        let l = &p.factor[i * (i + 1) / 2..];
        white[i] = (p.state[i] - truth[i] - (0..i).map(|j| l[j] * white[j]).sum::<f64>()) / l[i];
        let h = if i < 3 { 1e-3 } else { 1e-6 };
        let radius = |delta| {
            let mut x = p.state;
            x[i] += delta;
            norm(propagate(x, dv).position_km)
        };
        let g = (radius(h) - radius(-h)) / (2. * h);
        for j in 0..=i {
            projected[j] += g * l[j];
        }
    }
    let nees = white.iter().map(|v| v * v).sum::<f64>();
    let sigma = projected.iter().map(|v| v * v).sum::<f64>().sqrt();
    let miss = norm(coast(truth, dv, 900)) - goal;
    assert!(nees.is_finite() && sigma.is_finite() && sigma > 0. && miss.is_finite());
    if verbose {
        eprintln!(
            "GPS {gps} UTC {utc} NEES {nees} sigma_km {sigma} realized_miss_km {miss} flagged {}",
            nees > 22.46 || miss.abs() > 3. * sigma
        );
    }
}

fn ledger(name: &str, u: f64, b: &Report) {
    let [first, row] = b.rows.as_slice() else {
        panic!()
    };
    let prior = if name == "exhausted" { 69.99 } else { 1. };
    assert_eq!(
        (first.mass_before_kg, first.charged_kg, first.failure),
        (100., prior, None)
    );
    assert_eq!(first.checks.len(), 4);
    let before = 100. - prior;
    let exhaust = 220. * 10_f64.to_radians().cos() * 9.80665;
    let needed = before - before / (1000. * u / exhaust).exp();
    assert!((row.mass_before_kg - before).abs() < 1e-12);
    assert!((row.required_kg - needed).abs() < 1e-9);
    assert!((row.duration_s - needed / FLOW).abs() < 1e-9 / FLOW);
    assert_eq!(b.balance.floor_kg(), 29. + 1.);
    if name == "exhausted" {
        let Some(Failure::Exhausted {
            shortfall_kg,
            shortfall_m_s,
        }) = row.failure
        else {
            panic!()
        };
        assert!((shortfall_kg - (needed - (before - 30.))).abs() < 1e-9);
        assert!((shortfall_m_s - (1000. * u - exhaust * (before / 30.).ln())).abs() < 1e-9);
        assert_eq!(row.charged_kg, 0.);
        assert!(row.checks.is_empty());
        assert_eq!(b.balance, first.after);
    } else {
        let duty = name == "duty";
        assert_eq!(row.failure, duty.then_some(Failure::Limit));
        assert_eq!(row.checks.len(), 4);
        for check in &row.checks {
            assert_eq!(check.duty_cycle, duty.then_some(false));
            assert_eq!(check.qualified_impulse, Some(true));
            assert_eq!(
                (check.continuous_firing, check.minimum_impulse),
                (None, None)
            );
        }
        assert!((row.charged_kg - needed).abs() < 1e-9);
        assert!((b.balance.usable_kg() - (before - 30. - needed)).abs() < 1e-9);
    }
    assert!((b.balance.consumed_kg() - prior - row.charged_kg).abs() < 1e-9);
}

pub fn check(name: &str, p: Prior, goal: f64, d: &Design, b: Option<&Report>, verbose: bool) {
    let r = p.state[..3].try_into().unwrap();
    let v = p.state[3..].try_into().unwrap();
    let tangent = cross(cross(r, v), r);
    let vector = |u: f64| tangent.map(|x| x * u / norm(tangent));
    let low = norm(coast(p.state, vector(0.), 450));
    let high = norm(coast(p.state, vector(0.1), 450));
    assert!(low < 6800. && high > 6800. && high < 7100.);
    let &(u, residual, slope) = d.trials.last().unwrap();
    assert!(d.trials.iter().all(|t| t.2 > 0.));
    assert!(distance(vector(u), d.impulse) < 1e-14);
    let coarse = coast(p.state, d.impulse, 225);
    let medium = coast(p.state, d.impulse, 450);
    let fine = coast(p.state, d.impulse, 900);
    let error = distance(fine, medium);
    assert!(error < distance(medium, coarse) && error < 1e-6);
    assert!(distance(fine, propagate(p.state, d.impulse).position_km) < 1e-6);
    assert!((norm(fine) - goal - residual).abs() < 1e-6);
    if verbose {
        eprintln!("{name} bracket {low}..{high} slope {slope} halving_km {error}");
    }
    if name == "no-solution" {
        assert_eq!(u, 0.1);
        assert!(b.is_none() && residual < -TOL);
    } else {
        assert!(residual.abs() <= TOL && (norm(fine) - goal).abs() <= TOL);
        ledger(name, u, b.unwrap());
        diagnostics(p, d.impulse, goal, verbose);
    }
}
