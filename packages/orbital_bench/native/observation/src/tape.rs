use monitor::{Drive, Precision};
use orbital_bench_observation::*;
use orbital_foundation_rotation::Quaternion;
use orbital_foundation_rotation::Vector3;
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

#[derive(Clone, Copy)]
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
    fixes: [Option<(i64, [f64; 6])>; 6],
    pub frames: [shadow::Frame; 2],
    pub ticks: Vec<Tick>,
}

pub(crate) fn take<const N: usize>(r: &mut &[u8]) -> io::Result<[u8; N]> {
    let mut x = [0; N];
    r.read_exact(&mut x)?;
    Ok(x)
}
fn word(r: &mut &[u8]) -> io::Result<u64> {
    Ok(u64::from_le_bytes(take(r)?))
}
pub(crate) fn floats<const N: usize>(r: &mut &[u8]) -> io::Result<[f64; N]> {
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
    pub fn decode_into(mut r: &[u8], case: Case, ticks: Vec<Tick>) -> io::Result<Self> {
        let mut tape = Self::header(&mut r, ticks)?;
        let ticks = &mut tape.ticks;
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
                    attitude: Quaternion(floats(&mut r)?),
                    body_rate: Vector3(floats(&mut r)?),
                },
                feedback: packet(&mut r)?,
                missed: match take::<1>(&mut r)?[0] {
                    0 => false,
                    1 => true,
                    _ => return Err(InvalidData.into()),
                },
                reference: control::decode_reference(floats::<10>(&mut r)?),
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
        tape.edit(case);
        Ok(tape)
    }

    fn header(data: &mut &[u8], ticks: Vec<Tick>) -> io::Result<Self> {
        let mut r = *data;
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
        let mut fixes = [None; 6];
        for fix in &mut fixes {
            *fix = Some((word(&mut r)? as i64, floats(&mut r)?));
        }
        let frames = [take(&mut r)?, take(&mut r)?];
        let precision = match take::<1>(&mut r)?[0] {
            0 => Precision::Like,
            1 => Precision::Precise,
            _ => return Err(InvalidData.into()),
        };
        *data = r;
        Ok(Self {
            precision,
            epoch,
            prior,
            fixes,
            frames,
            ticks,
        })
    }
    // Every fix has the same diagonal covariance. Materialize it only
    // on the minute grid instead of retaining six dense copies.
    pub fn fix(&self, k: usize) -> Option<nav::Fix> {
        if k == 0 || !k.is_multiple_of(60) {
            return None;
        }
        let (tag, value) = self.fixes[k / 60 - 1]?;
        let mut covariance = [[0.; 6]; 6];
        for (i, s) in SIGMA.iter().enumerate() {
            covariance[i][i] = s * s;
        }
        Some(nav::Fix {
            tag,
            value,
            covariance,
        })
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
            Case::Fix => self.fixes[0].as_mut().unwrap().1[0] += 0.001,
            Case::Rate => self.ticks[17].estimate.body_rate.0[2] += 0.0001,
        }
    }

    pub fn walk(&self, emit: impl FnMut(usize, &Output)) -> Result<(), IntegrationError> {
        let mut sim = Observation::<Host>::new(self.epoch, &self.prior, self.precision)?;
        self.drive(&mut sim, emit)
    }
    #[inline(never)]
    fn drive(
        &self,
        sim: &mut Observation<Host>,
        mut emit: impl FnMut(usize, &Output),
    ) -> Result<(), IntegrationError> {
        for (k, t) in self.ticks.iter().enumerate() {
            let fix = self.fix(k);
            // Copy each original request once. The caller supplies writable storage.
            let mut request = match k {
                300 => Some(self.frames[0]),
                360 => Some(self.frames[1]),
                _ => None,
            };
            match &sim.step(t, fix.as_ref(), request.as_mut()) {
                Ok(o) => emit(k, o),
                Err(e) => return Err(*e),
            }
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
    if let Err(error) = t.walk(|_, o| encode(bytes, o)) {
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
            .0
            .iter()
            .chain(&c.reaction.0)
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

use candidate::{Candidate, Inbox, Sample};
use control::estimator::{Message, Packet, monitor::Pair};
impl control::estimator::Sqrt for Host {
    fn sqrt(x: f64) -> f64 {
        x.sqrt()
    }
}

pub const MAGIC: &[u8] = b"MEKF\x01";
pub struct Sensors {
    pub plan: Tape,
    pub paired: bool,
    pub trial: candidate::Trial,
    pub evidence: Option<verification::Evidence>,
    pub rows: Vec<Inbox>,
}

fn sensor<const N: usize, T>(
    r: &mut &[u8],
    wrap: impl FnOnce([f64; N]) -> T,
) -> io::Result<Option<Message<T>>> {
    let flag = take::<1>(r)?[0];
    if flag == 0 {
        return Ok(None);
    }
    if flag > 2 {
        return Err(InvalidData.into());
    }
    Ok(Some(Message {
        valid: flag == 1,
        sample: word(r)?,
        arrival: word(r)?,
        value: wrap(floats(r)?),
    }))
}
fn evidence(r: &mut &[u8]) -> io::Result<verification::Evidence> {
    use verification::{Evidence, Noise, Optical};
    let optical = Optical {
        count: u32::from_le_bytes(take(r)?),
        fit: floats(r)?,
        residual: floats(r)?,
        scatter: floats(r)?,
    };
    let mut gyros = [Noise::default(); 2];
    for g in &mut gyros {
        g.count = u32::from_le_bytes(take(r)?);
        g.increment = floats(r)?;
        for v in &mut g.deviation {
            *v = floats(r)?
        }
    }
    let e = Evidence { optical, gyros };
    e.valid().then_some(e).ok_or(InvalidData.into())
}
impl Sensors {
    pub fn decode(bytes: &[u8]) -> io::Result<Self> {
        let mut r = bytes.strip_prefix(MAGIC).ok_or(InvalidData)?;
        let [arm, design] = take(&mut r)?;
        if arm > 1 {
            return Err(InvalidData.into());
        }
        let trial = candidate::Trial::decode(design).ok_or(InvalidData)?;
        let evidence = if trial.design == candidate::Design::Verified {
            Some(evidence(&mut r)?)
        } else {
            None
        };
        let plan = Tape::header(&mut r, Vec::new())?;
        let mut rows = Vec::with_capacity(END + 1);
        for k in 0..=END {
            rows.push(Inbox {
                packet: Packet {
                    now: k as u64 * SECOND,
                    mid: sensor(&mut r, Vector3)?,
                    end: sensor(&mut r, Vector3)?,
                    tracker: sensor(&mut r, Quaternion)?,
                },
                second: Pair {
                    mid: sensor(&mut r, Vector3)?,
                    end: sensor(&mut r, Vector3)?,
                },
                wheel: packet(&mut r)?,
                camera: if trial.camera.is_some() {
                    let m = sensor(&mut r, Quaternion)?;
                    if m.as_ref()
                        .is_some_and(|v| !crosscheck::well_formed(v, k as u64 * SECOND))
                    {
                        return Err(InvalidData.into());
                    }
                    m
                } else {
                    None
                },
            });
        }
        if !r.is_empty() {
            return Err(InvalidData.into());
        }
        Ok(Self {
            plan,
            paired: arm == 1,
            trial,
            evidence,
            rows,
        })
    }
    pub fn walk(&self, emit: impl FnMut(&Sample)) -> Result<(), IntegrationError> {
        let t = &self.plan;
        let mut sim = Candidate::<Host>::new(
            t.epoch,
            &t.prior,
            self.paired,
            self.trial,
            self.evidence.as_ref(),
        )?;
        self.drive(&mut sim, &mut [0; shadow::SIZE], emit)
    }
    #[inline(never)]
    fn drive(
        &self,
        sim: &mut Candidate<Host>,
        scratch: &mut shadow::Frame,
        mut emit: impl FnMut(&Sample),
    ) -> Result<(), IntegrationError> {
        let t = &self.plan;
        for (k, row) in self.rows.iter().enumerate() {
            let fix = t.fix(k);
            let request = if matches!(k, 300 | 360) {
                *scratch = t.frames[usize::from(k == 360)];
                Some(&mut *scratch)
            } else {
                None
            };
            match &sim.step(row, fix.as_ref(), request) {
                Ok(s) => emit(s),
                Err(e) => return Err(*e),
            }
        }
        Ok(())
    }
    pub fn replay(&self) -> io::Result<Vec<u8>> {
        let mut b = Vec::with_capacity(100000);
        self.walk(|s| encode_sample(&mut b, s))
            .map_err(|_| InvalidData)?;
        Ok(b)
    }
}
pub fn encode_sample(b: &mut Vec<u8>, s: &Sample) {
    if let Some(status) = s.status {
        b.push(status as u8);
        b.extend(s.since.to_le_bytes());
    }
    let e = &s.estimate;
    b.extend([
        e.event as u8,
        e.message.valid as u8,
        s.paired.alarm as u8,
        s.paired.count as u8,
    ]);
    b.extend(s.tick.bound_udeg.to_le_bytes());
    for x in s
        .tick
        .estimate
        .attitude
        .0
        .into_iter()
        .chain(s.tick.estimate.body_rate.0)
    {
        b.extend(x.to_le_bytes())
    }
    if s.output.assessment.is_some() {
        for n in s.forecast.drift.into_iter().chain([s.forecast.rate]) {
            b.extend(n.to_le_bytes())
        }
    }
    encode(b, &s.output);
}

pub const MOVING: &[u8] = b"NDR\x01";

pub fn moving_walk(
    t: &Tape,
    case: moving::Case,
    emit: impl FnMut(&moving::Sample),
) -> Result<(), IntegrationError> {
    let mut walk = moving::Walk::<Host>::new(&t.prior, case)?;
    drive_moving(&mut walk, t, case, emit)
}

// Keep initialization temporaries off the playback frame.
#[inline(never)]
fn drive_moving(
    walk: &mut moving::Walk<Host>,
    t: &Tape,
    case: moving::Case,
    mut emit: impl FnMut(&moving::Sample),
) -> Result<(), IntegrationError> {
    for (k, tick) in t.ticks.iter().enumerate() {
        let mut request = match k {
            300 => Some(t.frames[0]),
            360 => Some(t.frames[1]),
            _ => None,
        };
        let fix = t.fix(k).filter(|_| case.receives(k));
        match &walk.step(tick, fix.as_ref(), request.as_mut()) {
            Ok(s) => emit(s),
            Err(e) => return Err(*e),
        }
    }
    Ok(())
}

pub fn moving_row(bytes: &mut Vec<u8>, s: &moving::Sample) {
    let start = bytes.len();
    match s.reference {
        Ok(r) => {
            bytes.push(0);
            for x in r
                .attitude
                .0
                .into_iter()
                .chain(r.rate_inertial_rad_s.vector().0)
                .chain(r.acceleration_inertial_rad_s2.vector().0)
            {
                bytes.extend(x.to_le_bytes())
            }
        }
        Err(reason) => {
            bytes.push(reason as u8);
            bytes.extend([0; 80]);
        }
    }
    encode(bytes, &s.output);
    assert!(bytes.len() - start <= 2048);
}

pub fn moving_replay(input: &[u8]) -> io::Result<Vec<u8>> {
    if input.starts_with(FIELD) || input.starts_with(DISTURBED) {
        let mut terms = [nav::gravity::Term::default(); TERMS];
        let recording = FieldTape::decode(input, &mut terms)?;
        let mut walk = recording.start().map_err(|_| InvalidData)?;
        let mut out = Vec::with_capacity(90000);
        recording
            .drive(&mut walk, |s| moving_row(&mut out, s))
            .map_err(|_| InvalidData)?;
        return Ok(out);
    }
    let (&id, b) = input
        .strip_prefix(MOVING)
        .and_then(|b| b.split_first())
        .ok_or(InvalidData)?;
    let case = *moving::CASES.get(id as usize).ok_or(InvalidData)?;
    let tape = Tape::decode(b, Case::Nominal)?;
    if tape.epoch.0.0 != tape.prior.tag || tape.precision != Precision::Like {
        return Err(InvalidData.into());
    }
    let mut out = Vec::with_capacity(90000);
    moving_walk(&tape, case, |s| moving_row(&mut out, s)).map_err(|_| InvalidData)?;
    Ok(out)
}

// Field record, followed by the standard scenario-relative observation body.
// The first measurement replaces the prior. Its factor words are reserved zero.
pub const DISTURBED: &[u8] = b"NDR\x03\x01\x10\x10";
pub const FIELD: &[u8] = b"NDR\x02\x01\x10\x10";
pub const TERMS: usize = 153;
pub struct FieldTape<'a> {
    load: Option<u16>,
    pub field: nav::gravity::Field<'a>,
    pub model: nav::correlated::Receiver,
    pub case: moving::Case,
    pub tape: Tape,
}

impl<'a> FieldTape<'a> {
    pub fn decode(input: &[u8], storage: &'a mut [nav::gravity::Term]) -> io::Result<Self> {
        let (mut r, load) = if let Some(mut body) = input.strip_prefix(DISTURBED) {
            let cap = u16::from_le_bytes(take(&mut body)?);
            if cap > 360 {
                return Err(InvalidData.into());
            }
            (body, Some(cap))
        } else {
            (input.strip_prefix(FIELD).ok_or(InvalidData)?, None)
        };
        let case = *moving::CASES
            .get(take::<1>(&mut r)?[0] as usize)
            .ok_or(InvalidData)?;
        let omitted = take::<1>(&mut r)?[0];
        if omitted & !63 != 0 {
            return Err(InvalidData.into());
        }
        let origin = word(&mut r)? as i64;
        let axes = [floats(&mut r)?, floats(&mut r)?, floats(&mut r)?];
        let [gm, radius] = floats(&mut r)?;
        let mut pairs = [[0.; 2]; TERMS];
        for pair in &mut pairs {
            *pair = floats(&mut r)?;
        }
        let field =
            nav::gravity::Field::prepare::<Host>(16, 16, gm, radius, origin, axes, &pairs, storage)
                .ok_or(InvalidData)?;
        let model = nav::correlated::Receiver {
            white: floats(&mut r)?,
            stationary: floats(&mut r)?,
            rho: f64::from_bits(word(&mut r)?),
        };
        let mut tape = Tape::decode(r, Case::Nominal)?;
        if origin.checked_add(31 * nav::MINUTE).is_none()
            || tape.epoch.0.0 != origin
            || tape.precision != Precision::Like
            || tape.prior.tag != origin
            || tape.prior.last_accepted != origin
            || tape.prior.factor != [0.; 21]
        {
            return Err(InvalidData.into());
        }
        // Each assessment must fit the fixed plan, itself shorter than
        // field support. Check the inclusive endpoint without wrapping.
        for (frame, second) in tape.frames.iter().zip([300, 360]) {
            use shadow::layout::{DURATION, HI};
            let at = |i: usize| u64::from_le_bytes(frame[i..i + 8].try_into().unwrap());
            if at(HI) != second * SECOND
                || at(DURATION) != 10 * SECOND
                || at(HI)
                    .checked_add(at(DURATION))
                    .is_none_or(|end| end > END as u64 * SECOND)
            {
                return Err(InvalidData.into());
            }
        }
        for (i, fix) in tape.fixes.iter_mut().enumerate() {
            let (tag, value) = fix.ok_or(InvalidData)?;
            if tag != origin + (i as i64 + 1) * nav::MINUTE || !value.iter().all(|x| x.is_finite())
            {
                return Err(InvalidData.into());
            }
            if omitted & (1 << i) != 0 {
                *fix = None
            }
        }
        Ok(Self {
            load,
            field,
            model,
            case,
            tape,
        })
    }
    pub fn start(&self) -> Result<moving::FieldWalk<'_, Host>, IntegrationError> {
        moving::FieldWalk::configured(
            self.tape.prior.tag,
            self.tape.prior.state,
            self.model,
            &self.field,
            self.case,
            self.load,
        )
    }
    pub fn measurement(&self, k: usize) -> Option<&nav::State> {
        if k == 0 || !k.is_multiple_of(60) {
            return None;
        }
        self.tape.fixes[k / 60 - 1].as_ref().map(|x| &x.1)
    }
    #[inline(never)]
    pub fn drive(
        &self,
        walk: &mut moving::FieldWalk<'_, Host>,
        mut emit: impl FnMut(&moving::Sample),
    ) -> Result<(), IntegrationError> {
        for (k, tick) in self.tape.ticks.iter().enumerate() {
            let mut request = match k {
                300 => Some(self.tape.frames[0]),
                360 => Some(self.tape.frames[1]),
                _ => None,
            };
            // Borrow the payload in place. Moving it through ? copies a full
            // observation row twice on the measured host.
            match &walk.step(tick, self.measurement(k), request.as_mut()) {
                Ok(sample) => emit(sample),
                Err(error) => return Err(*error),
            }
        }
        Ok(())
    }
}
