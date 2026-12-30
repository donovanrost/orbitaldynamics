use orbital_j2::{Coast, Controls, Zonal};
use orbital_orientation::{DailyRow, Days, Grid, Pole, Policy, Records, Table};
use orbital_trajectory::{ephemeris::*, reference_arc::ReferenceArc, Source, V};
use orbital_trajectory::{OrbitSample, Reconstruction, Samples, SunSample};

fn at(t: f64) -> Epoch {
    Epoch::native(t).unwrap()
}

fn source(rows: &[[f64; 7]], step: f64, model: Reconstruction, check: impl FnOnce(Source<'_>)) {
    // Sun and orientation deliberately do not cover the orbit.
    let pole = Pole {
        grid: Grid {
            first_tt_s: 0.,
            step_s: 10.,
            samples: Records::new(&[[0.; 3]; 6]),
        },
        last_tt_s: 100.,
        bias: [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]],
    };
    let days = [DailyRow::new(
        0.,
        0.,
        0.,
        [0.; 2],
        [0.; 2],
        Policy::default(),
    )];
    let table = Table::new(pole, None, Some(Days::new(Records::new(&days)).unwrap())).unwrap();
    let sun = [1000., 2000.].map(|utc_s| SunSample {
        utc_s,
        position_km: [1., 0., 0.],
    });
    let data: Vec<_> = rows.iter().copied().map(OrbitSample::from).collect();
    check(
        Source::new(
            table,
            Samples::new(&sun).unwrap(),
            Samples::new(&data).unwrap(),
            step,
            model,
        )
        .unwrap(),
    );
}
fn sample(e: &impl StateEphemeris, t: f64) -> State {
    let r = e.position_at(at(t)).unwrap();
    let s = e.state_at(at(t)).unwrap();
    assert_eq!(r.epoch, s.position.epoch);
    assert_eq!(
        r.position_km.map(f64::to_bits),
        s.position.position_km.map(f64::to_bits)
    );
    s
}
fn polynomial(t: f64) -> [f64; 6] {
    [
        2. + 3. * t - 4. * t * t + t * t * t,
        5. - 2. * t,
        7. + t * t,
        3. - 8. * t + 3. * t * t,
        -2.,
        2. * t,
    ]
}
fn row(t: f64) -> [f64; 7] {
    let [x, y, z, a, b, c] = polynomial(t);
    [t, x, y, z, a, b, c]
}
fn close(a: V, b: V, limit: f64) {
    for (x, y) in a.into_iter().zip(b) {
        assert!((x - y).abs() <= limit, "{x} vs {y}");
    }
}
#[test]
fn clocks_preserve_labels_and_reject_precision_loss() {
    let utc = Clock::J2000(Scale::Utc);
    let zero = Instant {
        sec: 800000000,
        fs: 0,
    };
    let rel = Clock::Relative {
        zero,
        scale: Scale::Tai,
    };
    let before = Instant {
        sec: zero.sec - 1,
        fs: 999_999_999_999_999,
    };
    let t = rel.split(before).unwrap();
    assert_eq!(t.coordinate_s(), -1e-15);
    assert_eq!(t.dated(rel), Ok(before));
    assert_eq!(at(-1e-15).dated(rel), Ok(before));
    assert_eq!(t.projected(rel), Ok(-1e-15));
    assert_eq!(t.projected(utc), Err(OrbitError::Mismatch));
    assert_eq!(at(0.).dated(Clock::Local), Err(OrbitError::Mismatch));
    assert!(instant(f64::MAX).is_err());
    assert!(utc.split(Instant { sec: 0, fs: -1 }).is_err());
    assert!(utc
        .split(Instant {
            sec: i64::MAX,
            fs: 0
        })
        .is_err());
    assert!(utc
        .split(Instant {
            sec: 0,
            fs: 1_000_000_000_000_000
        })
        .is_err());
    assert!(Epoch::native(f64::INFINITY).is_err());
    let start = zero.project();
    source(
        &[row(start), row(start + 1.)],
        1.,
        Reconstruction::cubic(),
        |e| {
            assert!(e.domain().bind(Frame::Eme2000, utc).is_ok());
            assert_eq!(e.domain().bind(Frame::Gcrf, utc), Err(OrbitError::Mismatch));
            assert_eq!(
                e.position_at(Clock::J2000(Scale::Tai).split(zero).unwrap()),
                Err(OrbitError::Mismatch)
            );
            for offset in [-1e-9, 1e-9] {
                let query = utc.split(shifted(zero, offset).unwrap()).unwrap();
                assert_eq!(query.coordinate_s(), start);
                assert_eq!(e.position_at(query), Err(OrbitError::Resolution(query)));
                assert_eq!(e.state_at(query), Err(OrbitError::Resolution(query)));
            }
            assert_eq!(
                e.state_at(utc.split(zero).unwrap())
                    .unwrap()
                    .position
                    .epoch
                    .dated(utc),
                Ok(zero)
            );
        },
    );
}
#[test]
fn closed_cubic_is_independent_of_environment() {
    source(&[-2., 0., 5.].map(row), 5., Reconstruction::cubic(), |e| {
        assert!(e.ground_report(1.).is_err());
        let span = e.domain().span;
        assert!(span.include_start && span.include_end);
        for t in [-2., -1.25, -1e-16, 0., 0.125, 2.5, 5.] {
            let s = sample(&e, t);
            let [x, y, z, a, b, c] = polynomial(t);
            close(s.position.position_km, [x, y, z], 1e-11);
            close(s.velocity_km_s, [a, b, c], 1e-11);
        }
        for t in [(-2_f64).next_down(), 5_f64.next_up()] {
            assert_eq!(e.state_at(at(t)), Err(OrbitError::OutsideSpan(at(t))));
        }
    });
}

#[test]
fn endpoints_do_not_prove_coverage() {
    source(
        &[0., 1., 4., 5.].map(row),
        1.,
        Reconstruction::cubic(),
        |e| {
            for t in [0., 4., 5.] {
                sample(&e, t);
            }
            for t in [1., 2.] {
                assert_eq!(e.position_at(at(t)), Err(OrbitError::Gap(at(t))));
                assert_eq!(e.state_at(at(t)), Err(OrbitError::Gap(at(t))));
            }
        },
    );
    let mut rows = [0., 1., 2.].map(row);
    rows[1][4] = f64::NAN;
    source(&rows, 1., Reconstruction::cubic(), |e| {
        sample(&e, 0.);
        sample(&e, 2.);
        assert_eq!(e.state_at(at(0.5)), Err(OrbitError::Stencil(at(0.5))));
        assert_eq!(e.position_at(at(1.)), Err(OrbitError::InvalidData(at(1.))));
    });
}

#[test]
fn phased_arc_uses_the_original_half_open_expression() {
    let rows = [0., 10., 20.].map(polynomial);
    let arc = ReferenceArc::new(
        &rows,
        10.,
        orbital_trajectory::reference_arc::Member {
            delay_s: -3.,
            cos: 0.,
            sin: 1.,
        },
        Frame::Gcrf,
        Clock::Local,
    )
    .unwrap();
    assert!(!arc.domain().span.include_end);
    for t in [3., 4.5, 13., 22., 23_f64.next_down()] {
        let s = sample(&arc, t);
        let [x, y, z, a, b, c] = polynomial(t - 3.);
        close(s.position.position_km, [-y, x, z], 1e-11);
        close(s.velocity_km_s, [-b, a, c], 1e-11);
    }
    for t in [3_f64.next_down(), 23., 23_f64.next_up()] {
        assert_eq!(arc.position_at(at(t)), Err(OrbitError::OutsideSpan(at(t))));
    }
    let arc = ReferenceArc::new(
        &rows,
        10.,
        orbital_trajectory::reference_arc::Member {
            delay_s: 19.,
            cos: 1.,
            sin: 0.,
        },
        Frame::Gcrf,
        Clock::Local,
    )
    .unwrap();
    // The predecessor of the nominal stop also rounds to x == 2.
    assert!(arc.state_at(at(1_f64.next_down())).is_err());
    assert!(ReferenceArc::new(
        &rows[..1],
        10.,
        orbital_trajectory::reference_arc::Member {
            delay_s: 0.,
            cos: 1.,
            sin: 0.
        },
        Frame::Gcrf,
        Clock::Local
    )
    .is_err());
    let bad = [[f64::MAX; 6], [-f64::MAX; 6]];
    let arc = ReferenceArc::new(
        &bad,
        10.,
        orbital_trajectory::reference_arc::Member {
            delay_s: 0.,
            cos: 1.,
            sin: 0.,
        },
        Frame::Gcrf,
        Clock::Local,
    )
    .unwrap();
    assert_eq!(
        arc.state_at(at(5.)),
        Err(OrbitError::NumericalRange(at(5.)))
    );
}

#[test]
fn zonal_matches_ground_rk4_and_retains_tiny_step_and_knot_velocity() {
    let a = [0., 6700., 120., 250., -0.3, 6., 4.];
    source(
        &[a, row(61.)],
        61.,
        Reconstruction::zonal(
            Coast::from_prepared(398600.4418, Zonal { km5_s2: 2.633e10 }).unwrap(),
        ),
        |e| {
            for t in [0., 1e-12] {
                assert_eq!(sample(&e, t).velocity_km_s, [-0.3, 6., 4.]);
            }
            assert_ne!(sample(&e, 1e-12_f64.next_up()).velocity_km_s[0], -0.3);
            // Numerical.RK4.advance with Gravity.acceleration, fixed max_step = duration.
            for (h, v) in [
                (
                    1.,
                    [-0.30886952960429576, 5.999837167663474, 3.999665413590136],
                ),
                (
                    30.,
                    [-0.5659533371330742, 5.991657718018002, 3.987649743364794],
                ),
                (
                    60.,
                    [-0.8315012341816397, 5.976158882253961, 3.970515670272818],
                ),
            ] {
                assert_eq!(
                    sample(&e, h).velocity_km_s.map(f64::to_bits),
                    v.map(f64::to_bits)
                );
            }
            assert_eq!(sample(&e, 61.).velocity_km_s[1], -2.);
        },
    );
}

#[test]
fn one_step_has_fifth_order_local_error() {
    let mu = 398600.4418_f64;
    let v = (mu / 7000.).sqrt();
    let r0 = [7000., 0., 0.];
    let v0 = [0., v, 0.];
    for j in [0., 2.633e10] {
        source(
            &[[0., 7000., 0., 0., 0., v, 0.], row(61.)],
            61.,
            Reconstruction::zonal(Coast::from_prepared(mu, Zonal { km5_s2: j }).unwrap()),
            |e| {
                let error = |h: f64| {
                    let mut fine = orbital_j2::State {
                        time_s: 0.,
                        position_km: r0,
                        velocity_km_s: v0,
                    };
                    fine.advance(
                        &Coast::from_prepared(mu, Zonal { km5_s2: j }).unwrap(),
                        Controls {
                            remaining_s: h,
                            max_step_s: h / 256.,
                            max_steps: 257,
                        },
                    )
                    .unwrap();
                    let actual = sample(&e, h).velocity_km_s;
                    if j == 0. {
                        let (s, c) = (h * v / 7000.).sin_cos();
                        close(fine.velocity_km_s, [-v * s, v * c, 0.], 1e-10);
                    }
                    actual
                        .into_iter()
                        .zip(fine.velocity_km_s)
                        .map(|(a, b)| (a - b).abs())
                        .fold(0., f64::max)
                };
                assert!(error(1.) < 1e-10);
                let (large, small) = (error(60.), error(30.));
                eprintln!("zonal={j} max velocity error at 60/30 s: {large:e}/{small:e}");
                assert!((4.8..5.2).contains(&(large / small).log2()));
            },
        );
    }
}

#[test]
fn relative_arc_subtracts_the_dated_zero_before_projection() {
    let zero = Instant {
        sec: 800_000_000,
        fs: 123_456_789_012_345,
    };
    let clock = Clock::Relative {
        zero,
        scale: Scale::Tt,
    };
    let knots = [0., 10.].map(polynomial);
    let arc = ReferenceArc::new(
        &knots,
        10.,
        orbital_trajectory::reference_arc::Member {
            delay_s: 1.,
            cos: 1.,
            sin: 0.,
        },
        Frame::Gcrf,
        clock,
    )
    .unwrap();
    let label = shifted(zero, -1e-9).unwrap();
    assert_eq!(label.project(), zero.project());
    let query = clock.split(label).unwrap();
    assert_eq!(query.coordinate_s(), -1e-9);
    let p = arc.position_at(query).unwrap();
    assert_eq!(p.epoch.dated(clock), Ok(label));
    assert_eq!(p.position_km, sample(&arc, -1e-9).position.position_km);
    let other = Clock::Relative {
        zero: label,
        scale: Scale::Tt,
    };
    assert_eq!(
        arc.state_at(other.split(label).unwrap()),
        Err(OrbitError::Mismatch)
    );
    assert_eq!(
        arc.domain().bind(Frame::Gcrf, other),
        Err(OrbitError::Mismatch)
    );
}

#[test]
fn signed_zero_phase_retains_the_integer_index_convention() {
    let rows = [[-0., 0., -0., -0., 0., 1.], [1., 1., -1., 1., 1., 1.]];
    let arc = ReferenceArc::new(
        &rows,
        10.,
        orbital_trajectory::reference_arc::Member {
            delay_s: -0.,
            cos: 1.,
            sin: 0.,
        },
        Frame::Gcrf,
        Clock::Local,
    )
    .unwrap();
    let s = sample(&arc, -0.);
    // x = -0, i = 0. In the z component each of the four terms is -0.
    assert_eq!(s.position.position_km[2].to_bits(), (-0_f64).to_bits());
}

#[test]
fn index_estimates_never_replace_irregular_anchor_keys() {
    // The mean interval is 25 s but four knots are within one second.
    let times = [-50., -49.875, -49.75, -49., 50.];
    let rows = times.map(row);
    source(&rows, 100., Reconstruction::cubic(), |e| {
        for t in times {
            let s = sample(&e, t);
            let [x, y, z, a, b, c] = polynomial(t);
            assert_eq!(s.position.position_km, [x, y, z]);
            assert_eq!(s.velocity_km_s, [a, b, c]);
        }
        for t in [-49.9, -49.8, -49.5, 0., 40.] {
            let [x, y, z, a, b, c] = polynomial(t);
            let s = sample(&e, t);
            close(s.position.position_km, [x, y, z], 1e-9);
            close(s.velocity_km_s, [a, b, c], 1e-9);
        }
    });
}

#[test]
fn uniform_spacing_scales_both_tangents_and_the_position_derivative() {
    for h in [7.3_f64, 10., 60.] {
        let knots = [0., h, 2. * h].map(polynomial);
        let arc = ReferenceArc::new(
            &knots,
            h,
            orbital_trajectory::reference_arc::Member {
                delay_s: 0.,
                cos: 0.,
                sin: 1.,
            },
            Frame::Gcrf,
            Clock::Local,
        )
        .unwrap();
        assert_eq!(arc.domain().span.end, at(2. * h));
        for t in [0., h, 2. * h]
            .into_iter()
            .flat_map(|t| [t.next_down(), t, t.next_up()])
            .chain([h * 0.25, h * 1.75])
        {
            if t >= 2. * h {
                assert_eq!(arc.state_at(at(t)), Err(OrbitError::OutsideSpan(at(t))));
                continue;
            }
            let s = sample(&arc, t);
            let [x, y, z, dx, dy, dz] = polynomial(t);
            // Roundoff scales with the largest cubic and quadratic terms.
            close(
                s.position.position_km,
                [-y, x, z],
                32. * f64::EPSILON * (2. * h).powi(3),
            );
            close(
                s.velocity_km_s,
                [-dy, dx, dz],
                64. * f64::EPSILON * (2. * h).powi(2),
            );
        }
        assert!(arc.position_at(at(-h)).is_err());
        assert_eq!(
            sample(&arc, 0_f64.next_down()).position.position_km,
            sample(&arc, 0.).position.position_km
        );
    }
}

#[test]
fn cadence_requires_a_representable_domain_and_derivative() {
    let knots = [[0.; 6]; 3];
    let bind = |h, delay| {
        ReferenceArc::new(
            &knots,
            h,
            orbital_trajectory::reference_arc::Member {
                delay_s: delay,
                cos: 1.,
                sin: 0.,
            },
            Frame::Gcrf,
            Clock::Local,
        )
    };
    for h in [
        0.,
        -0.,
        -10.,
        f64::NAN,
        f64::INFINITY,
        f64::NEG_INFINITY,
        f64::from_bits(1),
        f64::MIN_POSITIVE,
        f64::MAX,
    ] {
        assert!(bind(h, 0.).is_err());
    }
    assert!(bind(f64::MAX / 2., -f64::MAX).is_err());
    assert!(bind(10., 1e100).is_err());
    let arc = bind(f64::MAX / 2., 0.).unwrap();
    assert_eq!(arc.domain().span.end, at(f64::MAX));
    assert!(arc.state_at(at(f64::MAX)).is_err());
}
