mod support;
use orbital_estimation_navigation::{gravity::*, *};
use support::*;

const ID: [[f64; 3]; 3] = [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]];
// Analytic test field, with cosine and sine sectorals at degree two.
const PAIRS: [[f64; 2]; 6] = [
    [1., 0.],
    [0., 0.],
    [0., 0.],
    [-0.0005, 0.],
    [0., 0.],
    [1e-6, -2e-6],
];

#[test]
fn normalized_cartesian_gradient_and_rotation() {
    let mut table = [Term::default(); 6];
    let field = Field::prepare::<Host>(2, 2, 1., 1., 0, ID, &PAIRS, &mut table).unwrap();
    let p = 5_f64.sqrt() * PAIRS[3][0];
    let q = 15_f64.sqrt() / 2.;
    for (r, expected) in [
        (
            [1., 0., 0.],
            [
                -1. + 1.5 * p - 3. * q * PAIRS[5][0],
                2. * q * PAIRS[5][1],
                0.,
            ],
        ),
        ([0., 0., 1.], [0., 0., -1. - 3. * p]),
    ] {
        let a = field.acceleration::<Host>(r, ID);
        for i in 0..3 {
            assert!((a[i] - expected[i]).abs() < 1e-15);
        }
    }
    let (s, c) = (1860_f64 * 7.29211514670698e-5).sin_cos();
    let m = field.rotation(1860.);
    assert!((m[0][1] - s).abs() < 1e-15 && (m[1][1] - c).abs() < 1e-15);
    assert!(Field::prepare::<Host>(2, 2, 1., 1., 0, ID, &PAIRS, &mut table[..5]).is_none());
    assert!(Field::prepare::<Host>(2, 2, 1., 1., 0, ID, &PAIRS[..5], &mut table).is_none());
    assert!(Field::prepare::<Host>(2, 2, 1., 1., 0, [ID[0]; 3], &PAIRS, &mut table).is_none());
}

#[test]
fn causal_cache_refresh_replay_and_expiry() {
    let mut table = [Term::default(); 6];
    let origin = -MINUTE;
    let field =
        Field::prepare::<Host>(2, 2, 398600.4418, 6378.1363, origin, ID, &PAIRS, &mut table)
            .unwrap();
    let new = || Nav::candidate(Cache::new(&field), true);
    let mut n = new();
    let mut s = Scratch::default();
    n.initialize(&prior()).unwrap();
    let first = n.kinematics(0).unwrap();
    assert_ne!(first.a, ready().kinematics(0).unwrap().a);
    let mut z = fix(coast().state);
    z.value[0] += 10.;
    for i in 1..=5 {
        let t = i * MINUTE;
        let left = n.kinematics(t).unwrap();
        let report = n.step(t, (i == 1).then_some(&z), &mut s);
        assert_eq!(
            report.status,
            if i == 1 {
                Status::InnovationGate
            } else {
                Status::Missing
            }
        );
        let right = n.kinematics(t).unwrap();
        assert_eq!(left.r.map(f64::to_bits), right.r.map(f64::to_bits));
        assert_eq!(left.v.map(f64::to_bits), right.v.map(f64::to_bits));
        let mut replay = new();
        replay.initialize(&n.estimate().unwrap().orbit).unwrap();
        for dt in [MINUTE / 2, 0, 1, MINUTE] {
            let bits = |k: Kinematics| [k.r, k.v, k.a, k.j].map(|v| v.map(f64::to_bits));
            assert_eq!(
                n.kinematics(t + dt).map(bits),
                replay.kinematics(t + dt).map(bits)
            );
        }
    }
    assert_eq!(n.kinematics(5 * MINUTE + 1).unwrap_err(), Unusable::Expired);
    assert_eq!(n.step(6 * MINUTE, None, &mut s).status, Status::Expired);
    assert_eq!(n.kinematics(6 * MINUTE).unwrap_err(), Unusable::Invalid);
    n.initialize(&prior()).unwrap();
    let mut invalid = prior();
    invalid.state = [0.; 6];
    assert_eq!(n.initialize(&invalid), Err(Status::NumericalError));
    assert_eq!(n.kinematics(0).unwrap().j, first.j);
}

#[test]
fn field_horizon_refuses_before_commit() {
    use correlated::{Augmented, Receiver, Workspace};
    let mut table = [Term::default(); 6];
    let origin = -MINUTE;
    let field =
        Field::prepare::<Host>(2, 2, 398600.4418, 6378.1363, origin, ID, &PAIRS, &mut table)
            .unwrap();
    let cache = Cache::new(&field);
    let end = origin + 30 * MINUTE;
    let start = end - MINUTE;
    let p = Prior {
        tag: start,
        last_accepted: start,
        ..prior()
    };
    let mut white = Nav::candidate(cache, true);
    white.initialize(&p).unwrap();
    let mut bias = Augmented::<Host, _>::configured(
        start,
        p.state,
        Receiver {
            white: [0.005, 0.00005],
            stationary: [0.00915, 0.0000915],
            rho: 0.77922,
        },
        true,
        cache,
    )
    .unwrap();
    let (mut w, mut g) = (Scratch::default(), Workspace::default());
    assert_eq!(white.step(end, None, &mut w).status, Status::Missing);
    assert_eq!(bias.step(end, None, &mut g).status, Status::Missing);
    let snapshot = |n: &Navigator<Host, Cache<'_>>| {
        assert_eq!(n.kinematics(end + 1).unwrap_err(), Unusable::Horizon);
        let k = n.kinematics(end).unwrap();
        (
            format!("{:?}", n.estimate()),
            [k.r, k.v, k.a, k.j].map(|v| v.map(f64::to_bits)),
        )
    };
    let before = [snapshot(&white), snapshot(bias.navigator())];
    let late = Fix {
        tag: end + MINUTE,
        ..fix(p.state)
    };
    assert_eq!(
        white.step(late.tag, Some(&late), &mut w).status,
        Status::FieldHorizon
    );
    assert_eq!(
        bias.step(late.tag, Some(&late.value), &mut g).status,
        Status::FieldHorizon
    );
    assert_eq!(
        white.initialize(&Prior {
            tag: late.tag,
            last_accepted: late.tag,
            ..p
        }),
        Err(Status::FieldHorizon)
    );
    assert_eq!(before, [snapshot(&white), snapshot(bias.navigator())]);
}
