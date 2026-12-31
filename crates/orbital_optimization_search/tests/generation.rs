use orbital_optimization_search::{
    grid::{Cell, Error as GridError, Grid},
    neighborhood::*,
};
use Number::{Float, Integer};

fn axis(name: &[u8]) -> Axis<'_> {
    Axis {
        name,
        value: Integer(0),
        step: Integer(1),
        bounds: None,
    }
}

#[test]
fn ordered_poll_matches_enumeration_before_filtering() {
    let names: Vec<_> = (0..32).map(|i| format!("p{i:02}")).collect();
    for limit in [1, DEFAULT_ALTERNATIVES, MAX_ALTERNATIVES] {
        for bounded in [false, true] {
            let mut axes: Vec<_> = names
                .iter()
                .enumerate()
                .rev()
                .map(|(i, name)| {
                    let bounds = bounded.then_some((
                        Integer(if i % 2 == 0 { 0 } else { -1 }),
                        Integer(if i % 3 == 0 { 0 } else { 1 }),
                    ));
                    Axis {
                        bounds,
                        ..axis(name.as_bytes())
                    }
                })
                .collect();
            let poll = generate(&mut axes, limit).unwrap();
            assert_eq!(poll.attempts.len(), 64);
            let feasible: Vec<_> = (0..64)
                .filter(|j| {
                    !bounded
                        || if j % 2 == 0 {
                            j / 2 % 2 != 0
                        } else {
                            j / 2 % 3 != 0
                        }
                })
                .collect();
            assert_eq!(poll.alternatives, limit.min(feasible.len() + 1));
            assert_eq!(poll.truncated, (feasible.len() + 1).saturating_sub(limit));
            for (k, name) in names.iter().enumerate() {
                assert_eq!(poll.seed[k].name, name.as_bytes());
                for (j, dir, delta, reason) in [
                    (2 * k, Direction::Decrease, -1, Outcome::BelowMinimum),
                    (2 * k + 1, Direction::Increase, 1, Outcome::AboveMaximum),
                ] {
                    let outcome = match feasible.iter().position(|&idx| idx == j) {
                        None => reason,
                        Some(i) if i + 1 < limit => Outcome::Offered,
                        _ => Outcome::AlternativeLimit,
                    };
                    assert_eq!(
                        poll.attempts[j],
                        Attempt {
                            generation: j + 1,
                            axis: k,
                            direction: dir,
                            delta: Integer(delta),
                            to: Integer(delta.into()),
                            outcome
                        }
                    );
                }
            }
        }
    }
}

#[test]
fn preserves_numeric_kinds_and_exact_bounds() {
    let mut axes = [
        Axis {
            value: Integer(i64::MAX),
            step: Integer(i64::MAX),
            ..axis(b"a")
        },
        Axis {
            value: Integer(1 << 53),
            bounds: Some((Integer(0), Float((1_u64 << 53) as f64))),
            ..axis(b"b")
        },
        Axis {
            value: Float(1e16),
            step: Float(1.0),
            ..axis(b"c")
        },
        Axis {
            value: Integer(i64::MIN),
            step: Float(0.5),
            ..axis(b"d")
        },
        Axis {
            value: Float(-0.0),
            step: Float(f64::from_bits(1)),
            bounds: Some((Integer(0), Integer(1))),
            ..axis(b"e")
        },
    ];
    let poll = generate(&mut axes, 17).unwrap();
    let rows = &poll.attempts;
    assert_eq!(rows[1].to, Integer(2 * i128::from(i64::MAX)));
    assert_eq!(rows[3].outcome, Outcome::AboveMaximum);
    assert_eq!(rows[4].to, Float(1e16));
    assert_eq!(rows[4].to, rows[5].to);
    assert_eq!(rows[6].to, Float(i64::MIN as f64));
    assert_eq!(rows[8].outcome, Outcome::BelowMinimum);
    assert_eq!(rows[9].to, Float(f64::from_bits(1)));
}

#[test]
fn rejects_invalid_inputs_and_overflow_even_after_limit() {
    let a = axis(b"a");
    assert_eq!(generate(&mut [], 17).unwrap_err(), Error::AxisCount);
    assert_eq!(generate(&mut [a; 33], 17).unwrap_err(), Error::AxisCount);
    assert_eq!(generate(&mut [a, a], 17).unwrap_err(), Error::DuplicateName);
    for limit in [0, 66] {
        assert_eq!(generate(&mut [a], limit).unwrap_err(), Error::InvalidLimit);
    }
    for (bad, err) in [
        (
            Axis {
                step: Integer(i64::MIN),
                ..a
            },
            Error::InvalidStep,
        ),
        (
            Axis {
                step: Float(-0.0),
                ..a
            },
            Error::InvalidStep,
        ),
        (
            Axis {
                step: Float(f64::NAN),
                ..a
            },
            Error::NonFinite,
        ),
        (
            Axis {
                value: Float(f64::INFINITY),
                ..a
            },
            Error::NonFinite,
        ),
        (
            Axis {
                bounds: Some((Float(f64::NEG_INFINITY), Integer(1))),
                ..a
            },
            Error::NonFinite,
        ),
        (
            Axis {
                bounds: Some((Integer(1), Integer(0))),
                ..a
            },
            Error::InvertedBounds,
        ),
        (
            Axis {
                bounds: Some((Integer(1), Integer(2))),
                ..a
            },
            Error::SeedOutsideBounds,
        ),
        (
            Axis {
                value: Float(f64::MAX),
                step: Float(f64::MAX),
                ..a
            },
            Error::Overflow,
        ),
    ] {
        assert_eq!(generate(&mut [bad], 1).unwrap_err(), err);
    }
}

#[test]
fn grid_pages_preserve_all_ordinals() {
    let grid = Grid::new(2, 3).unwrap();
    assert_eq!(
        grid.iter()
            .map(|c| (c.ordinal, c.epoch, c.delta))
            .collect::<Vec<_>>(),
        [
            (1, 1, 1),
            (2, 1, 2),
            (3, 1, 3),
            (4, 2, 1),
            (5, 2, 2),
            (6, 2, 3)
        ]
    );
    assert!(grid.page(7, 1).is_err());
    assert!(grid.page(0, 0).is_err());
    assert_eq!(grid.page(6, 1).unwrap().len(), 0);
    assert_eq!(grid.cell(0), None);
    assert_eq!(grid.cell(7), None);
    for (e, d) in [(0, 1), (1, 0)] {
        assert_eq!(Grid::new(e, d).unwrap_err(), GridError::EmptyAxis);
    }
    assert_eq!(
        Grid::new(usize::MAX, 2).unwrap_err(),
        GridError::SizeOverflow
    );
    let big = Grid::new(usize::MAX, 1).unwrap();
    assert_eq!(
        big.cell(1),
        Some(Cell {
            ordinal: 1,
            epoch: 1,
            delta: 1
        })
    );
    assert_eq!(
        big.page(usize::MAX - 1, 512).unwrap().next(),
        Some(Cell {
            ordinal: usize::MAX,
            epoch: usize::MAX,
            delta: 1
        })
    );
    let grid = Grid::new(64, 65).unwrap();
    let expected = (1..=64)
        .flat_map(|e| (1..=65).map(move |d| (e, d)))
        .enumerate();
    let actual = (0..grid.len())
        .step_by(512)
        .flat_map(|start| grid.page(start, 512).unwrap());
    assert!(actual.eq(expected.map(|(i, (epoch, delta))| Cell {
        ordinal: i + 1,
        epoch,
        delta
    })));
}
