mod support;
use orbital_attitude_simulation::*;
use orbital_attitude_test_support::{Json, TapeRow};
use orbital_foundation_rotation::{Quaternion, Vector3};
use std::{
    hint::black_box,
    mem::{align_of, size_of},
    time::Instant,
};

#[test]
#[ignore = "release host benchmark"]
fn recorded_cost() {
    println!("Node {}/{}", size_of::<Node>(), align_of::<Node>());
    let case = support::load("acquisition_6");
    let hardware = support::Hardware::new(&case["input"]["model"]);
    let wheels = hardware.wheels();
    let model = hardware.model(&wheels);
    let gains = &case["input"]["options"]["tracking"];
    let tape: Vec<_> = include_str!("../../orbital_attitude_control/tests/data/acquisition_6.txt")
        .lines()
        .map(TapeRow::parse)
        .collect();
    assert_eq!(tape.len() as f64, case["output"]["count"].number());
    assert_eq!(
        tape.last().unwrap().attitude,
        case["output"]["final_state"]["quaternion"].vector()
    );
    let rows: Vec<_> = tape.iter().map(|r| r.reference).collect();
    let first = &tape[0];
    let run: Run = Run {
        epoch_s: 0.,
        duration_s: 300.,
        step_s: 1.,
        initial: Initial {
            attitude: Quaternion(first.attitude),
            body_rate_rad_s: Vector3(first.rate),
            wheel_momentum_nms: &first.feedback,
        },
        mode: Mode::IdealTracking {
            tick_s: 1.,
            gains: Gains {
                omega_n: gains.get("omega_n").map_or(0.2, Json::number),
                zeta: gains.get("zeta").map_or(1., Json::number),
            },
            settle_s: 0.,
            references: &rows[..],
        },
        orbit: None,
        solver: Solver::default(),
        diagnostics: false,
    };
    let plan = run.prepare(&model, &NoLoad).unwrap();
    let replay = || {
        black_box(&plan)
            .simulate(|node, _| {
                black_box(node);
                Ok(())
            })
            .unwrap()
    };
    assert_eq!(replay().attitude, Quaternion(tape.last().unwrap().attitude));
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
