use orbital_orientation::{DailyRow, Days, Grid, OrientationError, Pole, Policy, Records, Table};
use orbital_trajectory::{
    contacts::{search, ContactControls, ContactError::*, Progress},
    *,
};

const RADII: DiskRadii = DiskRadii {
    source_km: 695700.,
    occulter_km: 6378.,
};
const CONTROLS: ContactControls = ContactControls {
    time_tolerance_s: 0.01,
    max_iterations: 64,
    max_evaluations: 100000,
    near_zero_margin: 0.,
};

fn with_source(
    anchors: &[OrbitSample],
    sun: &[SunSample],
    gap: f64,
    test: impl FnOnce(Source<'_>),
) {
    let days = [0., 1000.].map(|t| DailyRow::new(t, 0., 0., [0.; 2], [0.; 2], Policy::default()));
    let pole = Pole {
        grid: Grid {
            first_tt_s: 0.,
            step_s: 2000.,
            samples: Records::new(&[[0.; 3]; 6]),
        },
        last_tt_s: 2000.,
        bias: [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]],
    };
    let table = Table::new(pole, None, Some(Days::new(Records::new(&days)).unwrap())).unwrap();
    test(
        Source::new(
            table,
            Samples::new(sun).unwrap(),
            Samples::new(anchors).unwrap(),
            gap,
            Reconstruction::cubic(),
        )
        .unwrap(),
    );
}
fn anchor(utc_s: f64) -> OrbitSample {
    OrbitSample {
        utc_s,
        position_km: [-7000., (utc_s - 500.) * 15., 0.],
        velocity_km_s: [0., 15., 0.],
    }
}
fn sun(utc_s: f64) -> SunSample {
    SunSample {
        utc_s,
        position_km: [1.5e8, 0., 0.],
    }
}

#[test]
fn exact_charges_and_four_ordered_contacts() {
    let times: Vec<_> = (0..=100).map(|i| f64::from(i) * 10.).collect();
    let anchors: Vec<_> = times.iter().copied().map(anchor).collect();
    with_source(&anchors, &[sun(0.), sun(1000.)], 10., |src| {
        let run = |max_evaluations, max_iterations| {
            search(
                &src,
                &times,
                RADII,
                ContactControls {
                    max_evaluations,
                    max_iterations,
                    ..CONTROLS
                },
            )
        };
        let report = run(490, 11).unwrap();
        assert_eq!((report.queries, report.evaluations), (143, 347));
        assert_eq!(report.roots.each_ref().map(Vec::len), [2, 2, 0]);
        for (root, t) in report.roots.iter().flatten().zip([
            72.6123046875,
            927.3876953125,
            76.9384765625,
            923.0615234375,
        ]) {
            assert_eq!(root.midpoint_s, t);
            assert_eq!(root.rising, t > 500.);
        }
        assert!(matches!(
            run(489, 11),
            Err(EvaluationLimit(Progress {
                queries: 143,
                evaluations: 347,
                roots: [2, 1, 0],
                function: 1,
                ..
            }))
        ));
        assert!(matches!(
            run(490, 10),
            Err(IterationLimit(Progress {
                evaluations: 313,
                roots: [0, 0, 0],
                ..
            }))
        ));
    });
}

#[test]
fn admission_order_and_closed_edges() {
    with_source(
        &[anchor(0.), anchor(1000.)],
        &[sun(0.), sun(1000.)],
        1000.,
        |src| {
            let run = |grid: &[f64], controls| search(&src, grid, RADII, controls);
            let grid = &[0., 1000.];
            assert!(run(
                grid,
                ContactControls {
                    max_evaluations: 8,
                    max_iterations: 128,
                    ..CONTROLS
                }
            )
            .is_ok());
            assert_eq!(run(&[0.], CONTROLS), Err(GridSize));
            assert_eq!(run(&[0.; 10002], CONTROLS), Err(GridSize));
            let fine: Vec<_> = (0..=10000).map(|i| f64::from(i) / 10.).collect();
            assert!(run(&fine, CONTROLS).is_ok());
            for max_iterations in [0, 129] {
                assert_eq!(
                    run(
                        grid,
                        ContactControls {
                            max_iterations,
                            ..CONTROLS
                        }
                    ),
                    Err(InvalidIterations)
                );
            }
            for max_evaluations in [7, 100001] {
                assert_eq!(
                    run(
                        grid,
                        ContactControls {
                            max_evaluations,
                            ..CONTROLS
                        }
                    ),
                    Err(InvalidBudget)
                );
            }
            for x in [0., -0., -1., f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
                assert_eq!(
                    run(
                        grid,
                        ContactControls {
                            time_tolerance_s: x,
                            ..CONTROLS
                        }
                    ),
                    Err(InvalidTolerance)
                );
                if x != 0. {
                    assert_eq!(
                        run(
                            grid,
                            ContactControls {
                                near_zero_margin: x,
                                ..CONTROLS
                            }
                        ),
                        Err(InvalidNearZero)
                    );
                }
                for (r, e) in [
                    (
                        DiskRadii {
                            source_km: x,
                            ..RADII
                        },
                        InvalidSourceRadius,
                    ),
                    (
                        DiskRadii {
                            occulter_km: x,
                            ..RADII
                        },
                        InvalidOcculterRadius,
                    ),
                ] {
                    assert_eq!(search(&src, grid, r, CONTROLS), Err(e));
                    assert_eq!(margins([0.; 3], [0.; 3], r), Err(Depth::Invalid));
                }
            }
            assert_eq!(run(&[0., f64::NAN, 1000.], CONTROLS), Err(InvalidTime(1)));
            assert_eq!(run(&[0., 0.], CONTROLS), Err(Unordered(1)));
            assert!(matches!(
                run(
                    &[0., 0.],
                    ContactControls {
                        near_zero_margin: 2.,
                        ..CONTROLS
                    }
                ),
                Err(NearZero { function: 0, .. })
            ));
            for times in [[0_f64.next_down(), 1000.], [0., 1000_f64.next_up()]] {
                assert_eq!(run(&times, CONTROLS), Err(OutsideAnchors));
            }
        },
    );
    with_source(
        &[anchor(0.), anchor(86401.)],
        &[sun(0.), sun(1000.)],
        86401.,
        |src| {
            assert_eq!(
                search(&src, &[0., 86401.], RADII, CONTROLS),
                Err(SpanTooLong)
            );
            assert_eq!(
                search(&src, &[0., 86400.], RADII, CONTROLS),
                Err(Orientation {
                    utc_s: 86400.,
                    error: OrientationError::DayCoverage
                })
            );
        },
    );
}

#[test]
fn lazy_payloads_and_missing_coverage() {
    let mut bad = sun(10.);
    bad.position_km[0] = f64::NAN;
    with_source(&[anchor(0.), anchor(10.)], &[sun(0.), bad], 9., |src| {
        assert_eq!(src.anchor(0).unwrap_err(), AnchorError::Gap(0));
        assert_eq!(src.anchor(2).unwrap_err(), AnchorError::OutsideTable(2));
        assert_eq!(src.sun_position(0.), Ok(sun(0.).position_km));
        assert_eq!(
            src.sun_position(1.),
            Err(SunError::InvalidRow {
                utc_s: 1.,
                index: 1
            })
        );
        assert_eq!(src.sun_position(11.), Err(SunError::OutsideSpan(11.)));
        assert!(matches!(
            src.ground_report(1.),
            Err(ReportError::Orbit(ephemeris::OrbitError::Gap(_)))
        ));
    });
    with_source(
        &[anchor(0.), anchor(10.)],
        &[
            SunSample {
                utc_s: 0.,
                position_km: [0.; 3],
            },
            sun(1.),
        ],
        10.,
        |src| {
            assert_eq!(src.sun_at(0.), Err(SunError::NumericalRange(0.)));
            assert_eq!(
                search(&src, &[0., 10.], RADII, CONTROLS),
                Err(contacts::ContactError::Geometry {
                    utc_s: 0.,
                    depth: Depth::Inside
                })
            );
        },
    );
    let m = Reconstruction::cubic();
    assert_eq!(
        m.position(anchor(0.), 0., || panic!()),
        Ok(anchor(0.).position_km)
    );
    assert_eq!(
        m.position(anchor(0.), 1., || None),
        Err(Stencil::MissingNext)
    );
    assert_eq!(
        m.position(anchor(0.), 1., || Some(anchor(0.))),
        Err(Stencil::InvalidWidth)
    );
    assert_eq!(
        m.position(anchor(0.), 2., || Some(anchor(1.))),
        Err(Stencil::OutsideInterval)
    );
}

#[test]
fn depth_classification_and_contact_signs() {
    let r = [-10., 0., 0.];
    let sun = [100., 0., 0.];
    let radii = DiskRadii {
        source_km: 5.,
        occulter_km: 1.,
    };
    let total = margins(r, sun, radii).unwrap();
    let annular = margins(
        r,
        sun,
        DiskRadii {
            source_km: 20.,
            ..radii
        },
    )
    .unwrap();
    assert!(total[0] < 0. && total[1] < 0. && total[2] > 0.);
    assert!(annular[0] < 0. && annular[1] > 0. && annular[2] < 0.);
    for (s, depth) in [
        ([1., 0., 0.], Depth::Overlap),
        ([-10., 10., 0.], Depth::Unresolved),
        ([-13., 0., 0.], Depth::Inside),
        ([f64::NAN; 3], Depth::Invalid),
    ] {
        assert_eq!(margins(r, s, radii), Err(depth));
    }
    assert_eq!(
        margins(
            r,
            [-15., 0., 0.],
            DiskRadii {
                source_km: 2.,
                ..radii
            }
        ),
        Err(Depth::Behind)
    );
}

#[test]
fn malformed_label_and_finite_overflow_differ() {
    use ephemeris::*;
    assert_eq!(instant(f64::NAN), Err(TimeError::NonfiniteOffset));
    assert_eq!(instant(f64::MAX), Err(TimeError::OutOfRange));
    assert_eq!(
        shifted(Instant { sec: 0, fs: -1 }, 1.),
        Err(TimeError::InvalidLabel)
    );
    assert_eq!(
        shifted(
            Instant {
                sec: 1 << 52,
                fs: 0
            },
            1.
        ),
        Err(TimeError::OutOfRange)
    );
    let rows = [anchor(1.), anchor(1.)];
    assert_eq!(Samples::new(&rows).err(), Some(SampleError::TimeOrder(1)));
    assert_eq!(
        Samples::new(&[sun(f64::NAN)]).err(),
        Some(SampleError::NonfiniteTime(0))
    );
}
