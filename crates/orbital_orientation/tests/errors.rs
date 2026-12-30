use orbital_orientation::*;

fn pole() -> Pole<'static> {
    Pole {
        grid: Grid {
            first_tt_s: 0.,
            step_s: 100.,
            samples: Records::new(&[[0.; 3]; 6]),
        },
        last_tt_s: 100.,
        bias: [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]],
    }
}

fn day(utc: f64, offset: f64) -> DailyRow {
    DailyRow::new(utc, offset, -offset, [0.; 2], [0.; 2], Policy::default())
}

#[test]
fn first_bad_key_on_each_clock() {
    use InputError::*;
    for (second, why) in [
        (day(0., 1.), UtcOrder(1)),
        (day(1., -1.), TaiOrder(1)),
        (day(f64::NAN, 0.), InvalidUtc(1)),
        (day(1., f64::INFINITY), InvalidTai(1)),
    ] {
        assert_eq!(
            Days::new(Records::new(&[day(0., 0.), second])).err(),
            Some(why)
        );
    }
    assert_eq!(Days::new(Records::new(&[])).err(), Some(EmptyDays));
    assert_eq!(Leap::new(i64::MAX, 1).err(), Some(LeapOverflow));
    assert_eq!(Leap::new(0, 86401).err(), Some(LeapOffset));
    for (older, why) in [
        (Leap::new(0, -1).unwrap(), UtcOrder(1)),
        (Leap::new(-1, 1).unwrap(), TaiOrder(1)),
    ] {
        assert_eq!(
            Leaps::new(Records::new(&[Leap::new(0, 0).unwrap(), older])).err(),
            Some(why)
        );
    }
}

#[test]
fn query_failures_distinguish_data_coverage_and_rotation() {
    use OrientationError::*;
    let t = Table::new(pole(), None, None).unwrap();
    let leaps = Leaps::new(Records::new(&[])).unwrap();
    let resolve = |scale, fixed| {
        t.resolve(
            Instant { sec: 0, fs: 0 },
            scale,
            fixed,
            &leaps,
            Predicted::Accept,
        )
    };
    assert_eq!(resolve(Scale::Utc, None), Err(LeapCoverage));
    assert_eq!(resolve(Scale::Tai, None), Err(MissingDays));
    assert_eq!(resolve(Scale::Tai, Some(Eop::default())), Err(LeapCoverage));
    assert_eq!(t.orientation(f64::NAN), Err(InvalidEpoch));
    let at = |tt_s, dx_rad, era_rad| {
        t.factors(
            Resolved {
                tt_s,
                era_rad,
                eop: Eop {
                    dx_rad,
                    ..Eop::default()
                },
            },
            Axes::Gcrf,
        )
    };
    assert_eq!(at(101., 0., 0.), Err(PoleCoverage));
    assert_eq!(at(100., 0., 0.), Err(MissingStencil));
    assert_eq!(at(0., 1., 0.), Err(InvalidPole));
    assert_eq!(at(0., 0., f64::NAN), Err(NumericalRange));
    let rows = [
        day(0., 0.),
        DailyRow::new(1., 0., 0.9, [0.; 2], [0.; 2], Policy::default()),
        day(2., 0.),
        DailyRow::new(3., 0., f64::NAN, [0.; 2], [0.; 2], Policy::default()),
    ];
    let t = Table::new(pole(), None, Some(Days::new(Records::new(&rows)).unwrap())).unwrap();
    assert!(t.orientation(0.).is_ok());
    assert_eq!(t.orientation(1.), Err(Ut1Range));
    assert_eq!(t.orientation(3.), Err(InvalidDay(3)));
    assert_eq!(t.orientation(4.), Err(DayCoverage));
}

#[test]
fn fixed_parameters_and_composed_matrices_check_their_own_outputs() {
    let table = Table::new(pole(), None, None).unwrap();
    let records = [Leap::new(0, 32).unwrap()];
    let leaps = Leaps::new(Records::new(&records)).unwrap();
    let resolve = |p| {
        table.resolve(
            Instant { sec: 0, fs: 0 },
            Scale::Utc,
            Some(p),
            &leaps,
            Predicted::Reject,
        )
    };
    assert_eq!(
        resolve(Eop {
            dx_rad: f64::INFINITY,
            ..Eop::default()
        }),
        Err(OrientationError::InvalidEop)
    );
    assert_eq!(
        resolve(Eop {
            ut1_minus_utc_s: -0.9,
            ..Eop::default()
        }),
        Err(OrientationError::Ut1Range)
    );
    let mut bad = resolve(Eop::default()).unwrap();
    bad.era_rad = f64::NAN;
    for axes in [Axes::Gcrf, Axes::Eme2000] {
        assert_eq!(
            table.factors(bad, axes),
            Err(OrientationError::NumericalRange)
        );
        for direction in [Direction::Forward, Direction::Inverse] {
            assert_eq!(
                table.matrix(bad, axes, direction),
                Err(OrientationError::NumericalRange)
            );
        }
    }
}
