use orbital_attitude_envelope::{Binding, Failure, Kind, Model, Motor, Phase, Projection};
use orbital_foundation_rotation::Vector3 as V;

fn main() {
    let axes = [V([1., 0., 0.]), V([0., 1., 0.]), V([0., 0., 1.])];
    let capacity = 0.2 * (1. - 0.1);
    let disturbance = V([0., 0., 1e-5]);
    let gap = 150.;
    let radius = disturbance.dot(disturbance).sqrt() * gap;
    let projections = axes.map(|row| Projection {
        row,
        bias: 0.,
        limit: capacity,
    });
    let motors = [0, 1, 2].map(|i| Motor {
        row: axes[i],
        norm: 1.,
        available: 0.1 * (1. - 0.2) - axes[i].dot(disturbance).abs(),
        label: ["motor_torque:1", "motor_torque:2", "motor_torque:3"][i],
    });
    let by_wheel = [0, 1, 2].map(|i| vec![(i, motors[i].available)]);
    let model = Model {
        inertia: [axes[0].scale(2.), axes[1].scale(3.), axes[2].scale(4.)],
        projections: &projections,
        minimax: None,
        motors: &motors,
        by_wheel: &by_wheel,
        radius,
    };
    let slew = Phase {
        momentum: axes[2].scale(0.04),
        axis: axes[2],
        kind: Kind::Slew,
        size: 90.,
        rate: 8.,
        accel: 3.,
    };
    let phases = [
        slew,
        Phase {
            momentum: axes[2].scale(0.19),
            ..slew
        },
        Phase {
            axis: axes[2].scale(-1.),
            ..slew
        },
        Phase {
            kind: Kind::Brake,
            size: 9.,
            ..slew
        },
    ];
    let mut out = [Err(Failure::Arithmetic); 4];
    let mut margins = [(0., 0.); 12];
    model
        .evaluate_into(&phases, &mut out, &mut margins)
        .unwrap();
    assert_eq!(out[1], Err(Failure::Envelope));
    assert_eq!(out[3], Err(Failure::Rate));
    for (i, h) in [(0, 0.04), (2, -0.04)] {
        let result = out[i].unwrap();
        assert_eq!(result.rate_binding, Binding::Projection(2));
        assert_eq!(result.accel_binding, Binding::Motor(2));
        let speed = (capacity + (h - radius)) / 4.;
        assert!((result.rate - speed.to_degrees()).abs() < 1e-14);
        assert!(
            (result.accel - ((motors[2].available - radius * speed) / 4.).to_degrees()).abs()
                < 1e-14
        );
        assert!(margins[3 * i + 2].0.abs() < 1e-15 && margins[3 * i + 2].1.abs() < 1e-15);
    }
    println!("{out:?}");
}
