// Transitional comparison against the unchanged ground implementation.
#[path = "../../control/tests/support/mod.rs"]
mod support;
use super::*;
use orbital_attitude_control as portable;
use std::{hint::black_box, time::Instant};
use support::{Case, Output};

fn triple([x, y, z]: V) -> Triple {
    (x, y, z)
}
fn legacy(case: &Case) -> (Model, Settings) {
    let [a, b, c] = case.inertia.map(triple);
    let m = Model {
        j: (a, b, c),
        inverse: Default::default(),
        gravity_gradient: false,
        drag: false,
        srp: false,
        bias_nm: Default::default(),
        mu_km3_s2: 0.,
        radius_km: 0.,
        plates: vec![],
        wheels: case
            .wheels()
            .iter()
            .map(|w| Wheel {
                axis: triple(w.axis),
                allocation: triple(w.allocation),
                cap: w.capacity_nms,
                rated: w.rated_nm,
                rotor: w.rotor_kg_m2,
                curve: w.curve.to_vec(),
            })
            .collect(),
    };
    let s = Settings {
        epoch: 0.,
        duration_s: 0.,
        step_s: 1.,
        tick_s: 1.,
        tape_step_s: 1.,
        ticks: 0,
        outputs: 0,
        stride: 1,
        diagnostics: true,
        settle_s: 0.,
        max_steps: 0,
        max_step_s: 0.,
        min_step_s: 0.,
        rtol: 0.,
        atol_q: 0.,
        atol_rate: 0.,
        atol_impulse: 0.,
        wn: case.gains.map_or(0., |g| g.omega_n),
        zeta: case.gains.map_or(0., |g| g.zeta),
        command: case.open.clone().unwrap_or_default(),
    };
    (m, s)
}

fn increment(total: &mut (usize, f64), clip: bool, dt: f64) {
    if clip {
        total.0 += 1;
        total.1 += dt;
    }
}

fn measure(case: &Case, shared: bool, trace: bool) -> f64 {
    let (model, settings) = legacy(case);
    let wheels = case.wheels();
    let n = wheels.len();
    let cfg = case.config(&wheels).unwrap();
    let mut state = Control::new(case.rows[0].feedback.clone());
    let mut out = Output::new(n);
    let mut stage = vec![portable::Staged::default(); n];
    let rounds = 500_000 / case.rows.len();
    let start = Instant::now();
    for _ in 0..rounds {
        state.h.copy_from_slice(&case.rows[0].feedback);
        for (i, row) in case.rows.iter().enumerate() {
            let row = black_box(row);
            let interval = case.interval(i);
            let dt = interval.hold_s;
            if shared {
                for (k, w) in wheels.iter().enumerate() {
                    let h = (state.h[k] + out.limited[k] * interval.elapsed_s)
                        .clamp(-w.capacity_nms, w.capacity_nms);
                    state.h[k] = h;
                    let stats = &mut state.limits[k];
                    stats.peak_momentum_nms = stats.peak_momentum_nms.max(h.abs());
                    stats.margin_nms = w.capacity_nms - stats.peak_momentum_nms;
                }
                let reference = row.reference.map(portable::Reference::from);
                let demand = match &reference {
                    Some(r) => portable::Demand::Track(r),
                    None => portable::Demand::OpenLoop(&settings.command),
                };
                let obs = portable::prepare(
                    &cfg,
                    &row.estimate,
                    demand,
                    &state.h,
                    interval,
                    out.held(trace),
                )
                .unwrap()
                .evaluate(&mut stage)
                .unwrap();
                if let Some(error) = obs.tracking {
                    state.angle = 2. * norm(error.vector).atan2(error.abs_scalar).to_degrees();
                    state.rate_error = norm(error.delta_rate).to_degrees();
                }
                state.stored = obs.stored_nms;
                if let portable::Status::Commanded { hold_s } = obs.status {
                    for (k, stats) in state.limits.iter_mut().enumerate() {
                        let c = out.clips[k];
                        increment(&mut stats.torque, c.rating, hold_s);
                        increment(&mut stats.envelope, c.envelope, hold_s);
                        increment(&mut stats.momentum, c.momentum, hold_s);
                        stats.peak_torque_nm = stats.peak_torque_nm.max(out.limited[k].abs());
                    }
                }
                black_box(&out);
            } else {
                let mut y = [0.; 10];
                y[..4].copy_from_slice(&row.estimate.attitude);
                y[4..7].copy_from_slice(&row.estimate.body_rate);
                state.update(&model, interval.elapsed_s);
                state.tick(&model, &settings, y, row.reference, dt);
            }
            black_box(&state);
        }
    }
    let elapsed = start.elapsed().as_secs_f64() * 1e9 / (rounds * case.rows.len()) as f64;
    let last = case.rows.last().unwrap();
    if shared {
        assert_eq!(out.command, last.command);
        assert_eq!(out.reaction, last.reaction);
        assert_eq!(out.requested, last.requested);
        assert_eq!(out.limited, last.limited);
    } else {
        assert_eq!(state.command, last.command);
        assert_eq!(state.reaction, last.reaction);
        assert_eq!(state.requested, last.requested);
        assert_eq!(state.applied, last.limited);
    }
    assert!((state.angle - last.angle).abs() < 1e-8 && (state.rate_error - last.rate).abs() < 1e-8);
    for (stats, w) in state.limits.iter().zip(case.summary()) {
        assert_eq!(stats.peak_torque_nm, w["peak_torque_nm"].number());
    }
    elapsed
}

#[test]
#[ignore = "release comparison, run alone"]
fn controller_cost() {
    for name in ["tie", "acquisition_6", "reversal"] {
        let case = Case::load(name);
        for trace in [false, true] {
            let mut pairs = vec![];
            for i in 0..8 {
                let first = i % 2 == 0;
                let a = measure(&case, first, trace);
                let b = measure(&case, !first, trace);
                if i > 0 {
                    pairs.push(if first { (b, a) } else { (a, b) })
                }
            }
            println!("{name} trace={trace} (legacy, portable) ns/sample {pairs:.2?}");
        }
    }
}
