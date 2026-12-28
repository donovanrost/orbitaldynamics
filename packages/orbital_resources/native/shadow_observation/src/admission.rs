use super::layout::*;
use super::{Frame, Prepared, Quality, SIZE, channel, flag, word};

const MALFORMED: u32 = 2;
const VERSION: u32 = 4;
const CONFLICT: u32 = 16;
const LEDGER: u32 = 32;
const CAPACITY: u32 = 1;

fn field(f: &Frame, index: usize) -> Option<&[u8]> {
    let (start, width) = match index {
        0..=6 => (32 + 16 * index, 16),
        7 => (SLOT, 16),
        8..=10 => (144 + 32 * (index - 8), 32),
        _ => (256, 32),
    };
    let n = f[8 + index] as usize;
    (n != 0 && f[start + n..start + width].iter().all(|&b| b == 0)).then_some(&f[start..start + n])
}

fn mismatch(f: &Frame, a: usize, b: usize) -> bool {
    matches!((field(f,a),field(f,b)),(Some(x),Some(y)) if x!=y)
}

/// Check framing before copying the body. Rejected inputs cannot be edited into admitted ones.
pub fn prepare(bytes: &[u8]) -> Prepared {
    let reject = |admission| Prepared {
        frame: [0; SIZE],
        admission,
        readable: false,
    };
    let multiple = bytes.get(5).is_some_and(|&n| n > 1);
    if multiple
        || bytes.len() > SIZE
        || bytes
            .get(6..8)
            .is_some_and(|s| u16::from_le_bytes([s[0], s[1]]) as usize > SIZE)
        || bytes
            .iter()
            .take(20)
            .enumerate()
            .skip(8)
            .any(|(i, &n)| n > if i < 16 { 16 } else { 32 })
    {
        return reject(CAPACITY | if multiple { CONFLICT } else { 0 });
    }
    let Ok(f): Result<&Frame, _> = bytes.try_into() else {
        return reject(MALFORMED);
    };
    if &f[..5] != b"SHDW\x01"
        || f[6..8] != (SIZE as u16).to_le_bytes()
        || f[20..32] != [0; 12]
        || f[1006..] != [0; 2]
    {
        return reject(MALFORMED);
    }
    Prepared {
        frame: *f,
        admission: validate(f),
        readable: true,
    }
}

fn validate(f: &Frame) -> u32 {
    let w = |i| word(f, i);
    let mut bits = 0;
    if f[REVISION] != 1 {
        bits |= VERSION;
    }
    if w(BATTERY_CAPACITY) == 0
        || w(STORAGE_CAPACITY) == 0
        || [5, 6, 10].iter().any(|&i| field(f, i).is_none())
        || f[READ_STATUS] > 3
        || f[CONSUMED] > 1
    {
        bits |= MALFORMED;
    }
    let readable =
        f[READ_STATUS] == 0 && f[CONSUMED] <= 1 && field(f, 7).is_some() && field(f, 11).is_some();
    if !readable
        || w(GENERATION) != w(HIGH_WATER)
        || (w(GENERATION) == u64::MAX && f[CONSUMED] == 0)
    {
        bits |= LEDGER;
    }
    if f[INTEGRITY] != 1 {
        return bits | MALFORMED;
    }
    if !valid_view(f) {
        bits |= MALFORMED;
    }
    if f[5] == 0 {
        return bits | 8;
    }
    if [0, 1, 2, 3, 4, 8, 9].iter().any(|&i| field(f, i).is_none())
        || f[SINGLE_USE] != 1
        || f[OBSERVE] != 1
        || f[EFFECTS] != 1
        || w(ISSUED) > w(NOT_BEFORE)
        || w(NOT_BEFORE) > w(START)
        || w(DURATION) == 0
        || w(END) < w(START)
        || w(EXPIRY) < w(NOT_BEFORE)
    {
        bits |= MALFORMED;
    }
    if f[PROFILE..REVISION] != [1; 3] || f[MODEL] != 1 || mismatch(f, 9, 10) {
        bits |= VERSION;
    }
    if mismatch(f, 1, 5)
        || mismatch(f, 3, 6)
        || (readable
            && (mismatch(f, 0, 7) || mismatch(f, 8, 11) || w(SEQUENCE) != w(SLOT_SEQUENCE)))
    {
        bits |= CONFLICT;
    }
    let impossible = |i: usize| {
        let cap = w(BATTERY_CAPACITY + i);
        cap != 0
            && u128::from(w(BATTERY_RESERVE + i).max(w(BATTERY_FLOOR + i)))
                + u128::from(w(ENERGY + i))
                > u128::from(cap)
    };
    let short = w(DURATION) > 0
        && w(END) >= w(START)
        && w(EXPIRY) >= w(NOT_BEFORE)
        && w(EXPIRY).min(w(END)).saturating_sub(w(START)) < w(DURATION);
    bits | flag(
        short || (f[EFFECTS] == 1 && (impossible(0) || impossible(8))),
        6,
    )
}

fn valid_view(f: &Frame) -> bool {
    let w = |i| word(f, i);
    if f[HAS_CLOCK] > 1 || (f[HAS_CLOCK] == 1 && w(LO) > w(HI)) {
        return false;
    }
    for i in 0..9 {
        let Some(tag) = channel(f, i) else {
            return false;
        };
        if tag.quality == Quality::Missing {
            continue;
        }
        let offset = SAMPLES + 32 * i;
        if tag.sample.0 > w(offset + 8) || (f[HAS_CLOCK] == 1 && w(offset + 8) > w(LO)) {
            return false;
        }
        let value = w(offset + 24);
        let valid = match i {
            0..=2 => {
                let high = w(UPPER + 8 * i);
                value <= high
                    && (i == 2
                        || w(BATTERY_CAPACITY + 8 * i) == 0
                        || high <= w(BATTERY_CAPACITY + 8 * i))
            }
            5 => value <= 3,
            6 => true,
            8 => value <= 2,
            _ => value <= 1,
        };
        if !valid {
            return false;
        }
    }
    true
}
