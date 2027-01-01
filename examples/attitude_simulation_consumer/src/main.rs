//! Built-in modes, external magnetic torque and a measured tracking loop.
mod magnetic;
mod measured;
use orbital_attitude_simulation::*;
use orbital_foundation_rotation::{Quaternion, RadPerSec, RadPerSec2, Reference, Vector3};

fn main() -> Result<(), Error> {
    measured::run()?;
    let axes = [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.], [0., 0., 1.]];
    // Two coaxial Z rotors split the axial command equally.
    let wheels = axes.map(Vector3).map(|axis| Wheel {
        axis_body: axis,
        capacity_nms: 0.2,
        rated_nm: 0.04,
        rotor_kg_m2: 0.,
        curve: &[],
    });
    let rows = [
        Vector3(axes[0]),
        Vector3(axes[1]),
        Vector3(axes[2]).scale(0.5),
        Vector3(axes[3]).scale(0.5),
    ];
    let model = Model {
        vehicle: Vehicle {
            inertia_kg_m2: [[2., 0., 0.], [0., 3., 0.], [0., 0., 4.]],
            wheels: &wheels,
        },
        allocation: Allocation { rows_body: &rows },
    };
    let attitude = Quaternion([0.5; 4]);
    let rate = Vector3::ZERO;
    let mut run: Run = Run {
        epoch_s: 0.,
        duration_s: 1.25,
        step_s: 1.,
        initial: Initial {
            attitude,
            body_rate_rad_s: rate,
            wheel_momentum_nms: &[0.; 4],
        },
        mode: Mode::Passive,
        orbit: None,
        solver: Solver::default(),
        diagnostics: true,
    };

    check_hold(&model, attitude, rate)?;
    let hold = run.prepare(&model, &NoLoad)?.simulate(|node, _| {
        assert_eq!(node.attitude, attitude);
        assert_eq!(node.spatial_rate_deg_s, Vector3::ZERO);
        Ok(())
    })?;
    assert_eq!(hold.body_rate_rad_s, rate);

    // Start the principal-axis maneuvers aligned with the reference frame.
    run.initial.attitude = Quaternion([1., 0., 0., 0.]);

    // Bias about X gives constant angular acceleration 0.01 / 2 rad/s².
    let biased = Environment {
        inertia_kg_m2: model.vehicle.inertia_kg_m2,
        spin_rad_s: WGS84_SPIN_RAD_S,
        solar_radius_km: SOLAR_RADIUS_KM,
        flux_w_m2: SOLAR_FLUX_W_M2,
        bias_nm: Vector3([0.01, 0., 0.]),
        plates: &[],
        gravity_gradient: false,
        drag: false,
        srp: false,
        mu_km3_s2: 398600.4418,
        radius_km: 6378.1363,
    };
    magnetic::check(&model, biased, run)?;
    let plan = run.prepare(&model, &biased)?;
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
        command_nm: &[0.05, 0., 0., 0.],
    };
    let spin = run.prepare(&model, &NoLoad)?.simulate(|_, d| {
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
        references: &references[..],
        settle_s: 0.,
    };
    let tracking = run.prepare(&model, &NoLoad)?.simulate(|node, d| {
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

// This independent four-rotor integrator accepts only diagonal inertia.
struct Array<'a>(Vehicle<'a>);
impl orbital_attitude_wheel_plant::Geometry for Array<'_> {
    fn inertia(&self) -> [f64; 3] {
        std::array::from_fn(|i| self.0.inertia_kg_m2[i][i])
    }
    fn axis(&self, i: usize) -> Vector3 {
        self.0.wheels[i].axis_body
    }
    fn capacity(&self, i: usize) -> f64 {
        self.0.wheels[i].capacity_nms
    }
}

fn check_hold(model: &Model, attitude: Quaternion, rate: Vector3) -> Result<(), Error> {
    use orbital_attitude_control::{
        Capacity, Config, Demand, Estimate, Held, Interval, Spec, Staged, prepare,
    };
    use orbital_attitude_wheel_plant::Plant;
    let cfg = Config::new(
        Spec {
            vehicle: model.vehicle,
            allocation: model.allocation,
            period_s: 1.,
            gains: Some(Gains {
                omega_n: 0.2,
                zeta: 1.,
            }),
        },
        Capacity {
            wheels: 4,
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
        acceleration_inertial_rad_s2: RadPerSec2::new(Vector3([0.01, 0., 0.])),
    };
    let mut torques = [0.; 4];
    let mut command = Vector3::ZERO;
    let mut reaction = Vector3::ZERO;
    prepare(
        &cfg,
        &estimate,
        Demand::Track(&target),
        &[0.; 4],
        Interval {
            elapsed_s: 0.,
            hold_s: 1.,
        },
        Held {
            command_nm: &mut command,
            predicted_reaction_nm: &mut reaction,
            requested_nm: &mut [0.; 4],
            limited_nm: &mut torques,
            clips: &mut [Default::default(); 4],
            trace: None,
        },
    )?
    .evaluate(&mut [Staged::default(); 4])?;
    assert_eq!(torques, [0., 0., -0.02, -0.02]);
    let mut plant = Plant {
        q: attitude,
        rate,
        h: [0.; 4],
    };
    plant.advance(
        &Array(model.vehicle),
        torques,
        1.,
        16,
        f64::sqrt,
        |_, actual, _| assert_eq!(actual, reaction),
    );
    let rows = [[0.5, 0.5, 0.5, 0.5, 0., 0., 0., 0.01, 0., 0.]; 2];
    let run: Run = Run {
        epoch_s: 0.,
        duration_s: 1.,
        step_s: 1.,
        initial: Initial {
            attitude,
            body_rate_rad_s: rate,
            wheel_momentum_nms: &[0.; 4],
        },
        mode: Mode::IdealTracking {
            tick_s: 1.,
            gains: cfg.spec().gains.unwrap(),
            references: &rows[..],
            settle_s: 0.,
        },
        orbit: None,
        solver: Solver::default(),
        diagnostics: true,
    };
    let outcome = run.prepare(model, &NoLoad)?.simulate(|_, d| {
        assert_eq!(d.unwrap().applied_wheel_nm, torques);
        Ok(())
    })?;
    assert_eq!(outcome.wheel_momentum_nms, plant.h);
    for (actual, expected) in outcome
        .attitude
        .0
        .into_iter()
        .chain(outcome.body_rate_rad_s.0)
        .zip(plant.q.0.into_iter().chain(plant.rate.0))
    {
        assert!((actual - expected).abs() < 1e-11);
    }
    Ok(())
}
