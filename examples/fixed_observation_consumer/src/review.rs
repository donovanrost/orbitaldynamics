//! Post-run checks only. No retained state enters the observer or plant.
use super::{Case, T, Trace, recording::word, shadow};
use shadow::{
    Decision, Frame,
    Outcome::*,
    Slot,
    continuity::{Assessment::*, Continuity, Pending as Proposal, Read::*, Withheld::*},
    layout::*,
};

const NOW: u64 = 360 * T;

// Provision independently of the submitted bytes, including on restart.
fn image(generation: u64, consumed: bool) -> Slot {
    let mut s = [0; 67];
    s[..7].copy_from_slice(b"\x05\x01grant");
    s[18] = b'A';
    s[50] = 8;
    s[58..66].copy_from_slice(&generation.to_le_bytes());
    s[66] = consumed.into();
    s
}

fn put(f: &mut Frame, at: usize, value: u64) {
    f[at..at + 8].copy_from_slice(&value.to_le_bytes())
}

fn local(mut f: Frame, generation: u64, consumed: bool) -> Frame {
    f[SLOT..READ_STATUS].copy_from_slice(&image(generation, consumed)[2..]);
    put(&mut f, HIGH_WATER, generation);
    f
}

fn restart(floor: u64) -> Continuity {
    let prior = image(1, false);
    Continuity::restart(&prior, Verified(prior), 1, floor).unwrap()
}

fn pending<'a>(session: &'a mut Continuity, f: &Frame) -> Proposal<'a> {
    let Pending(p) = session.assess(f, Verified(image(1, false)), 1).unwrap() else {
        panic!("expected pending at 360 s")
    };
    assert_eq!(p.clock_floor(), NOW);
    assert_eq!(p.proposal(), image(2, true));
    assert_eq!(p.high_water(), 2);
    p
}

fn compare(trace: &Trace, k: usize, decision: Decision) {
    let row = trace.row(k);
    let expected = &row[137 + 284 + 1..];
    let mut bytes = Vec::new();
    shadow::encode(&decision, |part| bytes.extend_from_slice(part));
    assert_eq!(expected.len(), 418);
    assert_eq!(bytes.len(), 418);
    for (i, (a, b)) in bytes.iter().zip(expected).enumerate() {
        assert_eq!(a, b, "continuity at {k} s, reply byte {i}");
    }
}

pub fn check(trace: &Trace, case: Case) {
    let [early, late] = trace.assessments.as_slice() else {
        panic!("assessment count")
    };
    let prior = image(1, false);
    let next = image(2, true);
    for a in [early, late] {
        let f = &a.frame;
        assert_eq!([f[15], f[19]], prior[..2]);
        assert_eq!(f[SLOT..READ_STATUS], prior[2..]);
        assert_eq!(word(f, HIGH_WATER), 1);
    }
    let mut session = restart(0);
    let Complete(d) = session.assess(&early.frame, Verified(prior), 1).unwrap() else {
        panic!("early proposal")
    };
    assert_eq!(
        (d.outcome, d.reasons, session.clock_floor()),
        (Defer, 1 << 20, 300 * T)
    );
    compare(trace, 300, d);
    let f = &late.frame;
    let floor = NOW + u64::from(case == Case::Lapse);
    let decision = match case {
        Case::Expired | Case::Lapse | Case::Stale => {
            let Complete(d) = session.assess(f, Verified(prior), 1).unwrap() else {
                panic!("unexpected proposal for {case:?}")
            };
            let expected = if case == Case::Stale {
                (Defer, 1 << 23)
            } else {
                (Inhibit, 1 << 13)
            };
            assert_eq!((d.outcome, d.reasons), expected);
            d
        }
        _ => {
            let p = pending(&mut session, f);
            // Synchronous simulated slot write, high-water advance and readback.
            let saved = p.proposal();
            let high = p.high_water();
            let d = p.verify(Verified(saved), high).unwrap().into_decision();
            assert_eq!((d.outcome, d.reasons), (Execute, 1 << 28));
            let duplicate = local(*f, 2, true);
            // Reconnect preserves the session. A fresh restart must agree.
            let mut resumed = Continuity::restart(&prior, Verified(next), 2, floor).unwrap();
            for live in [&mut session, &mut resumed] {
                let Complete(again) = live.assess(&duplicate, Verified(next), 2).unwrap() else {
                    panic!("duplicate release")
                };
                assert_eq!((again.outcome, again.reasons), (Inhibit, 128));
                assert!(matches!(
                    live.assess(&local(early.frame, 2, true), Verified(next), 2),
                    Err(ClockRegression)
                ));
                assert_eq!(live.clock_floor(), floor);
                assert!(matches!(
                    live.assess(f, Verified(next), 2),
                    Err(LedgerUnknown)
                ));
                assert!(live.is_closed());
            }
            d
        }
    };
    assert_eq!(session.clock_floor(), floor);
    compare(trace, 360, decision);
    if case == Case::Sim {
        interruptions(f);
        resources(f);
    }
}

pub fn regression(lapse: &Frame, exact: &Frame) {
    let mut s = restart(300 * T);
    let prior = Verified(image(1, false));
    assert!(matches!(s.assess(lapse, prior, 1), Ok(Complete(_))));
    assert_eq!(s.clock_floor(), NOW + 1);
    let mut retained = restart(s.clock_floor());
    assert!(matches!(
        retained.assess(exact, prior, 1),
        Err(ClockRegression)
    ));
    assert_eq!(retained.clock_floor(), NOW + 1);
    // Outside the model: losing the floor admits the earlier instant again.
    let mut lost = restart(0);
    assert!(
        pending(&mut lost, exact)
            .verify(Verified(image(2, true)), 2)
            .is_ok()
    );
}

fn interruptions(f: &Frame) {
    let prior = image(1, false);
    let next = image(2, true);
    let mut interrupted = restart(300 * T);
    let floor = pending(&mut interrupted, f).clock_floor();
    assert!(interrupted.is_closed());
    // Cut before either write, between writes in either order, or after both.
    let mut before = restart(floor);
    assert!(pending(&mut before, f).verify(Verified(next), 2).is_ok());
    let mut foreign = prior;
    foreign[18] = b'B';
    for (slot, high) in [
        (next, 1),
        (prior, 2),
        (foreign, 1),
        (image(1, true), 1),
        (image(2, false), 2),
    ] {
        assert!(matches!(
            Continuity::restart(&prior, Verified(slot), high, floor),
            Err(LedgerUnknown)
        ));
    }
    let mut after = Continuity::restart(&prior, Verified(next), 2, floor).unwrap();
    let Ok(Complete(d)) = after.assess(&local(*f, 2, true), Verified(next), 2) else {
        panic!("lost release reissued")
    };
    assert_eq!((d.outcome, d.reasons), (Inhibit, 128));
    for (read, high) in [
        (Absent, 2),
        (Verified(prior), 1),
        (Verified(next), 1),
        (Verified(foreign), 2),
    ] {
        let mut s = restart(300 * T);
        assert!(matches!(
            pending(&mut s, f).verify(read, high),
            Err(LedgerUnknown)
        ));
        assert!(s.is_closed());
        assert!(matches!(
            s.assess(f, Verified(prior), 1),
            Err(LedgerUnknown)
        ));
    }
    for n in [u64::MAX - 1, u64::MAX] {
        let slot = image(n, false);
        let mut s = Continuity::restart(&slot, Verified(slot), n, 0).unwrap();
        match s.assess(&local(*f, n, false), Verified(slot), n).unwrap() {
            Pending(p) => {
                assert_eq!(n, u64::MAX - 1);
                let last = image(u64::MAX, true);
                assert_eq!(p.proposal(), last);
                assert!(p.verify(Verified(last), u64::MAX).is_ok());
            }
            Complete(d) => assert_eq!((n, d.outcome, d.reasons), (u64::MAX, Inhibit, 32)),
        }
    }
    // Outside the model: roll both stores and the clock back after a
    // successful release. The original evidence can release again.
    let mut rolled_back = restart(0);
    let replay = pending(&mut rolled_back, f);
    assert!(replay.verify(Verified(next), 2).is_ok());

    // A fabricated attestation cannot be distinguished from a real write.
    // Leave the simulated storage unchanged and claim the successor was read.
    let storage = (prior, 1);
    let mut forged = Continuity::restart(&prior, Verified(storage.0), storage.1, NOW).unwrap();
    let p = pending(&mut forged, f);
    assert_ne!((p.proposal(), p.high_water()), storage);
    assert!(p.verify(Verified(next), 2).is_ok());
}

fn resources(original: &Frame) {
    let check = |f: &Frame, outcome, mask| {
        let d = shadow::decide(&shadow::prepare(f));
        assert_eq!((d.outcome, d.reasons), (outcome, mask));
        assert_eq!(
            d.proposal,
            Some(if outcome == Execute {
                image(2, true)
            } else {
                image(1, false)
            })
        );
    };
    let sample = |f: &mut Frame, i: usize, lo, hi| {
        put(f, SAMPLES + 32 * i + 24, lo);
        put(f, UPPER + 8 * i, hi);
    };
    for (i, cap, short) in [(0, 100_000, 29_999), (1, 100_000_000, 95_000_000)] {
        let mut f = *original;
        f[QUALITY + i] = 0;
        check(&f, Defer, 1 << (21 + i));
        f[QUALITY + i] = 2;
        put(&mut f, SAMPLES + 32 * i, NOW - 2 * T);
        check(&f, Execute, 1 << 28);
        put(&mut f, SAMPLES + 32 * i, NOW - 2 * T - 1);
        check(&f, Defer, 1 << (21 + i));
        f = *original;
        sample(&mut f, i, short, short);
        check(&f, Defer, 1 << (24 + i));
        sample(&mut f, i, cap, cap);
        if i == 0 {
            check(&f, Execute, 1 << 28)
        } else {
            check(&f, Defer, 1 << 25)
        }
        sample(&mut f, i, cap, cap + 1);
        check(&f, Inhibit, 2);
        sample(&mut f, i, cap, cap - 1);
        check(&f, Inhibit, 2);
    }
    let mut f = *original;
    sample(&mut f, 0, 0, 0);
    sample(&mut f, 1, 95_000_000, 95_000_000);
    check(&f, Defer, (1 << 24) | (1 << 25));
    sample(&mut f, 0, 30_000, 30_000);
    check(&f, Defer, 1 << 25);
    // A false assertion of realized service looks just like a fresh sample.
    sample(&mut f, 1, 65_000_000, 65_000_000);
    check(&f, Execute, 1 << 28);
}
