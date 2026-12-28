mod common;
use common::*;
use orbital_resources_shadow_observation::*;

fn run(f: &[u8]) -> Decision {
    decide(&prepare(f))
}
const NOW: u64 = 100_000_000_000;

#[test]
fn catalogue() {
    assert_eq!(GOLDEN.len(), 100 * (32 + SIZE + 82));
    for (id, f, expected) in records() {
        let d = run(f);
        assert_eq!(d.outcome as u8, expected[0], "{id}");
        assert_eq!(d.reasons.to_le_bytes(), expected[1..5], "{id}");
        assert_eq!(
            d.deadline,
            (expected[5] != 0).then(|| u64::from_le_bytes(expected[6..14].try_into().unwrap())),
            "{id}"
        );
        assert_eq!(
            d.proposal,
            (expected[14] != 0).then(|| expected[15..].try_into().unwrap()),
            "{id}"
        );
        assert_eq!(d, run(f), "{id}");
    }
}

#[test]
fn framing_and_independent_admission() {
    let base = frame("nominal");
    for n in 0..SIZE {
        assert_eq!(run(&base[..n]).reasons, 2);
    }
    assert_eq!(run(&[base.as_slice(), &[0]].concat()).reasons, 1);
    for (i, x, mask) in [
        (0, 0, 2),
        (4, 1, 2),
        (6, 0, 2),
        (7, 5, 1),
        (8, 17, 1),
        (19, 33, 1),
        (8, 0, 2),
        (47, 1, 2),
        (305, 4, 34),
        (304, 2, 34),
        (307, 2, 2),
        (308, 0, 2),
        (309, 0, 2),
        (310, 0, 4),
        (311, 0, 2),
        (984, 3, 2),
        (993, 0, 2),
        (1002, 2, 4),
        (1003, 0, 4),
        (1004, 0, 4),
        (176, 81, 4),
        (240, 65, 16),
        (256, 66, 16),
        (112, 65, 16),
        (128, 65, 16),
    ] {
        let mut f = base;
        f[i] = x;
        assert_eq!(run(&f).reasons, mask, "{i}");
    }
    // Cross every local, framing and delivery failure with every other one.
    let causes = [
        (8, 17, 1),
        (5, 2, 17),
        (306, 0, 2),
        (5, 0, 8),
        (1005, 2, 4),
        (305, 1, 32),
        (984, 3, 2),
        (112, 65, 16),
        (1002, 2, 4),
        (368, 1, 64),
    ];
    for &(i, x, a) in &causes {
        for &(j, y, b) in &causes {
            if i == j && x != y {
                continue;
            }
            let mut f = base;
            f[i] = x;
            f[j] = y;
            // Make the duration exceed the window.
            if i == 368 || j == 368 {
                put(&mut f, 368, u64::MAX);
            }
            let pair = [i, j];
            let expected = if (a | b) & 1 != 0 {
                if a == 17 || b == 17 { 17 } else { 1 }
            } else if pair.contains(&306) {
                2 | if pair.contains(&305) {
                    32
                } else if pair.contains(&1005) {
                    4
                } else {
                    0
                }
            } else if pair.contains(&5) && pair.iter().any(|k| matches!(k, 112 | 1002 | 368)) {
                8
            } else {
                a | b
            };
            assert_eq!(run(&f).reasons, expected, "{i} {j}");
        }
    }
    for id in ["bad", "deleted"] {
        assert_eq!(run(&frame(id)).reasons, 2);
    }
}

#[test]
fn validity_and_arithmetic() {
    let base = frame("nominal");
    for (offset, val, reason) in [
        (368, 0, 2),
        (440, 0, 2),
        (448, 0, 2),
        (328, NOW, 2),
        (336, NOW, 2),
        (504, NOW + 1, 2),
        (672, NOW, 2),
        (680, NOW + 1, 2),
        (960, 49_999, 2),
        (968, 100_000_001, 2),
        (792, 2, 2),
        (856, 4, 2),
        (952, 3, 2),
        (376, u64::MAX, 64),
        (384, u64::MAX, 64),
        (520, 0, 1 << 11),
        (520, NOW, 1 << 11),
        (520, NOW + 1, 1 << 28),
    ] {
        let mut f = base;
        put(&mut f, offset, val);
        assert_eq!(run(&f).reasons, reason, "{offset}");
    }
    for i in 0..9 {
        let mut f = base;
        f[993 + i] = 1;
        put(&mut f, 688 + 32 * i, NOW);
        assert_eq!(run(&f).outcome, Outcome::Execute);
        assert_eq!(run(&f).labels[i], 1);
        put(&mut f, 688 + 32 * i, NOW - 1);
        assert_eq!(run(&f).unknown, if i < 3 { 0 } else { 1 << i });
        f[984 + i] = 1;
        assert_eq!(run(&f).unknown, 1 << i);
        assert_eq!(run(&f).age_mask, 511);
        f[984 + i] = 0;
        assert_eq!(run(&f).age_mask, 511 ^ (1 << i));
    }
    let mut f = base;
    for i in [296, 312] {
        put(&mut f, i, u64::MAX);
    }
    assert_eq!(run(&f).reasons, 32);
    f[304] = 1;
    f[307] = 0;
    assert_eq!(run(&f).reasons, 384);
    let mut f = base;
    for i in [424, 432, 528, 536, 600, 608, 512] {
        put(&mut f, i, u64::MAX);
    }
    for i in [672, 704] {
        put(&mut f, i, 0);
    }
    let d = run(&f);
    assert_eq!(
        d.drift,
        [(u128::from(u64::MAX) * u128::from(u64::MAX)).div_ceil(1_000_000_000); 2]
    );
    assert_eq!(d.margins, [-30_000, -30_000_000, 0, 0]);
    assert_eq!(run(&frame("drain")).drift, [1, 0]);
}

#[test]
fn widening() {
    const SEED: u64 = 0x8ff6_0923_404a_a831;
    let mut rng = SplitMix(SEED);
    let nominal = frame("nominal");
    let mut counts = [0; 3];
    let mut operators = [0; 9];
    for index in 0..1_000_000 {
        let mut a = nominal;
        let battery = 25_000 + rng.next() % 40_000;
        let used = 40_000_000 + rng.next() % 40_000_000;
        let angle = rng.next() % 130;
        let hi = NOW + 1 + rng.next() % 1000;
        let horizon = hi + 3 - rng.next() % 5;
        put(&mut a, 512, hi);
        put(&mut a, 520, horizon);
        for (i, (lo, high)) in [
            (battery, battery + 1 + rng.next() % 5000),
            (used - 1 - rng.next() % 100_000, used),
            (angle / 2, angle),
        ]
        .into_iter()
        .enumerate()
        {
            put(&mut a, 696 + 32 * i, lo);
            put(&mut a, 960 + 8 * i, high);
        }
        put(&mut a, 424, rng.next() % 1000);
        put(&mut a, 496, rng.next() % 100_000);
        // Sample both sides of freshness while retaining many fully fresh bases.
        for i in 0..9 {
            let age = match rng.next() % 12 {
                0 => 2_000_000_001,
                1 => 2_000_000_000,
                _ => 1_000_000_000 + rng.next() % 1_000_000_000,
            };
            put(&mut a, 672 + 32 * i, hi - age);
            put(&mut a, 680 + 32 * i, hi - age);
        }
        for (i, alternatives) in [2, 2, 4, 10, 2, 3].into_iter().enumerate() {
            if rng.next().is_multiple_of(6) {
                put(&mut a, 792 + 32 * i, rng.next() % alternatives);
            }
        }
        let evidence = [
            (760, rng.next() % 25000),
            (layout::SPEED, rng.next() % 1500),
            (layout::GROWTH, rng.next() % 400),
        ];
        for (offset, value) in evidence {
            put(&mut a, offset, value);
        }
        let mut b = a;
        for (offset, value) in evidence {
            if rng.next().is_multiple_of(2) {
                put(&mut b, offset, value + 1 + rng.next() % 5000);
            }
        }
        let mask = if index % 10 == 9 {
            1 + rng.next() % 511
        } else {
            operators[index % 10] += 1;
            1 << (index % 10)
        };
        if mask & 1 != 0 {
            put(&mut b, 696, rng.next() % battery);
            put(&mut b, 968, used + 1 + rng.next() % (100_000_000 - used));
        }
        if mask & 2 != 0 {
            put(&mut b, 976, angle + 1 + rng.next() % 100);
        }
        if mask & 4 != 0 {
            let offset = 672 + 32 * (rng.next() % 9) as usize;
            put(
                &mut b,
                offset,
                hi - 2_000_000_002 - rng.next() % 1_000_000_000,
            );
        }
        if mask & 8 != 0 {
            put(&mut b, 504, NOW - 1 - rng.next() % 600);
            put(&mut b, 512, hi + 1 + rng.next() % 600);
        }
        if mask & 16 != 0 {
            put(&mut b, 520, horizon - 1 - rng.next() % 5);
        }
        if mask & 32 != 0 {
            b[984 + (rng.next() % 9) as usize] = 0;
        }
        if mask & 64 != 0 {
            b[307] = 0;
        }
        if mask & 128 != 0 {
            let discrete = 3 + (rng.next() % 6) as usize;
            put(&mut b, 688 + 32 * discrete, hi - 1);
        }
        if mask & 256 != 0 {
            let quality = &mut b[984 + (rng.next() % 9) as usize];
            *quality = (*quality).min(1);
        }
        let (x, y) = (run(&a), run(&b));
        counts[x.outcome as usize] += 1;
        assert!(
            x.latest.is_some() && y.latest.is_some() && y.outcome as u8 <= x.outcome as u8,
            "seed {SEED} pair {index}: {a:?} -> {b:?}, {x:?} -> {y:?}"
        );
    }
    assert_eq!(operators, [100_000; 9]);
    assert!(counts.iter().all(|&n| n > 0));
    println!("admitted pairs by base rank {counts:?}");
}

#[derive(Clone, Copy, Debug)]
enum Fault {
    None,
    Before,
    After,
    Torn,
    Corrupt,
    Rollback,
    LostTime,
    LostLease,
    Ambiguous,
}

struct Ledger {
    slot: Slot,
    high: u64,
    quarantined: bool,
    exposed: u32,
}

impl Ledger {
    fn new() -> Self {
        let mut slot = [0; 67];
        let f = frame("nominal");
        slot[..2].copy_from_slice(&[f[15], f[19]]);
        slot[2..].copy_from_slice(&f[240..305]);
        Self {
            slot,
            high: 1,
            quarantined: false,
            exposed: 0,
        }
    }
    fn assess(&self, mut f: Frame) -> Decision {
        f[15] = self.slot[0];
        f[19] = self.slot[1];
        f[240..305].copy_from_slice(&self.slot[2..]);
        put(&mut f, 312, self.high);
        if self.quarantined {
            f[305] = 3;
        }
        run(&f)
    }
    fn attempt(&mut self, mut f: Frame, fault: Fault) -> Option<Decision> {
        match fault {
            Fault::LostTime => f[307] = 0,
            Fault::LostLease => put(&mut f, 520, 0),
            _ => {}
        }
        let d = self.assess(f);
        if d.outcome != Outcome::Execute {
            return Some(d);
        }
        if matches!(fault, Fault::Before) {
            return None;
        }
        let prior = self.slot;
        self.slot = d.proposal.unwrap();
        self.high += 1;
        if matches!(fault, Fault::After) {
            return None;
        }
        match fault {
            Fault::Torn => f[305] = 2,
            Fault::Corrupt => f[305] = 3,
            Fault::Rollback => self.slot = prior,
            Fault::Ambiguous => f[305] = 1,
            _ => {}
        }
        let readback = self.assess(f);
        if readback.reasons != 1 << 7 || self.slot != d.proposal.unwrap() {
            self.quarantined = true;
            return Some(readback);
        }
        self.exposed += 1;
        assert_eq!(self.exposed, 1);
        Some(d)
    }
}

#[test]
fn histories() {
    use Fault::*;
    for (sequence, offline) in [
        (&["nominal", "nominal"][..], true),
        (&["nominal", "duplicate", "new-sample"][..], false),
        (&["waiting", "nominal"][..], false),
        (&["waiting", "expired-wait"][..], false),
    ] {
        let mut ledger = Ledger::new();
        for id in sequence {
            if offline {
                ledger = Ledger::new();
            }
            let f = frame(id);
            assert_eq!(ledger.attempt(f, None), Some(run(&f)), "{id}");
        }
    }
    let f = frame("nominal");
    let mut ledger = Ledger::new();
    assert!(ledger.attempt(f, Before).is_none());
    assert_eq!(ledger.assess(f), run(&f));
    assert!(ledger.attempt(f, After).is_none());
    assert_eq!(ledger.assess(f).reasons, 1 << 7);
    assert_eq!(ledger.exposed, 0);
    for fault in [Torn, Corrupt, Rollback, Ambiguous] {
        let mut ledger = Ledger::new();
        assert_eq!(ledger.attempt(f, fault).unwrap().reasons, 32);
        assert!(ledger.quarantined);
        assert_eq!(ledger.attempt(f, None).unwrap().reasons, 32);
        assert_eq!(ledger.exposed, 0);
    }
    for (fault, bit) in [(LostTime, 8), (LostLease, 11)] {
        let mut ledger = Ledger::new();
        assert_eq!(ledger.attempt(f, fault).unwrap().reasons, 1 << bit);
        assert_eq!(ledger.high, 1);
    }
    let faults = [
        None, Before, After, Torn, Corrupt, Rollback, LostTime, LostLease, Ambiguous,
    ];
    let mut rng = SplitMix(42);
    let inputs = [f, frame("waiting"), frame("new-sample"), frame("lapsed")];
    for _ in 0..10_000 {
        let mut ledger = Ledger::new();
        for _ in 0..12 {
            let input = inputs[rng.next() as usize % inputs.len()];
            let fault = faults[rng.next() as usize % faults.len()];
            ledger.attempt(input, fault);
            assert!(ledger.high <= 2);
        }
    }
}

#[test]
fn discrete_expiry_and_quality_match_the_shared_tag() {
    use orbital_foundation_estimate_tag::{Gps, Quality, Scenario, ScenarioEpoch, Source, TagV1};
    let mut f = frame("nominal");
    let tag = ScenarioEpoch(Gps(-1))
        .map(TagV1 {
            sample: Gps(-1),
            valid_through: Gps(299_999_999_999),
            quality: Quality::Valid,
            source: Source::RecordedEstimate,
        })
        .unwrap();
    // Exercise the mode channel with a synthetic timestamp, independent of orbit data.
    let offset = 672 + 3 * 32;
    put(&mut f, offset, tag.sample.0);
    put(&mut f, offset + 16, tag.valid_through.0);
    f[993 + 3] = tag.source as u8;
    for now in [300_000_000_000, 300_000_000_001] {
        put(&mut f, 512, now);
        for limit in [528, 600] {
            put(&mut f, limit + 3 * 8, now);
        }
        for quality in [Quality::Valid, Quality::Invalid, Quality::Missing] {
            f[984 + 3] = quality as u8;
            let expected = TagV1 { quality, ..tag };
            let d = run(&f);
            assert_eq!(d.unknown & 8 == 0, expected.covers(Scenario(now)));
            assert_eq!(
                (d.age_mask & 8 != 0).then_some(d.ages[3]),
                expected.age_at(Scenario(now))
            );
        }
    }
}

#[test]
fn strict_tracking_boundaries_and_overflow() {
    for (id, margin) in [
        ("tracking-below", 1),
        ("tracking-equal", 0),
        ("tracking-above", -1),
        ("growth-below", 1),
        ("growth-equal", 0),
        ("growth-above", -1),
        ("age-pass", 1),
        ("age-fail", 0),
        ("width-pass", 1),
        ("width-fail", 0),
        ("growth-overflow", i128::MIN),
    ] {
        assert_eq!(run(&frame(id)).margins[3], margin, "{id}");
    }
    let mut f = frame("nominal");
    put(&mut f, layout::HI, u64::MAX);
    for offset in [layout::AGE + 16, layout::AGE_LIMIT + 16] {
        put(&mut f, offset, u64::MAX);
    }
    let d = run(&f);
    assert_eq!(d.margins[3], i128::MIN);
    assert_ne!(d.reasons & (1 << 27), 0);
    assert_eq!(d.outcome, Outcome::Inhibit);
}
