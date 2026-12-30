// Reuse the recorded controller inputs, including the packed guidance rows.
use orbital_foundation_rotation::Vector3;
#[allow(dead_code)]
#[path = "../../orbital_attitude_control/tests/support/mod.rs"]
mod support;
use orbital_attitude_simulation::*;
use std::{
    hint::black_box,
    mem::{align_of, size_of},
    time::Instant,
};

#[test]
#[ignore = "release host benchmark"]
fn recorded_cost() {
    println!("Node {}/{}", size_of::<Node>(), align_of::<Node>());
    let case = support::Case::load("acquisition_6");
    let wheels = case.wheels();
    let model = Model {
        vehicle: Vehicle {
            inertia_kg_m2: case.inertia,
            wheels: &wheels,
        },
        allocation: Allocation {
            rows_body: &case.allocation,
        },
        plates: &[],
        bias_nm: Vector3::ZERO,
        gravity_gradient: false,
        drag: false,
        srp: false,
        mu_km3_s2: 398600.4418,
        radius_km: 6378.1363,
    };
    let rows: Vec<_> = case.rows.iter().map(|r| r.reference.unwrap()).collect();
    let first = &case.rows[0];
    let run = Run {
        epoch_s: 0.,
        duration_s: 300.,
        step_s: 1.,
        initial: Initial {
            attitude: first.estimate.attitude,
            body_rate_rad_s: first.estimate.body_rate,
            wheel_momentum_nms: &first.feedback,
        },
        mode: Mode::IdealTracking {
            tick_s: 1.,
            gains: case.gains.unwrap(),
            settle_s: 0.,
            references: Rows::Typed(&rows),
        },
        orbit: None,
        solver: Solver::default(),
        diagnostics: false,
    };
    let plan = run.prepare(&model).unwrap();
    let replay = || {
        black_box(&plan)
            .simulate(|node, _| {
                black_box(node);
                Ok(())
            })
            .unwrap()
    };
    assert_eq!(
        replay().attitude,
        case.rows.last().unwrap().estimate.attitude
    );
    let mut times = [0.; 8];
    for time in &mut times {
        let start = Instant::now();
        for _ in 0..500 {
            black_box(replay());
        }
        *time = start.elapsed().as_secs_f64() * 1e6 / 500.;
    }
    times[1..].sort_by(f64::total_cmp);
    println!("acquisition_6 us/run {:?}", &times[1..]);
}
