use orbital_estimation_filter::{Decision, Error, Input, Projection, Stage, Workspace};

fn scalar() -> Input<'static> {
    Input {
        state: &[1.],
        factor: &[3.],
        columns: 1,
        residual: &[5.],
        projection: Projection::Design {
            h: &[1.],
            noise_lower: &[4.],
        },
        raw_transform: None,
        threshold: Some(1.),
    }
}

#[test]
fn scalar_raw_axes_and_editing() {
    let mut work = Workspace::default();
    for threshold in [Some(1.), Some(1.0_f64.next_down()), None] {
        let update = work
            .update(Input {
                raw_transform: Some(&[-2.]),
                threshold,
                ..scalar()
            })
            .unwrap();
        assert_eq!(update.nis, 1.);
        let raw = update.raw.unwrap();
        assert_eq!(raw.residual, [-10.]);
        assert_eq!(raw.white, [-1.]);
        assert_eq!(raw.lower, [10.]);
        assert_eq!(raw.covariance, [100.]);
        if threshold.is_some_and(|v| v < 1.) {
            assert_eq!(update.decision, Decision::Edited)
        } else {
            let Decision::Accepted { state, factor } = update.decision else {
                panic!()
            };
            assert!((state[0] - 2.8).abs() < 1e-12);
            assert!((factor[0] - 2.4).abs() < 1e-12);
        }
    }
}

#[test]
fn errors_are_ordered_and_workspace_recovers() {
    let mut w = Workspace::default();
    let good = scalar();
    let singular = Input {
        projection: Projection::Projected {
            projected: &[0.],
            noise: &[0.],
        },
        ..good
    };
    for bad in [
        Input {
            columns: usize::MAX,
            ..good
        },
        Input { state: &[], ..good },
        Input {
            residual: &[],
            ..good
        },
        Input {
            projection: Projection::Design {
                h: &[1.],
                noise_lower: &[],
            },
            ..good
        },
        Input {
            projection: Projection::Projected {
                projected: &[1.],
                noise: &[1.],
            },
            residual: &[1., 2.],
            ..good
        },
        Input {
            raw_transform: Some(&[]),
            ..good
        },
    ] {
        assert_eq!(w.update(bad), Err(Error::Dimensions));
        let err = w.replay(&[good, singular, bad]).unwrap_err();
        assert_eq!((err.index, err.cause), (1, Error::SingularInnovation));
    }
    assert_eq!(
        w.update(Input {
            threshold: Some(f64::NAN),
            ..good
        }),
        Err(Error::NonFinite)
    );
    assert_eq!(
        w.update(Input {
            factor: &[f64::INFINITY],
            ..good
        }),
        Err(Error::NonFinite)
    );
    assert_eq!(
        w.update(Input {
            raw_transform: Some(&[0.]),
            ..good
        }),
        Err(Error::SingularInnovation)
    );
    assert_eq!(w.update(good).unwrap().nis, 1.);
}

#[test]
fn check_intermediates_even_on_edit() {
    let mut w = Workspace::default();
    let base = Input {
        threshold: Some(0.1),
        projection: Projection::Projected {
            projected: &[0.],
            noise: &[1.],
        },
        ..scalar()
    };
    for (input, stage) in [
        (
            Input {
                projection: Projection::Design {
                    h: &[f64::MAX],
                    noise_lower: &[1.],
                },
                ..base
            },
            Stage::Projection,
        ),
        (
            Input {
                factor: &[1e200],
                ..base
            },
            Stage::Joint,
        ),
        (
            Input {
                projection: Projection::Projected {
                    projected: &[0.],
                    noise: &[0.5],
                },
                residual: &[f64::MAX],
                ..base
            },
            Stage::Whitening,
        ),
        (
            Input {
                residual: &[1e200],
                ..base
            },
            Stage::Distance,
        ),
        (
            Input {
                raw_transform: Some(&[1e200]),
                ..base
            },
            Stage::Raw,
        ),
        (
            Input {
                state: &[f64::MAX],
                factor: &[1.3e154],
                residual: &[1e154],
                projection: Projection::Projected {
                    projected: &[1.],
                    noise: &[0.],
                },
                threshold: None,
                ..base
            },
            Stage::Posterior,
        ),
    ] {
        assert_eq!(w.update(input), Err(Error::Overflow(stage)));
    }
}

#[test]
fn covariance_can_overflow_after_successful_reflections() {
    let input = Input {
        residual: &[1., 2.],
        projection: Projection::Design {
            h: &[0., 0.],
            noise_lower: &[1., 1e154, 1e154],
        },
        ..scalar()
    };
    assert_eq!(
        Workspace::default().update(input),
        Err(Error::Overflow(Stage::Covariance))
    );
}

#[test]
fn frozen_gate_neighbors() {
    let mut work = Workspace::default();
    let cases =
        include_str!("../../../packages/orbital_estimation/test/fixtures/filter_update.txt");
    for line in cases.lines().take(3) {
        let fields: Vec<_> = line.split_whitespace().collect();
        let value = |i: usize| f64::from_bits(u64::from_str_radix(fields[i], 16).unwrap());
        let update = work
            .update(Input {
                residual: &[value(10)],
                ..scalar()
            })
            .unwrap();
        assert_eq!(update.nis.to_bits(), value(17).to_bits());
        assert_eq!(
            matches!(update.decision, Decision::Edited),
            fields[12] == "edited"
        );
    }
}

#[test]
fn skipped_reflections_cannot_hide_an_overflowing_factor_entry() {
    for n in [2, 3] {
        let mut factor = vec![0.0; 2 * n];
        factor[2 * n - 2..].copy_from_slice(&[1.6e308, -1.6e308]);
        for (residual, threshold) in [(0., None), (38., Some(1.))] {
            let input = Input {
                state: &vec![0.; n],
                factor: &factor,
                columns: 2,
                residual: &[residual],
                projection: Projection::Projected {
                    projected: &[6., 18.],
                    noise: &[1.],
                },
                threshold,
                raw_transform: None,
            };
            assert_eq!(
                Workspace::default().update(input),
                Err(Error::Overflow(Stage::Joint))
            );
        }
    }
}
