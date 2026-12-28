#[allow(dead_code)]
mod support;
use orbital_estimation_navigation::{correlated::*, *};
use support::*;

const MODEL: Receiver = Receiver {
    white: [0.005, 0.00005],
    stationary: [0.00915, 0.0000915],
    rho: 0.77922,
};

fn record(n: &Augmented<Host>, r: Report, out: &mut Vec<u8>) {
    let e = n.navigator().estimate().unwrap();
    out.extend([r.status as u8, e.valid as u8]);
    out.extend(r.nis.unwrap_or(-1.).to_le_bytes());
    out.extend(e.orbit.tag.to_le_bytes());
    out.extend(e.orbit.last_accepted.to_le_bytes());
    for count in [e.accepted, e.rejected, e.missing] {
        out.extend(count.to_le_bytes());
    }
    for x in e.orbit.state.iter().chain(&e.orbit.factor) {
        out.extend(x.to_le_bytes());
    }
}

#[test]
fn replay() {
    let mut tape = Vec::new();
    let mut direct = Vec::new();
    let start = || Augmented::<Host>::new(0, prior().state, MODEL, true).unwrap();
    let mut n = start();
    let mut work = Workspace::default();
    for (i, status) in [
        Status::Accepted,
        Status::InnovationGate,
        Status::Missing,
        Status::Accepted,
        Status::Missing,
        Status::Missing,
        Status::Missing,
        Status::Missing,
        Status::Missing,
        Status::Expired,
        Status::RestartRequired,
    ]
    .into_iter()
    .enumerate()
    {
        let tag = (i as i64 + 1) * MINUTE;
        let mut z = n.navigator().estimate().unwrap().orbit.state;
        if let Ok(q) = n.navigator().kinematics(tag) {
            z = [
                q.r[0] + 0.002,
                q.r[1],
                q.r[2],
                q.v[0],
                q.v[1] - 0.00001,
                q.v[2],
            ];
        }
        if i == 1 {
            z[2] += 1.;
        }
        let fix = (status != Status::Missing).then_some(&z);
        tape.push(u8::from(fix.is_some()));
        for x in z {
            tape.extend(x.to_le_bytes());
        }
        let r = n.step(tag, fix, &mut work);
        assert_eq!(r.status, status);
        record(&n, r, &mut direct);
    }
    let mut playback = start();
    let mut actual = Vec::new();
    for (i, row) in tape.as_chunks::<49>().0.iter().enumerate() {
        let z = row[1..]
            .as_chunks::<8>()
            .0
            .first_chunk::<6>()
            .unwrap()
            .map(f64::from_le_bytes);
        let r = playback.step(
            (i as i64 + 1) * MINUTE,
            (row[0] == 1).then_some(&z),
            &mut work,
        );
        record(&playback, r, &mut actual);
    }
    assert_eq!(direct, actual);
    tape.extend(actual);
    if let Some(path) = std::env::var_os("NAV_ANCHOR") {
        std::fs::write(path, &tape).unwrap();
    }
    assert_eq!(tape.as_slice(), include_bytes!("correlated.bin"));
}

#[test]
fn validation_and_transactional_refusal() {
    for rho in [-0.1, 1., f64::NAN] {
        assert!(matches!(
            Augmented::<Host>::new(0, prior().state, Receiver { rho, ..MODEL }, true),
            Err(Status::InvalidInput)
        ));
    }
    let mut n = Augmented::<Host>::new(0, prior().state, MODEL, true).unwrap();
    let mut work = Workspace::default();
    for (tag, status) in [
        (-1, Status::Late),
        (0, Status::Duplicate),
        (1, Status::OffGrid),
    ] {
        assert_eq!(n.step(tag, None, &mut work).status, status);
        assert_eq!(n.navigator().estimate().unwrap().orbit.tag, 0);
    }
    let mut empty = n;
    empty.step(MINUTE, None, &mut work);
    assert_eq!(
        n.step(MINUTE, Some(&[f64::NAN; 6]), &mut work).status,
        Status::InvalidInput
    );
    assert_eq!(
        n.navigator().estimate().unwrap().orbit.factor,
        empty.navigator().estimate().unwrap().orbit.factor
    );
    assert_eq!(n.navigator().estimate().unwrap().orbit.last_accepted, 0);
}
