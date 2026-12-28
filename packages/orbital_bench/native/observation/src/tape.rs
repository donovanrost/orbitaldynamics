use monitor::{Drive, Precision};
use orbital_bench_observation::*;
use std::io::{self, ErrorKind::InvalidData, Read};
use tag::{Gps, Quality, Scenario, ScenarioEpoch, Source, TagV1};

pub const HEADER: &[u8] = &[
    b'O',
    b'B',
    b'S',
    4,
    tag::VERSION,
    nav::VERSION,
    2,
    2,
    Source::ReferenceStandIn as u8,
];
pub const SIGMA: [f64; 6] = [0.005, 0.005, 0.005, 0.00005, 0.00005, 0.00005];

pub struct Host;
impl nav::Sqrt for Host {
    fn sqrt(x: f64) -> f64 {
        x.sqrt()
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Case {
    Nominal,
    Exact,
    Lapse,
    Expired,
    Before,
    Overflow,
    Stale,
    Fix,
    Rate,
}
impl Case {
    pub fn parse(name: &str) -> Option<Self> {
        Some(match name {
            "nominal" => Self::Nominal,
            "exact" => Self::Exact,
            "lapse" => Self::Lapse,
            "expired" => Self::Expired,
            "before" => Self::Before,
            "overflow" => Self::Overflow,
            "stale" => Self::Stale,
            "fix" => Self::Fix,
            "rate" => Self::Rate,
            _ => return None,
        })
    }
}

pub struct Tape {
    pub precision: Precision,
    pub epoch: ScenarioEpoch,
    pub prior: nav::Prior,
    pub fixes: [Option<nav::Fix>; 6],
    pub frames: [shadow::Frame; 2],
    pub ticks: Vec<Tick>,
}

fn take<const N: usize>(r: &mut &[u8]) -> io::Result<[u8; N]> {
    let mut x = [0; N];
    r.read_exact(&mut x)?;
    Ok(x)
}
fn word(r: &mut &[u8]) -> io::Result<u64> {
    Ok(u64::from_le_bytes(take(r)?))
}
fn floats<const N: usize>(r: &mut &[u8]) -> io::Result<[f64; N]> {
    let mut xs = [0.; N];
    for x in &mut xs {
        *x = f64::from_bits(word(r)?)
    }
    Ok(xs)
}

fn packet(r: &mut &[u8]) -> io::Result<Option<Feedback>> {
    Ok({
        let value = floats(r)?;
        let sample = word(r)?;
        let arrival = word(r)?;
        match take::<1>(r)?[0] {
            0 if sample == 0 && arrival == 0 && value == [0.; 4] => None,
            flag @ (1 | 2) => Some(Feedback {
                value,
                sample,
                arrival,
                valid: flag == 1,
            }),
            _ => return Err(InvalidData.into()),
        }
    })
}

impl Tape {
    pub fn decode(r: &[u8], case: Case) -> io::Result<Self> {
        Self::decode_into(r, case, Vec::new())
    }
    pub fn decode_into(mut r: &[u8], case: Case, mut ticks: Vec<Tick>) -> io::Result<Self> {
        r = r.strip_prefix(HEADER).ok_or(InvalidData)?;
        if word(&mut r)? != SECOND {
            return Err(InvalidData.into());
        }
        let epoch = ScenarioEpoch(Gps(word(&mut r)? as i64));
        let prior = nav::Prior {
            tag: word(&mut r)? as i64,
            last_accepted: word(&mut r)? as i64,
            state: floats(&mut r)?,
            factor: floats(&mut r)?,
        };
        let mut covariance = [[0.; 6]; 6];
        for (i, s) in SIGMA.into_iter().enumerate() {
            covariance[i][i] = s * s;
        }
        let mut fixes = [None; 6];
        for fix in &mut fixes {
            *fix = Some(nav::Fix {
                tag: word(&mut r)? as i64,
                value: floats(&mut r)?,
                covariance,
            });
        }
        let frames = [take(&mut r)?, take(&mut r)?];
        let precision = match take::<1>(&mut r)?[0] {
            0 => Precision::Like,
            1 => Precision::Precise,
            _ => return Err(InvalidData.into()),
        };
        ticks.clear();
        ticks.reserve(END + 1);
        for _ in 0..=END {
            let now = word(&mut r)?;
            let attitude = TagV1 {
                sample: Scenario(word(&mut r)?),
                valid_through: Scenario(word(&mut r)?),
                quality: Quality::from_code(take::<1>(&mut r)?[0]).ok_or(InvalidData)?,
                source: Source::ReferenceStandIn,
            };
            ticks.push(Tick {
                now,
                attitude,
                arrival: word(&mut r)?,
                bound_udeg: word(&mut r)?,
                estimate: control::Estimate {
                    attitude: floats(&mut r)?,
                    body_rate: floats(&mut r)?,
                },
                feedback: packet(&mut r)?,
                missed: match take::<1>(&mut r)?[0] {
                    0 => false,
                    1 => true,
                    _ => return Err(InvalidData.into()),
                },
                reference: control::Reference::from(floats::<10>(&mut r)?),
                rotor: packet(&mut r)?,
                drive: {
                    let impulse = floats(&mut r)?;
                    match take::<1>(&mut r)?[0] {
                        16 if impulse == [0.; 4] => None,
                        inhibited @ 0..=15 => Some(Drive { impulse, inhibited }),
                        _ => return Err(InvalidData.into()),
                    }
                },
            });
        }
        if !r.is_empty() || ticks.iter().any(|t| !tracking::fixed(&t.reference)) {
            return Err(InvalidData.into());
        }
        let mut tape = Self {
            precision,
            epoch,
            prior,
            fixes,
            frames,
            ticks,
        };
        tape.edit(case);
        Ok(tape)
    }

    fn edit(&mut self, case: Case) {
        match case {
            Case::Nominal => (),
            Case::Exact | Case::Lapse => {
                self.fixes[1..].fill(None);
                if case == Case::Lapse {
                    self.frames[1][shadow::layout::HI..shadow::layout::HI + 8]
                        .copy_from_slice(&(360 * SECOND + 1).to_le_bytes());
                }
            }
            Case::Expired => self.fixes.fill(None),
            Case::Before => self.epoch = ScenarioEpoch(Gps(self.prior.tag.saturating_add(1))),
            Case::Overflow => {
                self.epoch = ScenarioEpoch(Gps(i64::MAX));
                self.prior.tag = i64::MAX;
                self.prior.last_accepted = i64::MAX;
            }
            Case::Stale => self.ticks[360].attitude.sample = Scenario(359 * SECOND),
            Case::Fix => self.fixes[0].as_mut().unwrap().value[0] += 0.001,
            Case::Rate => self.ticks[17].estimate.body_rate[2] += 0.0001,
        }
    }

    pub fn walk(&self, mut emit: impl FnMut(usize, Output)) -> Result<(), IntegrationError> {
        let mut sim = Observation::<Host>::new(self.epoch, &self.prior, self.precision)?;
        for (k, t) in self.ticks.iter().enumerate() {
            let fix = if k > 0 && k.is_multiple_of(60) {
                self.fixes[k / 60 - 1].as_ref()
            } else {
                None
            };
            // Copy each original request once. The caller supplies writable storage.
            let mut request = match k {
                300 => Some(self.frames[0]),
                360 => Some(self.frames[1]),
                _ => None,
            };
            emit(k, sim.step(t, fix, request.as_mut())?);
        }
        Ok(())
    }
}

pub fn replay(t: &Tape) -> Vec<u8> {
    let mut bytes = Vec::new();
    replay_into(t, &mut bytes);
    bytes
}

pub fn replay_into(t: &Tape, bytes: &mut Vec<u8>) {
    bytes.clear();
    bytes.reserve(58000);
    bytes.extend(b"OUT\x04");
    if let Err(error) = t.walk(|_, o| encode(bytes, &o)) {
        bytes.clear();
        bytes.extend([b'E', b'R', b'R', 4, error as u8]);
    }
}

pub fn encode(b: &mut Vec<u8>, o: &Output) {
    // One capacity check for the fixed row, then append the sparse records.
    let start = b.len();
    b.resize(start + 147, 0);
    let row = &mut b[start..];
    row[0] = o.mode as u8;
    let c = &o.command;
    for (dst, x) in row[1..113].as_chunks_mut::<8>().0.iter_mut().zip(
        c.body
            .iter()
            .chain(&c.reaction)
            .chain(&c.requested)
            .chain(&c.limited),
    ) {
        dst.copy_from_slice(&x.to_le_bytes());
    }
    for (dst, clip) in row[113..117].iter_mut().zip(c.clips) {
        *dst = clip.rating as u8 | (clip.envelope as u8) << 1 | (clip.momentum as u8) << 2;
    }
    let d = o.delivery;
    row[117..121].copy_from_slice(&[d.cause, d.discarded as u8, d.remaining, d.missed as u8]);
    let (sample, age) = d.selected.unwrap_or((u64::MAX, u64::MAX));
    row[121..129].copy_from_slice(&sample.to_le_bytes());
    row[129..137].copy_from_slice(&age.to_le_bytes());
    row[137..142].copy_from_slice(&o.indications.alarm);
    row[142..147].copy_from_slice(&o.indications.covered);
    if let Some((report, e, tag)) = o.navigation {
        for r in [report, e.outcome] {
            b.extend([r.status as u8, r.nis.is_some() as u8]);
            b.extend(r.nis.unwrap_or_default().to_le_bytes());
        }
        b.extend([
            e.version,
            e.valid as u8,
            tag.quality as u8,
            tag.source as u8,
        ]);
        for n in [e.accepted, e.rejected, e.missing] {
            b.extend(n.to_le_bytes())
        }
        for n in [
            tag.sample.0,
            tag.valid_through.0,
            e.orbit.tag as u64,
            e.orbit.last_accepted as u64,
        ] {
            b.extend(n.to_le_bytes())
        }
        for x in e.orbit.state.into_iter().chain(e.orbit.factor) {
            b.extend(x.to_le_bytes())
        }
    }
    if let Some((coverage, d)) = o.assessment {
        b.push(coverage as u8);
        shadow::encode(&d, |bytes| b.extend_from_slice(bytes));
    }
}
