use orbital_estimation_fit::*;
use std::sync::Arc;

fn identity() -> Vec<f64> {
    (0..36).map(|i| if i % 7 == 0 { 1. } else { 0. }).collect()
}
fn noise() -> Noise {
    Noise {
        lower: vec![1.],
        whitening: Whitening::Lower,
        threshold: Some(9.),
        raw_transform: None,
        raw_lower: None,
    }
}
fn problem(count: usize) -> Problem {
    Problem {
        scales: vec![1.; 6],
        force_count: 0,
        prior: None,
        observations: (0..count).map(|_| noise()).collect(),
        editing: true,
        warmup: 1,
        tolerance: 0.001,
        divergence_limit: 2,
        max_iterations: 10,
    }
}
fn trial() -> Trial {
    Trial {
        x: vec![0.; 6],
        transitions: identity(),
        reports: vec![0],
        updates: 1,
        previous: None,
    }
}
fn measured(r: &[f64]) -> Evaluation<'_> {
    Evaluation::Measured {
        residual: r,
        design: Design::Cartesian(0),
    }
}

#[test]
fn gate_is_strict_and_precedes_validation() {
    let mut it = Iteration::begin(Arc::new(problem(2)), trial()).unwrap();
    let row = |r| Evaluation::Measured {
        residual: r,
        design: Design::Invalid,
    };
    assert!(matches!(
        it.push(row(&[4.])),
        Ok(RowOutcome::Measured { edited: true, .. })
    ));
    let failure = Failure {
        index: Some(1),
        cause: Cause::InvalidPartials,
    };
    assert_eq!(it.push(row(&[3.])), Err(failure));
    assert_eq!(it.finish(), Err(failure));
}

#[test]
fn fold_and_tail_report_at_different_times() {
    let mut p = problem(64);
    p.observations[0].lower[0] = 1e-155;
    let mut it = Iteration::begin(Arc::new(p), trial()).unwrap();
    for _ in 0..63 {
        it.push(measured(&[0.])).unwrap();
    }
    assert_eq!(
        it.push(measured(&[0.])),
        Err(Failure {
            index: Some(63),
            cause: Cause::Overflow(Stage::Fold)
        })
    );
    let mut p = problem(2);
    for o in &mut p.observations {
        o.lower[0] = 1e-308;
    }
    let mut t = trial();
    t.transitions[0] = 1.5;
    let mut it = Iteration::begin(Arc::new(p), t).unwrap();
    for _ in 0..2 {
        it.push(measured(&[0.])).unwrap();
    }
    assert_eq!(it.finish().unwrap_err().cause, Cause::Overflow(Stage::Tail));
}

#[test]
fn failures_are_indexed_before_the_next_evaluation() {
    for (stage, r, scale, stm, lower, transform) in [
        (Stage::Whitening, 2., 1., 1., 1e-309, None),
        (Stage::Distance, 1., 1., 1., 1e-155, None),
        (Stage::Raw, 2., 1., 1., 1., Some(vec![1e308])),
        (Stage::Scale, 0., 2., 1e308, 1., None),
    ] {
        let mut p = problem(3);
        p.scales[0] = scale;
        p.observations[1].lower[0] = lower;
        p.observations[1].raw_transform = transform;
        let mut t = trial();
        t.transitions[0] = stm;
        let e = run(
            Arc::new(p),
            t,
            &[Evaluation::Disabled, measured(&[r]), measured(&[])],
        )
        .unwrap_err();
        assert_eq!(
            e,
            Failure {
                index: Some(1),
                cause: Cause::Overflow(stage)
            }
        );
    }
    let mut t = trial();
    t.transitions[0] = 1e308;
    let blocks = [(0, vec![2.; 6])];
    let e = run(
        Arc::new(problem(1)),
        t,
        &[Evaluation::Measured {
            residual: &[0.],
            design: Design::Blocks {
                blocks: &blocks,
                direct: &[],
            },
        }],
    )
    .unwrap_err();
    assert_eq!(e.cause, Cause::Overflow(Stage::Design));
}

#[test]
fn independent_scalar_information_sum_across_two_folds() {
    let mut t = trial();
    t.previous = Some(Previous {
        accepted: (0..23).collect(),
        cost: 1.,
        norm: 0.,
        increases: 0,
    });
    let mut p = problem(23);
    for o in &mut p.observations {
        o.lower = (1..=6)
            .flat_map(|i| std::iter::repeat_n(0., i - 1).chain([2.]))
            .collect();
        o.whitening = Whitening::Diagonal(vec![0.5; 6]);
    }
    let mut it = Iteration::begin(Arc::new(p), t).unwrap();
    for _ in 0..23 {
        it.push(measured(&[0.; 6])).unwrap();
    }
    let result = it.clone().finish().unwrap();
    assert_eq!(result, it.finish().unwrap());
    assert_eq!(result.decision, Decision::Converged);
    let u = result.uncertainty.unwrap();
    assert_eq!(u.mapped[0], u.covariance);
    for (x, i) in u.covariance.iter().zip(identity()) {
        assert!((x - 4. * i / 23.).abs() < 1e-14);
    }
}
