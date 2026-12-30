use orbital_j2::{CoastError, Controls, ParameterError, Progress, State, J2};

const EARTH: J2 = J2 {
    mu_km3_s2: 398600.4418,
    equatorial_radius_km: 6378.137,
    j2: 0.00108262668,
};
const SEED: State = State {
    time_s: 0.,
    position_km: [7000., 0., 0.],
    velocity_km_s: [0., 7., 0.],
};
const DAY: Controls = Controls {
    remaining_s: 86400.,
    max_step_s: 10.,
    max_steps: 8640,
};

#[test]
fn ground_coefficient_order_and_range() {
    // Numerical.Gravity.zonal_j2. The second case distinguishes swapping μ and J₂.
    for (j2, bits) in [
        (EARTH.j2, 0x42188634aa792a5c),
        (0.00013, 0x41e78f02f18aa63e),
    ] {
        let coast = J2 { j2, ..EARTH }.prepare().unwrap();
        assert_eq!(coast.gravity().zonal.unwrap().km5_s2.to_bits(), bits);
    }
    for x in [0., -1., f64::NAN, f64::INFINITY] {
        assert_eq!(
            J2 {
                mu_km3_s2: x,
                ..EARTH
            }
            .prepare(),
            Err(ParameterError::Mu)
        );
        assert_eq!(
            J2 {
                equatorial_radius_km: x,
                ..EARTH
            }
            .prepare(),
            Err(ParameterError::Radius)
        );
    }
    assert_eq!(
        J2 {
            j2: f64::NAN,
            ..EARTH
        }
        .prepare(),
        Err(ParameterError::Coefficient)
    );
    assert_eq!(
        J2 {
            j2: f64::MAX,
            ..EARTH
        }
        .prepare(),
        Err(ParameterError::NumericalRange)
    );
    assert!(J2 { j2: -0.01, ..EARTH }.prepare().is_ok());
}

#[test]
fn refused_steps_leave_the_last_complete_state() {
    let model = EARTH.prepare().unwrap();
    let mut s = SEED;
    for x in [-1., f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
        for control in [
            Controls {
                remaining_s: x,
                ..DAY
            },
            Controls {
                max_step_s: x,
                ..DAY
            },
        ] {
            assert_eq!(s.advance(&model, control), Err(CoastError::InvalidControl));
        }
    }
    assert_eq!(
        s.advance(
            &model,
            Controls {
                max_step_s: 0.,
                ..DAY
            }
        ),
        Err(CoastError::InvalidControl)
    );
    assert!(matches!(
        s.advance(
            &model,
            Controls {
                max_step_s: 1e-20,
                ..DAY
            }
        ),
        Err(CoastError::NoProgress(Progress { steps: 0, .. }))
    ));
    assert_eq!(s, SEED);
    let mut zero = State {
        position_km: [0.; 3],
        ..SEED
    };
    let old = zero;
    assert!(matches!(
        zero.advance(&model, DAY),
        Err(CoastError::NumericalRange(Progress { steps: 0, .. }))
    ));
    assert_eq!(zero, old);
    s.time_s = f64::INFINITY;
    assert_eq!(s.advance(&model, DAY), Err(CoastError::InvalidState));
}

#[test]
fn resume_preserves_the_subtractive_remainder() {
    let model = EARTH.prepare().unwrap();
    let controls = Controls {
        remaining_s: 12.1,
        max_step_s: 0.3,
        max_steps: 41,
    };
    let mut full = SEED;
    assert_eq!(full.advance(&model, controls).unwrap().steps, 41);
    let mut split = SEED;
    let Err(CoastError::StepLimit(progress)) = split.advance(
        &model,
        Controls {
            max_steps: 3,
            ..controls
        },
    ) else {
        panic!()
    };
    assert_eq!(progress.steps, 3);
    assert_eq!(progress.remaining_s, 12.1 - 0.3 - 0.3 - 0.3);
    assert_eq!(progress.completed_s, 12.1 - progress.remaining_s);
    assert_eq!(
        split
            .advance(
                &model,
                Controls {
                    remaining_s: progress.remaining_s,
                    ..controls
                }
            )
            .unwrap()
            .steps,
        38
    );
    assert_eq!(
        split.position_km.map(f64::to_bits),
        full.position_km.map(f64::to_bits)
    );
    assert_eq!(
        split.velocity_km_s.map(f64::to_bits),
        full.velocity_km_s.map(f64::to_bits)
    );
    assert_eq!(split.time_s.to_bits(), full.time_s.to_bits());
}
