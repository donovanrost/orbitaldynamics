//! Bind absolute model seconds to Earth orientation without a runtime clock.
use orbital_orientation::{
    Axes, DailyRow, Days, Direction, Epoch, Grid, Interpolation, Leaps, Order, Pole, Policy,
    Predicted, Records, Scale, Table, V,
};
use orbital_trajectory::ephemeris::{Clock, instant};

fn near(a: V, b: V, tolerance: f64) {
    for (x, y) in a.into_iter().zip(b) {
        assert!((x - y).abs() < tolerance);
    }
}

fn main() {
    let clock = Clock::J2000(Scale::Tdb);
    let leaps = Leaps::new(Records::new(&[])).unwrap();
    for line in include_str!("grid.txt").lines() {
        let data: Vec<f64> = line
            .split_whitespace()
            .map(|s| s.parse().unwrap())
            .collect();
        let start = data[0];
        let (header, rest) = data[1..].split_at(12);
        let (knots, rows) = rest.split_at(rest.len() - 5 * (7 + 6));
        let (daily, expected) = rows.split_at(5 * 7);
        let (samples, tail) = knots.as_chunks::<3>();
        assert!(tail.is_empty());
        let pole = Pole {
            grid: Grid {
                first_tt_s: header[0],
                step_s: header[2],
                samples: Records::new(samples),
            },
            last_tt_s: header[1],
            bias: std::array::from_fn(|i| std::array::from_fn(|j| header[3 + 3 * i + j])),
        };

        // Five synthetic midnights. Only interior intervals use cubic support.
        let cubic = Interpolation::Cubic;
        let rows = std::array::from_fn::<_, 5, _>(|i| {
            let d = &daily[i * 7..];
            DailyRow::new(
                d[0],
                d[1],
                d[2],
                [d[3], d[4]],
                [d[5], d[6]],
                Policy {
                    ut1: cubic,
                    polar_motion: cubic,
                    celestial_pole: cubic,
                    ..Policy::default()
                },
            )
        });
        let days = Days::new(Records::new(&rows)).unwrap();
        let table = Table::new(pole, None, Some(days)).unwrap();

        // Integrator stages can revisit an earlier absolute model time.
        let end = start + 6000.;
        for (t, reference) in [start, end, end.next_down(), start + 1., start]
            .into_iter()
            .zip(expected.chunks_exact(6))
        {
            let label = instant(t).unwrap();
            let at = Epoch {
                label,
                scale: Scale::Tdb,
            };
            let resolved = table
                .resolve_state(at, None, &leaps, Predicted::Reject)
                .unwrap();
            let transform = |direction| {
                table
                    .kinematic(resolved, Axes::Eme2000, direction, Order::Prepared)
                    .unwrap()
            };
            let (r, v) = ([7000., 0., 0.], [0., 7.55, 0.]);
            let (p, u) = transform(Direction::Forward).apply(r, v);
            assert_ne!(resolved.rates.ut1_rate, 0.);
            assert!(resolved.rates.pole_rad_s.iter().all(|x| *x != 0.));
            near(p, reference[..3].try_into().unwrap(), 2e-8);
            near(u, reference[3..].try_into().unwrap(), 2e-11);
            let (back, velocity) = transform(Direction::Inverse).apply(p, u);
            near(back, r, 1e-9);
            near(velocity, v, 1e-12);
        }
        let mut adjacent = instant(end).unwrap();
        adjacent.fs += 1;
        assert!(clock.split(adjacent).unwrap().projected(clock).is_err());
        println!("Earth EME2000 ↔ ITRF at {start} TDB passed");
    }
}
