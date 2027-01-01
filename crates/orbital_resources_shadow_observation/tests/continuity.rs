mod common;
#[path = "common/model.rs"]
mod model;
use common::*;
use model::*;
use orbital_resources_shadow_observation::{continuity::*, layout::*, *};
const NOW: u64 = 100_000_000_000;
fn run(f: &[u8]) -> Decision {
    decide(&prepare(f))
}
fn image(f: &Frame) -> Slot {
    let mut s = [0; 67];
    s[..2].copy_from_slice(&[f[15], f[19]]);
    s[2..].copy_from_slice(&f[SLOT..READ_STATUS]);
    s
}
fn assemble(f: &mut Frame, s: Slot, h: u64) {
    f[15] = s[0];
    f[19] = s[1];
    f[SLOT..READ_STATUS].copy_from_slice(&s[2..]);
    put(f, HIGH_WATER, h);
}
fn start(s: Slot, h: u64) -> Continuity {
    Continuity::restart(&s, Read::Verified(s), h, 0).unwrap()
}
fn commit(p: Pending) -> Decision {
    let s = p.proposal();
    let h = p.high_water();
    p.verify(Read::Verified(s), h).unwrap().into_decision()
}
fn clean(f: &Frame) -> Decision {
    let slot = image(f);
    let mut prior = slot;
    if slot[66] == 1 {
        prior[58..66].copy_from_slice(&1u64.to_le_bytes());
        prior[66] = 0;
    }
    let h = u64::from_le_bytes(slot[58..66].try_into().unwrap());
    let mut c = Continuity::restart(&prior, Read::Verified(slot), h, 0).unwrap();
    let read = [
        Read::Verified(slot),
        Read::Absent,
        Read::Torn,
        Read::Corrupt,
    ][f[READ_STATUS] as usize];
    let high = u64::from_le_bytes(f[HIGH_WATER..HIGH_WATER + 8].try_into().unwrap());
    let d = match c.assess(f, read, high).unwrap() {
        Assessment::Complete(d) => {
            assert_ne!(d.outcome, Outcome::Execute);
            d
        }
        Assessment::Pending(p) => commit(p),
    };
    assert_eq!(c.is_closed(), d.reasons & 32 != 0);
    d
}

#[test]
fn catalogue_and_pairs() {
    for (id, f, _) in records() {
        assert_eq!(clean(f), run(f), "{id}");
    }
    widening_pairs(|i, a, b| {
        let (x, y) = (clean(&a), clean(&b));
        assert_eq!((x, y), (run(&a), run(&b)), "pair {i}");
        assert!(y.outcome as u8 <= x.outcome as u8, "pair {i}");
    });
}

#[test]
fn differential_histories() {
    use Fault::*;
    let inputs = [
        frame("nominal"),
        frame("waiting"),
        frame("new-sample"),
        frame("lapsed"),
    ];
    let faults = [
        None, Before, After, Torn, Corrupt, Rollback, LostTime, LostLease, Ambiguous,
    ];
    let mut rng = SplitMix(42);
    for _ in 0..10_000 {
        let mut oracle = Ledger::new();
        let initial = oracle.slot;
        let mut c = start(initial, 1);
        for _ in 0..12 {
            let mut f = inputs[rng.next() as usize % inputs.len()];
            let fault = faults[rng.next() as usize % faults.len()];
            let slot = oracle.slot;
            let h = oracle.high;
            let expected = oracle.attempt(f, fault);
            assemble(&mut f, slot, h);
            match fault {
                LostTime => f[HAS_CLOCK] = 0,
                LostLease => put(&mut f, HORIZON, 0),
                _ => {}
            }
            let mut crash = false;
            match c.assess(&f, Read::Verified(slot), h) {
                Err(e) => assert_eq!(expected.unwrap().reasons, e.reasons()),
                Ok(Assessment::Complete(d)) => assert_eq!(Some(d), expected),
                Ok(Assessment::Pending(p)) => {
                    if matches!(fault, Before | After) {
                        assert!(expected.is_none());
                        crash = true;
                    } else {
                        let read = match fault {
                            Torn => Read::Torn,
                            Corrupt => Read::Corrupt,
                            Ambiguous => Read::Absent,
                            _ => Read::Verified(oracle.slot),
                        };
                        match p.verify(read, oracle.high) {
                            Ok(r) => assert_eq!(Some(r.into_decision()), expected),
                            Err(e) => assert_eq!(expected.unwrap().reasons, e.reasons()),
                        }
                    }
                }
            }
            if crash {
                c = Continuity::restart(
                    &initial,
                    Read::Verified(oracle.slot),
                    oracle.high,
                    c.clock_floor(),
                )
                .unwrap();
            }
            assert_eq!(c.is_closed(), oracle.quarantined);
        }
    }
}

#[test]
fn refusal_and_overflow() {
    let mut f = frame("nominal");
    let s = image(&f);
    for r in [Read::Absent, Read::Torn, Read::Corrupt] {
        assert!(Continuity::restart(&s, r, 1, 0).is_err());
        assert!(start(s, 1).assess(&f, r, 1).is_err());
    }
    for i in 0..67 {
        let mut wrong = s;
        wrong[i] ^= 1;
        assert!(Continuity::restart(&s, Read::Verified(wrong), 1, 0).is_err());
        let mut c = start(s, 1);
        let Assessment::Pending(p) = c.assess(&f, Read::Verified(s), 1).unwrap() else {
            panic!()
        };
        let mut bad = p.proposal();
        bad[i] ^= 1;
        assert!(p.verify(Read::Verified(bad), 2).is_err());
        assert!(c.is_closed());
    }
    for i in [32, 144, SEQUENCE] {
        let mut conflict = f;
        conflict[i] ^= 1;
        assert_eq!(clean(&conflict).reasons, 16);
    }
    for i in [4, 15, 19, PROFILE, REVISION] {
        let mut bad = f;
        bad[i] = 255;
        let mut c = start(s, 1);
        let Assessment::Complete(d) = c.assess(&bad, Read::Verified(s), 1).unwrap() else {
            panic!()
        };
        assert_eq!(d, run(&bad));
        assert_eq!(d.outcome, Outcome::Inhibit);
    }
    for h in [u64::MAX - 1, u64::MAX] {
        put(&mut f, GENERATION, h);
        put(&mut f, HIGH_WATER, h);
        let initial = image(&f);
        let d = clean(&f);
        if h == u64::MAX {
            assert_eq!(d.reasons, 32);
            continue;
        }
        let next = d.proposal.unwrap();
        let mut c = Continuity::restart(&initial, Read::Verified(next), u64::MAX, 0).unwrap();
        assemble(&mut f, next, u64::MAX);
        let Assessment::Complete(d) = c.assess(&f, Read::Verified(next), u64::MAX).unwrap() else {
            panic!()
        };
        assert_eq!(d.reasons, 128);
        f[CONSUMED] = 0;
    }
}

#[test]
fn exhaustive_five_step_histories() {
    let nominal = frame("nominal");
    let expired = frame("expired-wait");
    let initial = image(&nominal);
    // Every prefix is checked. Operations 0..=4 attempt the nominal delivery
    // with different commit cuts. The other three expire, restart or roll back.
    for mut script in 0..8usize.pow(5) {
        let mut c = Some(start(initial, 1));
        let mut slot = initial;
        let mut high = 1;
        let mut floor = 0;
        let mut released = false;
        let mut elapsed = false;
        for _ in 0..5 {
            let op = script % 8;
            script /= 8;
            if op == 7 {
                slot = initial;
            }
            if op >= 6 {
                c = Continuity::restart(&initial, Read::Verified(slot), high, floor).ok();
                assert_eq!(c.is_some(), slot[58] as u64 == high);
                continue;
            }
            let Some(session) = c.as_mut() else { continue };
            let mut f = if op == 5 { expired } else { nominal };
            assemble(&mut f, slot, high);
            let closed = session.is_closed();
            match session.assess(&f, Read::Verified(slot), high) {
                Ok(Assessment::Pending(p)) => {
                    assert!(!closed && !elapsed && !released && op != 5);
                    assert_eq!(p.proposal(), run(&f).proposal.unwrap());
                    floor = p.clock_floor();
                    match op {
                        0 => {
                            slot = p.proposal();
                            high += 1;
                            assert_eq!(
                                p.verify(Read::Verified(slot), high)
                                    .unwrap()
                                    .into_decision(),
                                run(&f)
                            );
                            released = true;
                        }
                        1 => {} // abandon before writing
                        2 => slot = p.proposal(),
                        3 => {
                            slot = p.proposal();
                            high += 1;
                        }
                        4 => assert!(p.verify(Read::Verified(slot), high).is_err()),
                        _ => unreachable!(),
                    }
                }
                Ok(Assessment::Complete(d)) => {
                    assert!(!closed);
                    assert_eq!(d, run(&f));
                    assert_ne!(d.outcome, Outcome::Execute);
                    elapsed |= op == 5;
                }
                Err(Withheld::ClockRegression) => assert!(elapsed && op != 5),
                Err(Withheld::LedgerUnknown) => assert!(closed),
            }
            assert!(session.clock_floor() >= floor);
            floor = session.clock_floor();
        }
    }
}

#[test]
fn failed_commit_and_half_writes() {
    let f = frame("nominal");
    let s = image(&f);
    for h in [0, 1, 3, u64::MAX] {
        let mut c = start(s, 1);
        let Assessment::Pending(p) = c.assess(&f, Read::Verified(s), 1).unwrap() else {
            panic!()
        };
        let next = p.proposal();
        assert!(p.verify(Read::Verified(next), h).is_err());
        assert!(c.is_closed());
        assert!(Continuity::restart(&s, Read::Verified(next), h, NOW).is_err());
    }
    assert!(Continuity::restart(&s, Read::Verified(s), 2, NOW).is_err());
    let mut c = start(s, 1);
    assert!(c.assess(&f, Read::Verified(s), 2).is_err());
    assert!(c.is_closed());
}
