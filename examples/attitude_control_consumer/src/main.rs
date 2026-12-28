//! First sample of orbital_attitude/test/fixtures/dynamics_baseline/rated.json.
use orbital_attitude_control::*;

fn main() {
    let wheels = [Wheel {
        axis: [1., 0., 0.],
        allocation: [0.; 3],
        capacity_nms: 0.2,
        rated_nm: 0.04,
        rotor_kg_m2: 0.,
        curve: &[],
    }];
    let config = Config::new(
        Spec {
            inertia_kg_m2: [[2., 0., 0.], [0., 3., 0.], [0., 0., 4.]],
            period_s: 1.,
            gains: None,
            wheels: &wheels,
        },
        Capacity {
            wheels: 1,
            curve_points: 0,
        },
    )
    .unwrap();
    let estimate = Estimate {
        attitude: [1., 0., 0., 0.],
        body_rate: [0.; 3],
    };
    let mut command = [0.; 3];
    let mut reaction = [0.; 3];
    let mut requested = [0.];
    let mut limited = [0.];
    let mut clips = [Clips::default()];
    let held = Held {
        command_nm: &mut command,
        predicted_reaction_nm: &mut reaction,
        requested_nm: &mut requested,
        limited_nm: &mut limited,
        clips: &mut clips,
        trace: None,
    };
    prepare(
        &config,
        &estimate,
        Demand::OpenLoop(&[0.05]),
        &[0.],
        Interval {
            elapsed_s: 0.,
            hold_s: 1.,
        },
        held,
    )
    .unwrap()
    .evaluate(&mut [Staged::default()])
    .unwrap();

    assert_eq!(requested[0].to_bits(), 0.05_f64.to_bits());
    assert_eq!(limited[0].to_bits(), 0.04_f64.to_bits());
    assert_eq!(command.map(f64::to_bits), [-0.05, 0., 0.].map(f64::to_bits));
    assert_eq!(
        reaction.map(f64::to_bits),
        [-0.04, 0., 0.].map(f64::to_bits)
    );
    assert_eq!(
        clips,
        [Clips {
            rating: true,
            envelope: false,
            momentum: false
        }]
    );
}
