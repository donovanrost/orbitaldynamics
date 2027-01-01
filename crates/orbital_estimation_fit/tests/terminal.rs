//! Final ground evaluation, including 6 prior rows, two complete folds and 22 tail rows.
use orbital_estimation_fit::*;
use std::sync::Arc;

fn values(line: &str, prefix: &str) -> Vec<f64> {
    line.strip_prefix(prefix)
        .unwrap()
        .split_whitespace()
        .map(|word| f64::from_bits(u64::from_str_radix(word, 16).unwrap()))
        .collect()
}

fn check(actual: &[f64], expected: &[f64]) {
    assert_eq!(actual.len(), expected.len());
    for (i, (a, b)) in actual.iter().zip(expected).enumerate() {
        assert!(
            (a - b).abs() <= 1e-12 * b.abs().max(1.),
            "component {i}: {a} vs {b}"
        );
    }
}

#[test]
fn recorded_terrestrial_pv_terminal_iteration() {
    let mut lines = include_str!("../../../packages/orbital_estimation/test/fixtures/fit_arc.txt")
        .lines()
        .skip_while(|line| !line.starts_with("terminal "));
    let v = values(lines.next().unwrap(), "terminal 1 ");
    let previous = values(lines.next().unwrap(), "previous ");
    let mut transitions = Vec::new();
    let mut residuals = Vec::new();
    for i in 0..24 {
        let sample = values(lines.next().unwrap(), &format!("sample {i} "));
        transitions.extend_from_slice(&sample[6..42]);
        residuals.push(std::array::from_fn::<_, 6, _>(|j| {
            sample[42 + j] - sample[j]
        }));
    }
    let mut observations = vec![];
    let mut diagnostics = vec![];
    for i in 0..24 {
        let row = values(lines.next().unwrap(), &format!("accepted 6 {i} {i} "));
        observations.push(Noise {
            lower: row[..21].to_vec(),
            whitening: Whitening::Lower,
            threshold: Some(v[77]),
            raw_transform: Some(row[21..57].to_vec()),
            raw_lower: Some(row[57..78].to_vec()),
        });
        diagnostics.push(row[78..].to_vec());
    }
    let problem = Problem {
        scales: v[6..12].to_vec(),
        force_count: 0,
        observations,
        prior: Some(Prior {
            mean: v[12..18].to_vec(),
            lower: v[18..39].to_vec(),
            rows: v[39..75].to_vec(),
        }),
        editing: true,
        warmup: 1,
        tolerance: v[78],
        divergence_limit: 2,
        max_iterations: 10,
    };
    let trial = Trial {
        x: v[..6].to_vec(),
        transitions,
        reports: vec![23],
        updates: 1,
        previous: Some(Previous {
            accepted: (0..24).collect(),
            cost: previous[0],
            norm: previous[1],
            increases: 0,
        }),
    };
    let mut fit = Iteration::begin(Arc::new(problem), trial).unwrap();
    for (i, residual) in residuals.iter().enumerate() {
        let record = fit
            .push(Evaluation::Measured {
                residual,
                design: Design::Cartesian(i),
            })
            .unwrap();
        let RowOutcome::Measured {
            edited: false,
            distance,
            raw,
            whitened,
        } = record
        else {
            panic!("unexpected exclusion at {i}")
        };
        check(
            &[&raw[..], &whitened[..], &[distance]].concat(),
            &diagnostics[i],
        );
    }
    let out = fit.finish().unwrap();
    assert_eq!(out.decision, Decision::Converged);
    assert_eq!(
        (out.accepted, out.edited, out.invalid, out.increases),
        (24, 0, 0, 0)
    );
    assert_eq!(out.state, &v[..6]);
    check(
        &[
            &out.step[..],
            &[out.norm, out.cost, out.prior_cost, out.wrms.unwrap()],
        ]
        .concat(),
        &values(lines.next().unwrap(), "solution "),
    );
    let u = out.uncertainty.unwrap();
    check(
        &[&u.covariance[..], &u.correlation[..], &u.mapped[0][..]].concat(),
        &values(lines.next().unwrap(), "converged "),
    );
    assert!(lines.next().is_none());
}
