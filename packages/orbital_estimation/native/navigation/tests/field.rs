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
    let t = origin + 30 * MINUTE;
    n.initialize(&Prior {
        tag: t,
        last_accepted: t,
        ..prior()
    })
    .unwrap();
    assert!(n.kinematics(t).is_ok());
    assert_eq!(n.kinematics(t + 1).unwrap_err(), Unusable::Horizon);
}
