use super::common::*;
use super::{NOW, run};
use orbital_resources_shadow_observation::*;

pub const SEED: u64 = 0x8ff6_0923_404a_a831;
pub fn widening_pairs(mut check: impl FnMut(usize, Frame, Frame)) {
    let mut rng = SplitMix(SEED);
    let nominal = frame("nominal");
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
        check(index, a, b);
    }
    assert_eq!(operators, [100_000; 9]);
}

#[derive(Clone, Copy, Debug)]
pub enum Fault {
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

pub struct Ledger {
    pub slot: Slot,
    pub high: u64,
    pub quarantined: bool,
    pub exposed: u32,
}

impl Ledger {
    pub fn new() -> Self {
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
    pub fn assess(&self, mut f: Frame) -> Decision {
        f[15] = self.slot[0];
        f[19] = self.slot[1];
        f[240..305].copy_from_slice(&self.slot[2..]);
        put(&mut f, 312, self.high);
        if self.quarantined {
            f[305] = 3;
        }
        run(&f)
    }
    pub fn attempt(&mut self, mut f: Frame, fault: Fault) -> Option<Decision> {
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
