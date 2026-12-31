//! Borrow each synthetic daily series and its matching pole grid for one replay.
use orbital_orientation::{
    DailyRow, Days, Earth, Grid, Interpolation, Leaps, Pole, Policy, Predicted, Records, Table,
};

pub fn each(mut run: impl FnMut(f64, &Earth<'_>, &[f64])) {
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

        let earth = Earth {
            table,
            leaps: Leaps::new(Records::new(&[])).unwrap(),
            fixed: None,
            predicted: Predicted::Reject,
        };
        run(start, &earth, expected);
    }
}
