mod support;
use orbital_estimation_navigation::*;
use orbital_foundation_estimate_tag::{Gps, Quality, Source};
use support::*;

fn bits(k: Kinematics) -> [[u64; 3]; 4] {
    [k.r, k.v, k.a, k.j].map(|x| x.map(f64::to_bits))
}

fn same(a: &Nav, b: &Nav) {
    let [a, b] = [a, b].map(|n| n.estimate().unwrap());
    assert_eq!(
        a.orbit.state.map(f64::to_bits),
        b.orbit.state.map(f64::to_bits)
    );
    assert_eq!(
        a.orbit.factor.map(f64::to_bits),
        b.orbit.factor.map(f64::to_bits)
    );
    assert_eq!(
        a.outcome.nis.map(f64::to_bits),
        b.outcome.nis.map(f64::to_bits)
    );
    assert_eq!(format!("{a:?}"), format!("{b:?}"));
}

#[test]
fn joins_and_shuffled_replay() {
    let mut good = fix(coast().state);
    good.value[0] += 0.003;
    let mut gated = good;
    gated.value[1] += 10.;
    let mut bad = good;
    bad.covariance[2][2] = 0.;
    for (f, status) in [
        (None, Status::Missing),
        (Some(gated), Status::InnovationGate),
        (Some(bad), Status::NonSpdCovariance),
        (Some(Fix { tag: 0, ..good }), Status::Late),
        (
            Some(Fix {
                tag: MINUTE + 1,
                ..good
            }),
            Status::OffGrid,
        ),
        (Some(fix([f64::NAN; 6])), Status::InvalidInput),
        (Some(fix([f64::INFINITY; 6])), Status::InvalidInput),
        (Some(good), Status::Accepted),
    ] {
        let mut n = ready();
        let mut control = n;
        let times = [0, 1, 17_010_000_000, MINUTE - 1, MINUTE];
        let walk = times.map(|t| bits(n.kinematics(t).unwrap()));
        for i in [4, 2, 3, 0, 1, 2] {
            assert_eq!(bits(n.kinematics(times[i]).unwrap()), walk[i]);
        }
        same(&n, &control);
        for nav in [&mut n, &mut control] {
            assert_eq!(
                nav.step(MINUTE, f.as_ref(), &mut Scratch::default()).status,
                status
            );
        }
        same(&n, &control);
        let after = n.kinematics(MINUTE).unwrap();
        let state = n.estimate().unwrap().orbit.state.map(f64::to_bits);
        assert_eq!(bits(after)[0], state[..3]);
        assert_eq!(bits(after)[1], state[3..]);
        assert_eq!(walk[4] != bits(after), status == Status::Accepted);
        assert_eq!(after.tag, n.tag());
    }
}

#[test]
fn validity_and_time_extremes() {
    use Unusable::*;
    let mut n = Nav::gnss_minute();
    assert_eq!(n.kinematics(0).unwrap_err(), NotInitialized);
    for t in [i64::MIN, 0, i64::MAX - 1] {
        n.initialize(&Prior {
            tag: t,
            last_accepted: t,
            ..prior()
        })
        .unwrap();
        let tag = n.kinematics(t + 1).unwrap().tag;
        assert_eq!(tag.sample, Gps(t + 1));
        assert_eq!(tag.valid_through, Gps(t.saturating_add(5 * MINUTE)));
        assert_eq!(tag.source, Source::RecordedEstimate);
        assert_eq!(tag.quality, Quality::Valid);
        if t == i64::MIN {
            assert_eq!(n.kinematics(i64::MAX).unwrap_err(), Expired);
        } else {
            assert_eq!(n.kinematics(i64::MIN).unwrap_err(), Early);
        }
    }
    let mut n = ready();
    assert_eq!(n.kinematics(-1).unwrap_err(), Early);
    assert_eq!(n.kinematics(MINUTE + 1).unwrap_err(), Horizon);
    for i in 1..=6 {
        n.step(i * MINUTE, None, &mut Scratch::default());
        let end = 5 * MINUTE;
        if i == 4 || i == 5 {
            assert_eq!(n.kinematics(end).unwrap().tag.valid_through, Gps(end));
            assert_eq!(n.kinematics(end + 1).unwrap_err(), Expired);
        }
        if i == 4 {
            n.kinematics(end - 1).unwrap();
        }
    }
    assert_eq!(n.kinematics(0).unwrap_err(), Invalid);
}

#[test]
fn numerical_failure_does_not_poison_the_commit() {
    let mut n = ready();
    n.initialize(&Prior {
        state: [1e-200; 6],
        ..prior()
    })
    .unwrap();
    let control = n;
    for t in [0, 1, MINUTE] {
        assert_eq!(n.kinematics(t).unwrap_err(), Unusable::NumericalError);
    }
    same(&n, &control);
    assert_eq!(
        n.step(MINUTE, None, &mut Scratch::default()).status,
        Status::NumericalError
    );
    assert_eq!(n.kinematics(0).unwrap_err(), Unusable::Invalid);
}
