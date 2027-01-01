//! Replay two prepared iterations without a propagator, BEAM or estimator callback.
mod arc {
    include!("../arc.rs");
}
use orbital_estimation_fit::*;
use orbital_estimation_measurement::Outcome as Measurement;
use std::sync::Arc;

fn numbers(words: &[&str]) -> Vec<f64> {
    words
        .iter()
        .map(|s| f64::from_bits(u64::from_str_radix(s, 16).unwrap()))
        .collect()
}
fn check(a: &[f64], b: &[f64], eps: f64) {
    assert_eq!(a.len(), b.len());
    for (i, (x, y)) in a.iter().zip(b).enumerate() {
        assert!(
            (x - y).abs() <= eps * y.abs().max(1.),
            "component {i}: {x} vs {y}"
        );
    }
}
fn main() {
    let (mixed, fixes) = arc::prepared();
    let mut lines = include_str!("../fit_arc.txt")
        .lines()
        .map(|l| l.split_whitespace().collect::<Vec<_>>());
    for terminal in [false, true] {
        let header = lines.next().unwrap();
        assert_eq!(header[0], if terminal { "terminal" } else { "mixed" });
        let v = numbers(&header[2..]);
        let mut p = Problem {
            scales: v[6..12].to_vec(),
            force_count: 0,
            prior: Some(Prior {
                mean: v[12..18].to_vec(),
                lower: v[18..39].to_vec(),
                rows: v[39..75].to_vec(),
            }),
            observations: vec![],
            editing: true,
            warmup: 1,
            tolerance: v[78],
            divergence_limit: 2,
            max_iterations: 10,
        };
        let mut t = Trial {
            x: v[..6].to_vec(),
            transitions: vec![],
            reports: vec![],
            updates: header[1].parse().unwrap(),
            previous: None,
        };
        if terminal {
            let prev = lines.next().unwrap();
            assert_eq!(prev[0], "previous");
            let old = numbers(&prev[1..]);
            t.previous = Some(Previous {
                accepted: (0..24).collect(),
                cost: old[0],
                norm: old[1],
                increases: 0,
            });
            t.reports.push(23);
        }
        let mut residuals = vec![];
        for slot in 0..if terminal { 24 } else { 4 } {
            let sample = lines.next().unwrap();
            assert_eq!(sample[0], "sample");
            assert_eq!(sample[1].parse::<usize>().unwrap(), slot);
            let x = numbers(&sample[2..]);
            t.transitions.extend_from_slice(&x[6..42]);
            if terminal {
                residuals.push((0..6).map(|j| x[42 + j] - x[j]).collect::<Vec<_>>());
            }
        }
        let mut blocks = vec![];
        let mut expected = vec![];
        let mut slots = vec![];
        for i in 0..if terminal { 24 } else { 22 } {
            let row = lines.next().unwrap();
            let mut noise = Noise {
                lower: vec![],
                whitening: Whitening::Lower,
                threshold: None,
                raw_transform: None,
                raw_lower: None,
            };
            let mut h = vec![];
            if row[0] == "disabled" {
                assert!(matches!(mixed[i], Measurement::Disabled));
                expected.push(vec![]);
                slots.push(None);
            } else {
                assert_eq!(row[0], "accepted");
                let n = row[1].parse::<usize>().unwrap();
                let a = row[2].parse::<usize>().unwrap();
                let b = row[3].parse::<usize>().unwrap();
                let data = numbers(&row[4..]);
                let k = n * (n + 1) / 2;
                noise.lower = data[..k].to_vec();
                noise.threshold = Some(
                    v[match n {
                        1 => 75,
                        2 => 76,
                        6 => 77,
                        _ => unreachable!(),
                    }],
                );
                expected.push(data[data.len() - 2 * n - 1..].to_vec());
                slots.push(Some(a));
                if terminal {
                    noise.raw_transform = Some(data[k..k + 36].to_vec());
                    noise.raw_lower = Some(data[k + 36..k + 57].to_vec());
                } else if n == 6 {
                    let fix = &fixes[a];
                    noise.raw_transform = Some(fix.inverse.into_iter().flatten().collect());
                    noise.raw_lower = Some(
                        fix.raw_lower
                            .iter()
                            .enumerate()
                            .flat_map(|(i, r)| r[..=i].iter().copied())
                            .collect(),
                    );
                } else {
                    noise.whitening = Whitening::Diagonal(
                        (1..=n)
                            .map(|j| 1. / noise.lower[j * (j + 1) / 2 - 1])
                            .collect(),
                    );
                    let Measurement::Evaluated { prediction, .. } = &mixed[i] else {
                        panic!()
                    };
                    h.push((a, prediction.start.iter().flatten().copied().collect()));
                    if let Some(end) = &prediction.end {
                        h.push((b, end.iter().flatten().copied().collect()));
                    }
                }
            }
            blocks.push(h);
            p.observations.push(noise);
        }
        let mut rows = vec![];
        for (i, slot) in slots.iter().enumerate() {
            let Some(slot) = slot else {
                rows.push(Evaluation::Disabled);
                continue;
            };
            let residual = if terminal {
                &residuals[i]
            } else {
                let Measurement::Evaluated { residuals, .. } = &mixed[i] else {
                    panic!()
                };
                residuals
            };
            let design = if blocks[i].is_empty() {
                Design::Cartesian(*slot)
            } else {
                Design::Blocks {
                    blocks: &blocks[i],
                    direct: &[],
                }
            };
            rows.push(Evaluation::Measured { residual, design });
        }
        let p = Arc::new(p);
        let mut rejected = Iteration::begin(
            p.clone(),
            Trial {
                x: t.x.clone(),
                transitions: vec![],
                reports: vec![],
                updates: 0,
                previous: None,
            },
        )
        .unwrap();
        assert_eq!(
            rejected.push(rows[0]),
            Err(Failure {
                index: Some(0),
                cause: Cause::InvalidPartials
            })
        );
        let (records, result) = run(p, t, &rows).unwrap();
        let eps = if terminal { 1e-12 } else { 2e-8 };
        for (record, values) in records.iter().zip(expected) {
            match record {
                RowOutcome::Disabled => assert!(values.is_empty()),
                RowOutcome::Measured {
                    edited: false,
                    distance,
                    raw,
                    whitened,
                } => {
                    check(
                        &[&raw[..], &whitened[..], &[*distance]].concat(),
                        &values,
                        eps,
                    );
                }
                _ => panic!("unexpected exclusion"),
            }
        }
        let solution = lines.next().unwrap();
        assert_eq!(solution[0], "solution");
        check(
            &[
                &result.step[..],
                &[
                    result.norm,
                    result.cost,
                    result.prior_cost,
                    result.wrms.unwrap(),
                ],
            ]
            .concat(),
            &numbers(&solution[1..]),
            eps,
        );
        let last = lines.next().unwrap();
        if terminal {
            assert_eq!(last[0], "converged");
            assert_eq!(result.decision, Decision::Converged);
            assert_eq!(result.state, &v[..6]);
            let u = result.uncertainty.unwrap();
            check(
                &[&u.covariance[..], &u.correlation[..], &u.mapped[0][..]].concat(),
                &numbers(&last[1..]),
                eps,
            );
            println!(
                "Recorded batch estimate at 830000000 UTC (Foundation), J2000 km and km/s {:?}, variance x {} km²",
                result.state, u.covariance[0]
            );
        } else {
            assert_eq!(last[0], "continue");
            assert_eq!(result.decision, Decision::Continue);
            assert_eq!(result.accepted, 21);
        }
    }
    assert!(lines.next().is_none());
}
