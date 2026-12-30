use orbital_orientation::*;

fn epoch(sec: i64, fs: i64, scale: Scale) -> Epoch {
    Epoch {
        label: Instant { sec, fs },
        scale,
    }
}

#[test]
fn civil_labels_and_si_duration_have_different_boundaries() {
    let u = 536_500_800;
    for after in [35, 37] {
        let rows = [Leap::new(u, after).unwrap(), Leap::new(0, 36).unwrap()];
        let leaps = Leaps::new(Records::new(&rows)).unwrap();
        let midnight = epoch(u, 0, Scale::Utc);
        let previous = epoch(u - 1, 0, Scale::Utc);
        if after == 35 {
            assert_eq!(
                previous.convert(Scale::Tt, &leaps),
                Err(OrientationError::CivilDiscontinuity)
            );
            assert_eq!(
                midnight.elapsed_fs(epoch(u - 2, 1, Scale::Utc), &leaps),
                Ok(999_999_999_999_999)
            );
        } else {
            assert_eq!(
                midnight.elapsed_fs(previous, &leaps),
                Ok(2_000_000_000_000_000)
            );
            assert_eq!(
                epoch(u + 36, 0, Scale::Tai).convert(Scale::Utc, &leaps),
                Err(OrientationError::CivilDiscontinuity)
            );
        }
        let tt = midnight.convert(Scale::Tt, &leaps).unwrap();
        assert_eq!(tt, epoch(u + after + 32, 184_000_000_000_000, Scale::Tt));
        assert_eq!(tt.convert(Scale::Utc, &leaps), Ok(midnight));
        let adjacent = epoch(u, 1, Scale::Utc);
        assert_eq!(adjacent.label.project(), midnight.label.project());
        assert_eq!(midnight.elapsed_fs(adjacent, &leaps), Ok(-1));
    }
}

#[test]
fn target_spin_and_composition() {
    let spin = Kinematic {
        matrix: [[0., 1., 0.], [-1., 0., 0.], [0., 0., 1.]],
        omega: [0., 0., 0.25],
    };
    let (r, v) = spin.unapply([2., 0., 0.], [0.; 3]);
    assert_eq!((r, v), ([0., 2., 0.], [-0.5, 0., 0.]));
    assert_eq!(spin.apply(r, v), ([2., 0., 0.], [0.; 3]));
    assert_eq!(spin.inverse().apply([2., 0., 0.], [0.; 3]), (r, v));
    assert_eq!(spin.compose(spin.inverse()).apply(r, v), (r, v));
}

#[test]
fn node_needs_a_permitted_rate_interval() {
    let grid = Grid {
        first_tt_s: 0.,
        step_s: 86400.,
        samples: Records::new(&[[0.; 3]; 8]),
    };
    let pole = Pole {
        grid,
        last_tt_s: 172800.,
        bias: [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]],
    };
    let row = |i: f64, ut: f64, reject| {
        DailyRow::new(
            i * 86400.,
            0.,
            ut,
            [0.; 2],
            [0.; 2],
            Policy {
                reject_interval: reject,
                ..Policy::default()
            },
        )
    };
    let rows = [row(0., 0., false), row(1., 0.1, true), row(2., 0.3, false)];
    let leaps = Leaps::new(Records::new(&[])).unwrap();
    let at = epoch(86400, 0, Scale::Tai);
    for n in [1, 3] {
        let days = Days::new(Records::new(&rows[..n])).unwrap();
        let table = Table::new(pole, None, Some(days)).unwrap();
        if n == 1 {
            assert!(matches!(
                table.resolve_state(epoch(0, 0, Scale::Tai), None, &leaps, Predicted::Accept),
                Err(OrientationError::MissingRate(0))
            ));
        } else {
            let left = table
                .resolve_state(at, None, &leaps, Predicted::Reject)
                .unwrap();
            let right = table
                .resolve_state(at, None, &leaps, Predicted::Accept)
                .unwrap();
            assert_eq!(left.eop, right.eop);
            assert_eq!(left.rates.ut1_rate, 0.1 / 86400.);
            assert_eq!(right.rates.ut1_rate, (0.3 - 0.1) / 86400.);
            assert!(matches!(
                table.resolve_state(epoch(86400, 1, Scale::Tai), None, &leaps, Predicted::Reject),
                Err(OrientationError::PredictedInterval(1))
            ));
        }
    }
}

#[test]
fn circular_179_at_j2000_rounds_only_the_offset() {
    // Foundation epoch_reference.json gives -9.575743486095214e-5 s at TT noon.
    let leaps = Leaps::new(Records::new(&[])).unwrap();
    for fs in [0, 1] {
        assert_eq!(
            epoch(0, fs, Scale::Tt).convert(Scale::Tdb, &leaps),
            Ok(epoch(-1, 999_904_242_565_139 + fs, Scale::Tdb))
        );
        assert_eq!(
            epoch(0, fs, Scale::Tdb).convert(Scale::Tt, &leaps),
            Ok(epoch(0, 95_757_434_861 + fs, Scale::Tt))
        );
    }
}

#[test]
fn differentiated_rotation_matches_target_axis_spin_in_both_directions() {
    let cubic = Interpolation::Cubic;
    let rows = [0., 1., 2., 3.].map(|i| {
        DailyRow::new(
            i * 86400.,
            37.,
            -36.8 - 0.004 * i * i,
            [0.12 * i * i, 0.25 * i],
            [0.15 * i, 0.33 * i * i],
            Policy {
                ut1: cubic,
                polar_motion: cubic,
                celestial_pole: cubic,
                ..Policy::default()
            },
        )
    });
    let cip = std::array::from_fn::<_, 9, _>(|i| {
        let x = i as f64;
        [1e-4 * x, 2e-5 * x * x, 3e-8 * x]
    });
    let corrections = std::array::from_fn::<_, 9, _>(|i| {
        let x = i as f64;
        [0.03 * x, 0.05 * x * x, 0.002 * x]
    });
    let grid = Grid {
        first_tt_s: 0.,
        step_s: 86400.,
        samples: Records::new(&cip),
    };
    let pole = Pole {
        grid,
        last_tt_s: 3. * 86400.,
        bias: [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]],
    };
    let table = Table::new(
        pole,
        Some(Grid {
            samples: Records::new(&corrections),
            ..grid
        }),
        Some(Days::new(Records::new(&rows)).unwrap()),
    )
    .unwrap();
    let leaps = Leaps::new(Records::new(&[])).unwrap();
    let at = |dt, direction| {
        let t = table
            .resolve_state(
                epoch(130000 + dt, 0, Scale::Tai),
                None,
                &leaps,
                Predicted::Reject,
            )
            .unwrap();
        table
            .kinematic(t, Axes::Gcrf, direction, Order::Prepared)
            .unwrap()
    };
    for direction in [Direction::Forward, Direction::Inverse] {
        let tr = at(0, direction);
        let derivative = |h: i64| {
            let plus = at(h, direction).matrix;
            let minus = at(-h, direction).matrix;
            // Off-diagonal entries of M' Mᵀ = −[ω]×.
            [(1, 2), (2, 0), (0, 1)].map(|(i, j)| {
                (0..3)
                    .map(|k| (plus[i][k] - minus[i][k]) * tr.matrix[j][k])
                    .sum::<f64>()
                    / (2. * h as f64)
            })
        };
        let fine = derivative(20);
        let coarse = derivative(40);
        for i in 0..3 {
            let slope = (4. * fine[i] - coarse[i]) / 3.;
            assert!(
                (tr.omega[i] - slope).abs() < 2e-16,
                "{direction:?} {i} {slope} {:?}",
                tr.omega
            );
        }
    }
    let inverse = at(0, Direction::Inverse);
    let [_, y, z] = at(0, Direction::Forward).omega;
    let (_, v) = inverse.apply([6378., 0., 0.], [0.; 3]);
    let expected = rotate(inverse.matrix, [0., 6378. * z, -6378. * y]);
    for i in 0..3 {
        assert!((v[i] - expected[i]).abs() < 2e-15);
    }
}
