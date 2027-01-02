//! Caller attestation for two simulated instruments. SHDW alone evaluates age.
use super::shadow::layout::*;
use super::{
    T,
    recording::word,
    shadow::Frame,
    tag::{Gps, Quality, ScenarioEpoch, Source},
};
use orbital_resources_projection::{Initial, Projection, Step};

#[derive(Clone, Copy, PartialEq, Eq)]
enum Quantity {
    RemainingMwh,
    UsedBytes,
    UsedWh,
}
#[derive(Clone, Copy, PartialEq, Eq)]
enum Origin {
    Confirmed(u8),
    Planned,
    Projected,
    Approved,
    Recommended,
}
#[derive(Clone, Copy, PartialEq, Eq)]
struct Sample {
    subject: &'static str,
    device: &'static str,
    quantity: Quantity,
    range: [u64; 2],
    capacity: u64,
    epoch: Gps,
    sample: Gps,
    arrival: Gps,
    quality: Quality,
    origin: Origin,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u8)]
pub enum Binding {
    Bound,
    Missing,
    Unconfirmed,
    Invalid,
    Conflict,
    Excess,
}

#[derive(Clone, Copy, Default)]
struct Channel {
    pair: [Option<Sample>; 2],
    excess: bool,
}
#[derive(Clone, Copy)]
pub struct Evidence([Channel; 2]);

const DEVICES: [&str; 2] = ["pack", "recorder"];
const UNITS: [Quantity; 2] = [Quantity::RemainingMwh, Quantity::UsedBytes];

impl Channel {
    fn select(self, i: usize, epoch: ScenarioEpoch, frame: &Frame) -> Result<Sample, Binding> {
        if self.excess {
            return Err(Binding::Excess);
        }
        let mut best: Option<Sample> = None;
        let mut absent = Binding::Missing;
        for s in self.pair.into_iter().flatten() {
            let Origin::Confirmed(witness) = s.origin else {
                absent = Binding::Unconfirmed;
                continue;
            };
            // Reject an invalid confirmation even if an older reading looks good.
            let arrival = epoch.to_scenario(s.arrival).ok_or(Binding::Invalid)?;
            if s.subject != "sat"
                || frame[13] != 3
                || &frame[112..115] != b"sat"
                || s.device != DEVICES[i]
                || witness != (i + 1) as u8
                || s.quantity != UNITS[i]
                || s.capacity != word(frame, BATTERY_CAPACITY + 8 * i)
                || s.range[0] > s.range[1]
                || s.range[1] > s.capacity
                || s.epoch != epoch.0
                || s.quality != Quality::Valid
                || epoch.to_scenario(s.sample).is_none()
                || s.sample > s.arrival
                || arrival.0 > word(frame, LO)
            {
                return Err(Binding::Invalid);
            }
            if let Some(old) = best {
                if s.sample == old.sample && s != old {
                    return Err(Binding::Conflict);
                }
                if s.sample <= old.sample {
                    continue;
                }
            }
            best = Some(s);
        }
        best.ok_or(absent)
    }
}
impl Evidence {
    pub fn bind(self, epoch: ScenarioEpoch, frame: &mut Frame) -> [Binding; 2] {
        std::array::from_fn(|i| {
            let (why, fields, upper) = match self.0[i].select(i, epoch, frame) {
                Ok(s) => (
                    Binding::Bound,
                    [
                        epoch.to_scenario(s.sample).unwrap().0,
                        epoch.to_scenario(s.arrival).unwrap().0,
                        u64::MAX,
                        s.range[0],
                    ],
                    s.range[1],
                ),
                Err(why) => (why, [0; 4], 0),
            };
            let start = SAMPLES + 32 * i;
            for (dst, x) in frame[start..start + 32]
                .as_chunks_mut::<8>()
                .0
                .iter_mut()
                .zip(fields)
            {
                dst.copy_from_slice(&x.to_le_bytes());
            }
            let at = UPPER + 8 * i;
            frame[at..at + 8].copy_from_slice(&upper.to_le_bytes());
            frame[QUALITY + i] = if why == Binding::Bound {
                Quality::Valid
            } else {
                Quality::Missing
            } as u8;
            frame[LABELS + i] = Source::ReferenceStandIn as u8;
            why
        })
    }
}

// The plan has its own 10 Wh battery. Offered service is not a readback.
fn plan() -> (u64, u64) {
    let mut p = Projection::new(Initial {
        storage_used_mb: Some(95.),
        storage_capacity_mb: Some(100.),
        battery_used_wh: Some(9.),
        battery_capacity_wh: Some(10.),
        ..Default::default()
    })
    .unwrap();
    let contact = p
        .advance(Step {
            offered_mb: 30.,
            battery_delta_wh: 2.,
            ..Default::default()
        })
        .unwrap();
    let image = p
        .advance(Step {
            produced_mb: 10.,
            battery_delta_wh: 3.,
            ..Default::default()
        })
        .unwrap();
    assert_eq!(
        (
            contact.storage_used_mb,
            image.storage_used_mb,
            image.overflow_mb,
            image.battery_used_wh
        ),
        (Some(65.), Some(75.), Some(0.), Some(14.))
    );
    (
        (contact.storage_used_mb.unwrap() * 1e6) as u64,
        image.battery_used_wh.unwrap() as u64,
    )
}

// Decode only the frozen caller's input vocabulary. No expected decisions or truth.
impl Evidence {
    pub fn read(epoch: ScenarioEpoch, now: u64, inputs: [&str; 2]) -> Self {
        Self(std::array::from_fn(|i| {
            let mut channel = Channel::default();
            for (index, token) in inputs[i].split('+').enumerate() {
                let Some(dst) = channel.pair.get_mut(index) else {
                    channel.excess = true;
                    break;
                };
                let scale = [1000, 1_000_000][i];
                let at = Gps(epoch.0.0.checked_add_unsigned(now - T).unwrap());
                let mut s = Sample {
                    subject: "sat",
                    device: DEVICES[i],
                    quantity: UNITS[i],
                    range: [49 * scale, 51 * scale],
                    capacity: 100 * scale,
                    epoch: epoch.0,
                    sample: at,
                    arrival: at,
                    quality: Quality::Valid,
                    origin: Origin::Confirmed((i + 1) as u8),
                };
                match token {
                    "-" => continue,
                    "ok" => (),
                    "edge" => s.sample.0 -= T as i64,
                    "old" => s.sample.0 -= T as i64 + 1,
                    "late" => s.arrival.0 += T as i64 + 1,
                    "future" => s.sample.0 += T as i64 + 1,
                    "before" => s.sample.0 = epoch.0.0 - 1,
                    "epoch" => s.epoch.0 += 1,
                    "invalid" => s.quality = Quality::Invalid,
                    "unit" => s.quantity = UNITS[1 - i],
                    "subject" => s.subject = "other",
                    "device" => s.device = DEVICES[1 - i],
                    "witness" => s.origin = Origin::Confirmed(0),
                    "capacity" => s.capacity -= 1,
                    "over" => s.range[1] = s.capacity + 1,
                    "inverted" => s.range.swap(0, 1),
                    "other" => s.range = [55 * scale; 2],
                    "planned" => s.origin = Origin::Planned,
                    "approved" => s.origin = Origin::Approved,
                    "advice" => s.origin = Origin::Recommended,
                    "projection" if i == 1 => {
                        s.range = [plan().0; 2];
                        s.origin = Origin::Projected
                    }
                    "debt" if i == 0 => {
                        s.range = [plan().1; 2];
                        s.quantity = Quantity::UsedWh;
                        s.device = "plan";
                        s.capacity = 10;
                        s.origin = Origin::Projected
                    }
                    value => s.range = [value.parse().expect("unknown measurement"); 2],
                }
                *dst = Some(s);
            }
            channel
        }))
    }
}
