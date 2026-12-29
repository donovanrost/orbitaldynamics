//! Three arcs about principal axes. No ephemeris or sensor inputs are needed.
use orbital_attitude_simulation::*;

fn main() -> Result<(), Error> {
    let axes = [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]];
    // The pseudoinverse of an orthogonal wheel array is its transpose.
    let wheels = axes.map(|axis| Wheel {
        axis,
        allocation: axis,
        capacity_nms: 0.2,
        rated_nm: 0.04,
        rotor_kg_m2: 0.,
        curve: &[],
    });
    let model = Model {
        inertia_kg_m2: [[2., 0., 0.], [0., 3., 0.], [0., 0., 4.]],
        wheels: &wheels,
        plates: &[],
        bias_nm: [0.; 3],
        gravity_gradient: false,
        drag: false,
        srp: false,
        mu_km3_s2: 398600.4418,
        radius_km: 6378.1363,
    };
    let mut run = Run {
        epoch_s: 0.,
        duration_s: 1.25,
        step_s: 1.,
        initial: Initial {
            attitude: [1., 0., 0., 0.],
            body_rate_rad_s: [0.; 3],
            wheel_momentum_nms: &[0.; 3],
        },
        mode: Mode::Passive,
        orbit: None,
        solver: Solver::default(),
        diagnostics: true,
    };

    // Bias about X gives constant angular acceleration 0.01 / 2 rad/s².
    let biased = Model {
        bias_nm: [0.01, 0., 0.],
        ..model
    };
    let plan = run.prepare(&biased)?;
    let mut profile = Vec::with_capacity(plan.outputs());
    let coast = plan.simulate(|node, _| {
        profile.push(node);
        Ok(())
    })?;
    assert_eq!(profile.len(), 3);
    assert_eq!(profile[2].epoch_s, 1.25);
    assert!((coast.body_rate_rad_s[0] - 0.005 * 1.25).abs() < 1e-12);

    // The rotor gains momentum and the spacecraft receives the opposite impulse.
    run.mode = Mode::OpenLoop {
        tick_s: 1.,
        command_nm: &[0.05, 0., 0.],
    };
    let spin = run.prepare(&model)?.simulate(|_, d| {
        assert_eq!(d.unwrap().reaction_nm[0], -0.04);
        Ok(())
    })?;
    assert_eq!(spin.summary.wheels[0].torque, (2, 1.25));
    assert!((spin.body_rate_rad_s[0] + 0.025).abs() < 1e-12);

    // Fixed target 0.02 rad about X. Each row is q, spatial rate and
    // acceleration. Perfect state knowledge is a simulation assumption.
    let half = 0.01_f64;
    let references = [[half.cos(), half.sin(), 0., 0., 0., 0., 0., 0., 0., 0.]; 3];
    run.mode = Mode::IdealTracking {
        tick_s: 1.,
        gains: Gains {
            omega_n: 0.2,
            zeta: 1.,
        },
        references: Rows::Typed(&references),
        settle_s: 0.,
    };
    let tracking = run.prepare(&model)?.simulate(|node, d| {
        if node.epoch_s == 0. {
            let expected = 2. * 2. * 0.2_f64.powi(2) * half.sin();
            assert!((d.unwrap().reaction_nm[0] - expected).abs() < 1e-14);
        }
        Ok(())
    })?;
    assert_eq!(tracking.summary.error_samples, 3);
    assert!(tracking.summary.max_momentum_residual_nms < 1e-10);
    Ok(())
}
