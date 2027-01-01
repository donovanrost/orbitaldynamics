//! Pure, single-observation shadow assessment. See the package replay contract.
#![no_std]
#![forbid(unsafe_code)]
#![deny(clippy::float_arithmetic)]

mod admission;
pub mod continuity;
pub mod layout;
pub use admission::prepare;
use layout::*;
use orbital_foundation_estimate_tag::{Quality, Scenario, Source, TagV1};
const _: () = assert!(orbital_foundation_estimate_tag::VERSION == 1);

fn channel(f: &Frame, i: usize) -> Option<TagV1<Scenario>> {
    let quality = Quality::from_code(f[QUALITY + i])?;
    let source = Source::from_code(f[LABELS + i])?;
    let offset = SAMPLES + i * 32;
    let time = |at| {
        Scenario(if quality == Quality::Missing {
            0
        } else {
            word(f, at)
        })
    };
    Some(TagV1 {
        sample: time(offset),
        valid_through: time(offset + 16),
        quality,
        source,
    })
}

pub const SIZE: usize = 1032;
pub type Frame = [u8; SIZE];
/// Lengths, padded grant id and digest, sequence, generation and consumed.
pub type Slot = [u8; 67];

#[derive(Clone, Copy)]
pub struct Prepared<'a> {
    frame: Option<&'a Frame>,
    admission: u32,
}

fn word(f: &Frame, offset: usize) -> u64 {
    u64::from_le_bytes(f[offset..offset + 8].try_into().unwrap())
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
#[repr(u8)]
pub enum Outcome {
    #[default]
    Inhibit,
    Defer,
    Execute,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub struct Decision {
    pub outcome: Outcome,
    pub reasons: u32,
    pub deadline: Option<u64>,
    pub proposal: Option<Slot>,
    pub latest: Option<u64>,
    pub clock: Option<[u64; 2]>,
    pub ages: [u64; 9],
    pub age_mask: u16,
    pub unknown: u16,
    pub labels: [u8; 9],
    /// Battery and free reserves, width, pointing, drain, fill, nine age limits, tracking ceiling.
    pub limits: [u64; 16],
    pub drift: [u128; 2],
    /// Battery and recorder after demand less reserve, knowledge and tracking headroom.
    /// Tracking overflow is i128::MIN.
    pub margins: [i128; 4],
}

fn flag(condition: bool, bit: u32) -> u32 {
    u32::from(condition) << bit
}

/// Return a proposal only. A caller must separately serialize and verify any simulated commit.
pub fn decide(p: &Prepared) -> Decision {
    let mut d = Decision {
        reasons: p.admission,
        ..Decision::default()
    };
    let Some(f) = p.frame else { return d };
    let w = |i| word(f, i);
    let mut slot = [0; 67];
    slot[..2].copy_from_slice(&[f[15], f[19]]);
    slot[2..].copy_from_slice(&f[SLOT..READ_STATUS]);
    d.proposal = Some(slot);
    if d.reasons != 0 {
        return d;
    }
    d.labels.copy_from_slice(&f[LABELS..PROFILE]);
    let latest = w(EXPIRY).min(w(END)) - w(DURATION);
    d.latest = Some(latest);
    d.limits[..6].copy_from_slice(&[
        w(BATTERY_RESERVE).max(w(BATTERY_FLOOR)),
        w(FREE_RESERVE).max(w(FREE_FLOOR)),
        w(WIDTH).min(w(WIDTH_LIMIT)),
        w(POINTING).min(w(POINTING_LIMIT)),
        w(DRAIN).max(w(DRAIN_FLOOR)),
        w(FILL).max(w(FILL_FLOOR)),
    ]);
    for i in 0..9 {
        d.limits[6 + i] = w(AGE + i * 8).min(w(AGE_LIMIT + i * 8));
    }
    d.limits[15] = w(TRACKING);
    d.reasons = flag(f[CONSUMED] != 0, 7);
    if f[HAS_CLOCK] == 0 {
        d.reasons |= 1 << 8;
        return d;
    }
    let (lo, hi) = (w(LO), w(HI));
    d.clock = Some([lo, hi]);
    d.reasons |= flag(hi - lo > d.limits[2], 8)
        | flag(hi >= w(EXPIRY), 10)
        | flag(hi >= w(HORIZON), 11)
        | flag(hi > latest, 12)
        | flag(lo < w(START), 20);
    for i in 0..9 {
        let offset = SAMPLES + i * 32;
        // Admission already checked the codes and sample <= arrival <= lo <= hi.
        let quality = f[QUALITY + i];
        if quality != Quality::Missing as u8 {
            d.age_mask |= 1 << i;
            d.ages[i] = hi - w(offset);
        }
        let unknown = quality != Quality::Valid as u8
            || d.ages[i] > d.limits[6 + i]
            || (i >= 3 && w(offset + 16) < hi);
        #[cfg(debug_assertions)]
        {
            let tag = channel(f, i).expect("admitted channel");
            let age = (d.age_mask & (1 << i) != 0).then_some(d.ages[i]);
            debug_assert_eq!(age, tag.age_at(Scenario(hi)));
            let expected = if i < 3 {
                tag.quality == Quality::Valid
            } else {
                tag.covers(Scenario(hi))
            };
            debug_assert_eq!(
                quality == Quality::Valid as u8 && (i < 3 || w(offset + 16) >= hi),
                expected
            );
            debug_assert_eq!(unknown, !expected || d.ages[i] > d.limits[6 + i]);
        }
        if unknown {
            d.unknown |= 1 << i;
            d.reasons |= 1 << if i < 3 { 21 + i } else { 13 };
            continue;
        }
        let value = w(offset + 24);
        d.reasons |= match i {
            0 | 1 => {
                let drift =
                    (u128::from(d.limits[4 + i]) * u128::from(d.ages[i])).div_ceil(1_000_000_000);
                d.drift[i] = drift;
                let available = if i == 0 {
                    value
                } else {
                    w(STORAGE_CAPACITY) - w(USED_HIGH)
                };
                let remaining = u128::from(available).saturating_sub(drift);
                d.margins[i] =
                    remaining as i128 - i128::from(w(ENERGY + 8 * i)) - i128::from(d.limits[i]);
                flag(d.margins[i] < 0, 24 + i as u32)
            }
            2 => {
                d.margins[2] = i128::from(d.limits[3]) - i128::from(w(ANGLE_HIGH));
                d.margins[3] = tracking_margin(f, value, hi, d.ages[i]).unwrap_or(i128::MIN);
                flag(d.margins[2] < 0, 26) | flag(d.margins[3] <= 0, 27)
            }
            3 => flag(value == 0, 15),
            4 => flag(value == 0, 16),
            5 => flag(value != 3, 14),
            6 => flag(w(SEQUENCE) <= value, 9),
            7 => flag(value != 0, 17),
            _ => flag(value == 1, 18) | flag(value == 2, 19),
        };
    }
    if d.reasons == 0 {
        d.outcome = Outcome::Execute;
        d.reasons = 1 << 28;
        slot[58..66].copy_from_slice(&(w(GENERATION) + 1).to_le_bytes());
        slot[66] = 1;
        d.proposal = Some(slot);
    } else if d.reasons.trailing_zeros() >= 20 {
        d.outcome = Outcome::Defer;
        d.deadline = Some(latest);
    }
    d
}

// Integrate a nonnegative speed envelope to the latest possible end.
// Round each contribution up independently, including fractional nanoseconds of drift.
fn tracking_margin(f: &Frame, error: u64, hi: u64, age: u64) -> Option<i128> {
    let duration = word(f, DURATION);
    hi.checked_add(duration)?;
    let t = u128::from(age) + u128::from(duration);
    let speed = (u128::from(word(f, SPEED)) * t).div_ceil(1_000_000_000);
    let growth = (t * t)
        .checked_mul(u128::from(word(f, GROWTH)))?
        .div_ceil(2_000_000_000_000_000_000);
    let bound = u128::from(error) + u128::from(word(f, ANGLE_HIGH)) + speed + growth;
    Some(i128::from(word(f, TRACKING)) - i128::try_from(bound).ok()?)
}

/// Append one v2 host reply, shared by the port and recorded observation.
pub fn encode(d: &Decision, mut append: impl FnMut(&[u8])) {
    append(&[d.outcome as u8]);
    append(&d.reasons.to_le_bytes());
    append(&[d.deadline.is_some() as u8]);
    append(&d.deadline.unwrap_or_default().to_le_bytes());
    append(&[d.proposal.is_some() as u8]);
    append(&d.proposal.unwrap_or([0; 67]));
    append(&[d.latest.is_some() as u8]);
    append(&[d.clock.is_some() as u8]);
    append(&d.age_mask.to_le_bytes());
    append(&d.unknown.to_le_bytes());
    append(&d.labels);
    append(&d.latest.unwrap_or_default().to_le_bytes());
    for x in d
        .clock
        .unwrap_or_default()
        .into_iter()
        .chain(d.ages)
        .chain(d.limits)
    {
        append(&x.to_le_bytes());
    }
    for x in d.drift {
        append(&x.to_le_bytes());
    }
    for x in d.margins {
        append(&x.to_le_bytes());
    }
    append(&[2]);
}
