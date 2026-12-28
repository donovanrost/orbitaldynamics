mod support;
use orbital_estimation_navigation::{Status::*, *};
use std::{
    io::Write,
    process::{Command, Stdio},
};
use support::*;

fn bits(p: &Prior) -> Vec<u64> {
    p.state
        .iter()
        .chain(&p.factor)
        .map(|x| x.to_bits())
        .collect()
}

#[test]
fn exact_arc_exchange_and_arrival_policy() {
    let mut input = Vec::new();
    let mut expected = Vec::new();
    let mut s = Scratch::default();
    let predicted = coast();
    let good = fix(predicted.state);
    // Along the first innovation axis w[0] alone would also excite later
    // rows. Use the last column of chol(P+R) instead.
    let mut l = [[0.; 6]; 6];
    for i in 0..6 {
        for j in 0..=i {
            let mut v = good.covariance[i][j];
            for k in 0..=j {
                v += predicted.factor[i * (i + 1) / 2 + k] * predicted.factor[j * (j + 1) / 2 + k];
            }
            for k in 0..j {
                v -= l[i][k] * l[j][k];
            }
            l[i][j] = if i == j { v.sqrt() } else { v / l[j][j] };
        }
    }
    let inject = |sigma: f64| {
        let mut f = good;
        f.value[5] += sigma * l[5][5];
        f
    };
    let mut arc = |init: bool, p: Prior, ticks: Vec<(i64, Option<Fix>, Status)>| {
        input.extend((ticks.len() as u32).to_le_bytes());
        input.push(if init { 0 } else { 2 });
        input.extend(p.tag.to_le_bytes());
        input.extend(p.last_accepted.to_le_bytes());
        for v in bits(&p) {
            input.extend(v.to_le_bytes());
        }
        let mut n = Nav::gnss_minute();
        if init {
            n.initialize(&p).unwrap();
        }
        for (t, f, status) in ticks {
            input.extend(t.to_le_bytes());
            input.push(f.is_some() as u8);
            if let Some(f) = f {
                input.extend(f.tag.to_le_bytes());
                for v in f.value.iter().chain(f.covariance.iter().flatten()) {
                    input.extend(v.to_le_bytes());
                }
            }
            let before = n;
            let r = n.step(t, f.as_ref(), &mut s);
            assert_eq!(r.status, status);
            expected.push(status as u8);
            expected.extend(r.nis.unwrap_or(f64::NAN).to_le_bytes());
            let Some(e) = n.estimate() else {
                assert_eq!(status, NotInitialized);
                continue;
            };
            let old = before.estimate().unwrap();
            if e.orbit.tag == old.orbit.tag && status != NumericalError {
                assert_eq!(format!("{e:?}"), format!("{old:?}"));
            } else if e.orbit.tag != old.orbit.tag && status != Accepted {
                let mut empty = before;
                empty.step(t, None, &mut s);
                assert_eq!(bits(&e.orbit), bits(&empty.estimate().unwrap().orbit));
            }
            assert_eq!(
                e.valid,
                !matches!(status, Expired | RestartRequired | NumericalError)
            );
            expected.push(e.valid as u8);
            for v in [e.orbit.tag, e.orbit.last_accepted] {
                expected.extend(v.to_le_bytes());
            }
            for v in [e.accepted, e.rejected, e.missing] {
                expected.extend(v.to_le_bytes());
            }
            for v in bits(&e.orbit) {
                expected.extend(v.to_le_bytes());
            }
        }
        n
    };
    arc(false, prior(), vec![(0, None, NotInitialized)]);
    arc(
        true,
        prior(),
        vec![
            (0, None, Duplicate),
            (-1, None, Late),
            (2 * MINUTE, None, OffGrid),
            (MINUTE, None, Missing),
            (i64::MIN, None, InvalidInput),
        ],
    );
    for (v, status) in [(1. - 1e-6, Accepted), (1. + 1e-6, InnovationGate)] {
        let nis = 20.06_f64 * v;
        let n = arc(
            true,
            prior(),
            vec![(MINUTE, Some(inject(nis.sqrt())), status)],
        );
        assert!((n.estimate().unwrap().outcome.nis.unwrap() - nis).abs() < 1e-8);
    }
    let mut bad = good;
    bad.covariance[0][1] = 1.;
    for (f, status) in [
        (bad, NonSpdCovariance),
        (
            Fix {
                covariance: [[0.; 6]; 6],
                ..good
            },
            NonSpdCovariance,
        ),
        (Fix { tag: 0, ..good }, Late),
        (
            Fix {
                tag: MINUTE + 1,
                ..good
            },
            OffGrid,
        ),
        (
            Fix {
                tag: 0,
                value: [f64::NAN; 6],
                ..good
            },
            InvalidInput,
        ),
        (
            Fix {
                value: [f64::MAX; 6],
                ..good
            },
            InnovationGate,
        ),
    ] {
        let n = arc(true, prior(), vec![(MINUTE, Some(f), status)]);
        assert_eq!(n.estimate().unwrap().rejected, 1);
    }
    for sigma in [5., 100.] {
        let mut ticks = vec![];
        let mut coast = ready();
        for i in 1..=6 {
            let t = i * MINUTE;
            coast.step(t, None, &mut Scratch::default());
            let p = coast.estimate().unwrap().orbit;
            let mut f = Fix {
                tag: t,
                ..fix(p.state)
            };
            if i < 6 {
                f.value[0] += sigma * (p.factor[0] * p.factor[0] + f.covariance[0][0]).sqrt();
            }
            ticks.push((t, Some(f), if i == 6 { Expired } else { InnovationGate }));
        }
        ticks.extend([
            (0, None, RestartRequired),
            (7 * MINUTE, None, RestartRequired),
        ]);
        let mut n = arc(true, prior(), ticks);
        assert_eq!(n.estimate().unwrap().rejected, 6);
        n.initialize(&prior()).unwrap();
        assert_eq!(n.estimate().unwrap().rejected, 0);
        assert_eq!(
            n.step(MINUTE, Some(&good), &mut Scratch::default()).status,
            Accepted
        );
    }
    let stale = Prior {
        last_accepted: -5 * MINUTE,
        ..prior()
    };
    arc(true, stale, vec![(MINUTE, None, Expired)]);
    arc(
        true,
        Prior {
            state: [0.; 6],
            ..stale
        },
        vec![
            (MINUTE, None, NumericalError),
            (MINUTE, None, RestartRequired),
        ],
    );
    arc(
        true,
        Prior {
            last_accepted: -4 * MINUTE,
            ..prior()
        },
        vec![(MINUTE, Some(good), Accepted)],
    );
    let mut child = Command::new(env!("CARGO_BIN_EXE_orbital_estimation_navigation"))
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    child.stdin.take().unwrap().write_all(&input).unwrap();
    let out = child.wait_with_output().unwrap();
    assert!(out.status.success());
    assert_eq!(out.stdout, expected);
}

#[test]
fn invalid_restart_is_transactional() {
    let mut n = ready();
    for p in [
        Prior {
            last_accepted: 1,
            ..prior()
        },
        Prior {
            last_accepted: -1,
            ..prior()
        },
        Prior {
            last_accepted: -6 * MINUTE,
            ..prior()
        },
        Prior {
            last_accepted: i64::MIN,
            ..prior()
        },
        Prior {
            state: [f64::INFINITY; 6],
            ..prior()
        },
        Prior {
            factor: [0.; 21],
            ..prior()
        },
    ] {
        assert_eq!(n.initialize(&p), Err(InvalidInput));
        assert_eq!(bits(&n.estimate().unwrap().orbit), bits(&prior()));
    }
}

#[test]
fn overflow_outlier_allows_recovery() {
    let mut n = ready();
    let mut s = Scratch::default();
    let report = n.step(MINUTE, Some(&fix([f64::MAX; 6])), &mut s);
    assert_eq!(report.status, InnovationGate);
    assert_eq!(report.nis, Some(f64::INFINITY));
    let mut empty = n;
    empty.step(2 * MINUTE, None, &mut s);
    let good = Fix {
        tag: 2 * MINUTE,
        ..fix(empty.estimate().unwrap().orbit.state)
    };
    assert_eq!(n.step(good.tag, Some(&good), &mut s).status, Accepted);
    let e = n.estimate().unwrap();
    assert_eq!(
        (e.rejected, e.accepted, e.orbit.last_accepted),
        (1, 1, good.tag)
    );
}
