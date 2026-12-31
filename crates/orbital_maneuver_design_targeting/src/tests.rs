use super::*;
fn row(residual: f64, gradient: &[f64]) -> Row {
    Row {
        residual,
        gradient: gradient.to_vec(),
    }
}
const CONTROL: Control = Control {
    lower: -10.0,
    upper: 10.0,
    scale: 1.0,
    max_step: 10.0,
};
fn request(step: &Step) -> &Pending {
    let Action::Evaluate(p) = &step.action else {
        panic!("{step:?}")
    };
    p
}
fn done(step: &Step, status: Status) {
    assert!(
        matches!(&step.action,Action::Done(s) if s==&status),
        "{step:?}"
    );
}

#[test]
fn rectangular_solutions_and_ties() {
    let solve = |a: &[Vec<f64>], b: &[f64]| {
        linear::solve(a, b, &(0..a[0].len()).collect::<Vec<_>>()).unwrap()
    };
    let s = solve(&[vec![0., 10.], vec![1., 0.], vec![1., 0.]], &[10., 1., 3.]).unwrap();
    assert!((s.ratio - 2f64.sqrt() / 10.).abs() < 1e-14);
    assert!((s.delta[0] - 2.).abs() < 1e-14);
    assert_eq!(s.delta[1], 1.);
    let s = solve(&[vec![1., 1., 0.], vec![0., 0., 3.]], &[2., 6.]).unwrap();
    for (x, want) in s.delta.iter().zip([1., 1., 2.]) {
        assert!((x - want).abs() < 1e-14);
    }
    for (a, rank, controls) in [
        (vec![vec![1., 1.], vec![2., 2.]], 1, vec![1]),
        (vec![vec![1., 1., 0.], vec![2., 2., 0.]], 1, vec![0, 1, 2]),
        (vec![vec![1., 0.], vec![0., 1e-12]], 1, vec![1]),
        (
            vec![vec![0., 0., 2.], vec![0.; 3], vec![0.; 3]],
            1,
            vec![0, 1],
        ),
    ] {
        assert!(
            matches!(solve(&a,&vec![0.;a.len()]),Err(Status::RankDeficient{rank:r,controls:c}) if r==rank && c==controls)
        );
    }
}

#[test]
fn scaled_projection_replay_and_convergence_before_limit() {
    let c = Control {
        scale: 2.,
        upper: 3.,
        max_step: 3.,
        ..CONTROL
    };
    let s = start(vec![c], vec![2.], 1, vec![0.], vec![row(-12., &[2.])]).unwrap();
    assert_eq!(s.merit, 18.);
    let p = request(&s);
    assert_eq!(p.coordinates().next(), Some(Coordinate::Upper));
    for _ in 0..2 {
        let next = p.supply(Trial::Evaluated(vec![row(-2., &[2.])])).unwrap();
        done(&next, Status::Converged);
        assert_eq!(next.accepted.unwrap().step_norm, 1.5);
    }
    done(
        &start(vec![c], vec![1.], 0, vec![0.], vec![row(2., &[0.])]).unwrap(),
        Status::MaxIterations,
    );
}

#[test]
fn freeze_outward_and_retry_in_order() {
    let s = start(
        vec![CONTROL; 3],
        vec![1.],
        2,
        vec![10., 0., -10.],
        vec![row(-4., &[1., 1., -1.])],
    )
    .unwrap();
    assert_eq!(request(&s).point(), [10., 4., -10.]);
    let half = request(&s)
        .supply(Trial::Failed { reportable: true })
        .unwrap();
    assert_eq!(request(&half).point(), [10., 2., -10.]);
    let next = request(&half)
        .supply(Trial::Evaluated(vec![row(-2., &[1., 1., -1.])]))
        .unwrap();
    assert_eq!(request(&next).point(), [10., 4., -10.]);
    let a = next.accepted.unwrap();
    assert_eq!(a.active, [0, 2]);
    assert_eq!(a.alpha, 0.5);
    assert_eq!(a.rank, 1);
}

#[test]
fn later_failure_replaces_reason_and_successful_ties_do_not_clear_it() {
    for reportable in [false, true] {
        let mut s = start(
            vec![CONTROL; 2],
            vec![1.],
            2,
            vec![10., 0.],
            vec![row(-4., &[1., 1.])],
        )
        .unwrap();
        for i in 0..20 {
            let p = request(&s);
            assert_eq!(p.point()[1], 4.0 / (1 << i) as f64);
            s = p
                .supply(match i {
                    0 => Trial::Failed { reportable: true },
                    2 => Trial::Failed { reportable },
                    _ => Trial::Evaluated(vec![row(-4., &[1., 1.])]),
                })
                .unwrap();
        }
        done(
            &s,
            if reportable {
                Status::InfeasibleTrial
            } else {
                Status::BoundStall(vec![0])
            },
        );
        assert_eq!((s.counts.attempts, s.counts.evaluations), (21, 19));
    }
}

#[test]
fn rejects_invalid_rows_and_arithmetic() {
    let begin = |r| start(vec![CONTROL], vec![1.], 1, vec![0.], vec![r]);
    assert_eq!(begin(row(1., &[])).unwrap_err(), Error::Shape);
    assert_eq!(begin(row(1., &[f64::NAN])).unwrap_err(), Error::NonFinite);
    assert_eq!(begin(row(f64::MAX, &[1.])).unwrap_err(), Error::NonFinite);
}

#[test]
fn rank_loss_after_removal_reports_the_blocking_bound() {
    let s = start(
        vec![CONTROL; 3],
        vec![1., 1.],
        2,
        vec![10., 0., 0.],
        vec![row(-4., &[1., 0., 0.]), row(-3., &[0., 1., 1.])],
    )
    .unwrap();
    done(&s, Status::BoundStall(vec![0]));
}

#[test]
fn scaled_least_squares_weights_rows_before_projection() {
    let s = start(
        vec![Control {
            scale: 2.,
            ..CONTROL
        }],
        vec![1., 2.],
        1,
        vec![0.],
        vec![row(-2., &[1.]), row(-7., &[1.])],
    )
    .unwrap();
    assert!((request(&s).point()[0] - 3.).abs() < 1e-14);
    let s = request(&s)
        .supply(Trial::Evaluated(vec![row(1., &[1.]), row(-4., &[1.])]))
        .unwrap();
    done(&s, Status::MaxIterations);
    assert!((s.accepted.unwrap().step_norm - 1.5).abs() < 1e-14);
}
