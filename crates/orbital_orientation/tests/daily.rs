//! Independent scalar ground Tree.prepare at fractional UTC times, using
//! Astro's leap.txt Bulletin A fixture with subdaily corrections disabled.
use orbital_orientation::*;

#[test]
fn off_grid_frame_motion() {
    let mut lines = include_str!("daily.txt").lines();
    let numbers = |line: &str| {
        line.split_whitespace()
            .map(|x| x.parse::<f64>().unwrap())
            .collect::<Vec<_>>()
    };
    let header = numbers(lines.next().unwrap());
    let samples: Vec<V> = header[12..]
        .chunks_exact(3)
        .map(|r| r.try_into().unwrap())
        .collect();
    let pole = Pole {
        grid: Grid {
            first_tt_s: header[0],
            step_s: header[2],
            samples: Records::new(&samples),
        },
        last_tt_s: header[1],
        bias: std::array::from_fn(|i| std::array::from_fn(|j| header[3 + 3 * i + j])),
    };
    let cubic = Interpolation::Cubic;
    let rows: Vec<_> = numbers(lines.next().unwrap())
        .chunks_exact(7)
        .map(|r| {
            DailyRow::new(
                r[0],
                r[1],
                r[2],
                [r[3], r[4]],
                [r[5], r[6]],
                Policy {
                    ut1: cubic,
                    polar_motion: cubic,
                    celestial_pole: cubic,
                    ..Policy::default()
                },
            )
        })
        .collect();
    let days = Days::new(Records::new(&rows)).unwrap();
    let leaps = [
        Leap::new(536500800, 37).unwrap(),
        Leap::new(536241600, 36).unwrap(),
    ];
    let earth = Earth {
        table: Table::new(pole, None, Some(days)).unwrap(),
        leaps: Leaps::new(Records::new(&leaps)).unwrap(),
        fixed: None,
        predicted: Predicted::Reject,
    };
    assert_eq!(lines.clone().count(), 3);
    for line in lines {
        let row = numbers(line);
        let at = Epoch {
            label: Instant {
                sec: row[0] as i64,
                fs: row[1] as i64,
            },
            scale: Scale::Utc,
        };
        let resolved = earth.resolve_state(at).unwrap();
        assert_ne!(resolved.rates.ut1_rate, 0.);
        assert!(resolved.rates.pole_rad_s.iter().all(|x| *x != 0.));
        let frame = earth.teme_to_gcrf(at).unwrap();
        assert_eq!(
            frame.matrix.map(|r| r.map(f64::to_bits)),
            earth
                .teme_to_gcrf_matrix(at)
                .unwrap()
                .map(|r| r.map(f64::to_bits))
        );
        let (r, v) = frame.apply([7000., 20., -11.], [0.25, 7.4, -1.2]);
        for (i, (x, y)) in r.into_iter().chain(v).zip(&row[2..]).enumerate() {
            assert!(
                (x - y).abs() < if i < 3 { 2e-8 } else { 2e-11 },
                "{i} {x} {y}"
            );
        }
        let edge = earth.teme_to_itrf(at).unwrap();
        let (_, velocity) = edge.apply([7000., 0., 0.], [0.; 3]);
        let expected = 7000. * 7.292115146706979e-5 * (1. + resolved.rates.ut1_rate);
        assert!((velocity.into_iter().map(|x| x * x).sum::<f64>().sqrt() - expected).abs() < 1e-14);
    }
}
