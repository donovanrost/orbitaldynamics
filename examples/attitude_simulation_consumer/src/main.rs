//! Three arcs about principal axes. No ephemeris or sensor inputs are needed.
use orbital_attitude_simulation::*;
use orbital_foundation_rotation::{Quaternion, RadPerSec, RadPerSec2, Reference, Vector3};

fn main() -> Result<(), Error> {
    let axes = [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]];
    // The pseudoinverse of an orthogonal wheel array is its transpose.
    let wheels = axes.map(Vector3).map(|axis| Wheel {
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
        bias_nm: Vector3([0.; 3]),
        gravity_gradient: false,
        drag: false,
        srp: false,
        mu_km3_s2: 398600.4418,
        radius_km: 6378.1363,
    };
    let attitude = Quaternion([0.5; 4]);
    let rate = Vector3::ZERO;
    let mut run = Run {
        epoch_s: 0.,
        duration_s: 1.25,
        step_s: 1.,
        initial: Initial {
            attitude,
            body_rate_rad_s: rate,
            wheel_momentum_nms: &[0.; 3],
        },
        mode: Mode::Passive,
        orbit: None,
        solver: Solver::default(),
        diagnostics: true,
    };

    check_hold(&model, attitude, rate)?;
    let hold = run.prepare(&model)?.simulate(|node, _| {
        assert_eq!(node.attitude, attitude);
        assert_eq!(node.spatial_rate_deg_s, Vector3::ZERO);
        Ok(())
    })?;
    assert_eq!(hold.body_rate_rad_s, rate);

    // Start the principal-axis maneuvers aligned with the reference frame.
    run.initial.attitude = Quaternion([1., 0., 0., 0.]);

    // Bias about X gives constant angular acceleration 0.01 / 2 rad/s².
    let biased = Model {
        bias_nm: Vector3([0.01, 0., 0.]),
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
    assert!((coast.body_rate_rad_s.0[0] - 0.005 * 1.25).abs() < 1e-12);

    // The rotor gains momentum and the spacecraft receives the opposite impulse.
    run.mode = Mode::OpenLoop {
        tick_s: 1.,
        command_nm: &[0.05, 0., 0.],
    };
    let spin = run.prepare(&model)?.simulate(|_, d| {
        assert_eq!(d.unwrap().reaction_nm.0[0], -0.04);
        Ok(())
    })?;
    assert_eq!(spin.summary.wheels[0].torque, (2, 1.25));
    assert!((spin.body_rate_rad_s.0[0] + 0.025).abs() < 1e-12);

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
            assert!((d.unwrap().reaction_nm.0[0] - expected).abs() < 1e-14);
        }
        Ok(())
    })?;
    assert_eq!(tracking.summary.error_samples, 3);
    assert!(tracking.summary.max_momentum_residual_nms < 1e-10);
    Ok(())
}

// The fourth wheel is idle. Its momentum is a scalar in wheel order.
struct Array;
impl orbital_attitude_wheel_plant::Geometry for Array {
    fn inertia(&self) -> [f64; 3] {
        [2., 3., 4.]
    }
    fn axis(&self, i: usize) -> Vector3 {
        Vector3(std::array::from_fn(|j| f64::from(i.min(2) == j)))
    }
    fn capacity(&self, _: usize) -> f64 {
        0.2
    }
}

fn check_hold(model: &Model, attitude: Quaternion, rate: Vector3) -> Result<(), Error> {
    use orbital_attitude_control::{
        Capacity, Config, Demand, Estimate, Held, Interval, Spec, Staged, prepare,
    };
    use orbital_attitude_wheel_plant::Plant;
    let cfg = Config::new(
        Spec {
            inertia_kg_m2: model.inertia_kg_m2,
            wheels: model.wheels,
            period_s: 1.,
            gains: Some(Gains {
                omega_n: 0.2,
                zeta: 1.,
            }),
        },
        Capacity {
            wheels: 3,
            curve_points: 0,
        },
    )
    .map_err(Error::Configuration)?;
    let estimate = Estimate {
        attitude,
        body_rate: rate,
    };
    let target = Reference {
        attitude,
        rate_inertial_rad_s: RadPerSec::ZERO,
        acceleration_inertial_rad_s2: RadPerSec2::ZERO,
    };
    let mut torques = [0.; 4];
    let mut command = Vector3::ZERO;
    let mut reaction = Vector3::ZERO;
    prepare(
        &cfg,
        &estimate,
        Demand::Track(&target),
        &[0.; 3],
        Interval {
            elapsed_s: 0.,
            hold_s: 1.,
        },
        Held {
            command_nm: &mut command,
            predicted_reaction_nm: &mut reaction,
            requested_nm: &mut [0.; 3],
            limited_nm: &mut torques[..3],
            clips: &mut [Default::default(); 3],
            trace: None,
        },
    )?
    .evaluate(&mut [Staged::default(); 3])?;
    assert_eq!(torques, [0.; 4]);
    let mut plant = Plant {
        q: attitude,
        rate,
        h: [0.; 4],
    };
    plant.advance(&Array, torques, 1., 4, f64::sqrt, |_, actual, _| {
        assert_eq!(actual, reaction)
    });
    assert_eq!(
        (plant.q, plant.rate),
        (estimate.attitude, estimate.body_rate)
    );
    Ok(())
}
