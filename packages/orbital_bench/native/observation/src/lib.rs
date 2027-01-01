//! Fixed synchronous observation experiment. The caller owns delivery and the plant.
#![no_std]
#![forbid(unsafe_code)]

#[cfg(test)]
use orbital_foundation_rotation::Quaternion;
use orbital_foundation_rotation::{Reference, Vector3};
pub mod candidate;
pub mod crosscheck;
pub mod guidance;
pub mod monitor;
pub mod moving;
pub mod source;
pub mod tracking;
pub mod verification;
use control::{Allocation, Config, Vehicle, Wheel};
use monitor::{Drive, Indications, Monitor, Precision};
use shadow::layout::{ANGLE_HIGH, HI, LABELS, LO, QUALITY, SAMPLES};
const _: () = assert!(shadow::SIZE == 1032 && tag::VERSION == 1 && nav::VERSION == 1);
const POINT: usize = SAMPLES + 2 * 32;
const CONDITIONS: usize = SAMPLES + 8 * 32;
use tag::{Quality, Scenario, ScenarioEpoch, Source, TagV1};

pub const SECOND: u64 = 1_000_000_000;
pub const END: usize = 370;

const fn wheel(axis: [f64; 3]) -> Wheel<'static> {
    Wheel {
        axis_body: Vector3(axis),

        capacity_nms: 0.2,
        rated_nm: 0.02,
        rotor_kg_m2: 0.,
        curve: &[],
    }
}
const X: [f64; 3] = [1., 0., 0.];
const Y: [f64; 3] = [0., 1., 0.];
const Z: [f64; 3] = [0., 0., 1.];
const ROWS: [Vector3; 4] = [
    Vector3(X),
    Vector3(Y),
    Vector3([0., 0., 0.5]),
    Vector3([0., 0., 0.5]),
];
const WHEELS: [Wheel; 4] = [wheel(X), wheel(Y), wheel(Z), wheel(Z)];

#[derive(Clone, Copy)]
pub struct Tick {
    pub now: u64,
    pub attitude: TagV1<Scenario>,
    pub arrival: u64,
    pub bound_udeg: u64,
    pub estimate: control::Estimate,
    pub feedback: Option<Feedback>,
    pub rotor: Option<Feedback>,
    pub drive: Option<Drive>,
    pub missed: bool,
    pub reference: Reference,
}

#[derive(Default, Clone, Copy, Debug)]
pub struct Command {
    pub body: Vector3,
    pub reaction: Vector3,
    pub requested: [f64; 4],
    pub limited: [f64; 4],
    pub clips: [control::Clips; 4],
}

#[derive(Debug, PartialEq, Eq, Clone, Copy)]
#[repr(u8)]
pub enum Mode {
    Active,
    Terminal,
    Stale,
    Invalid,
    Suppressed,
    Recovering,
}

#[derive(Debug, PartialEq, Eq, Clone, Copy)]
#[repr(u8)]
pub enum Coverage {
    Covered,
    Uncovered,
    Invalid,
}

#[derive(Debug, PartialEq, Eq, Clone, Copy)]
#[repr(u8)]
pub enum IntegrationError {
    EpochRange = 1,
    GpsOverflow,
    Time,
    Prior,
    Control,
}

impl core::fmt::Display for IntegrationError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::EpochRange => f.write_str("epoch out of range"),
            Self::GpsOverflow => f.write_str("overflow in GPS time"),
            Self::Time => f.write_str("invalid observation time"),
            Self::Prior => f.write_str("invalid navigation prior"),
            Self::Control => f.write_str("attitude control failed"),
        }
    }
}

impl core::error::Error for IntegrationError {}

#[derive(Clone, Copy, Debug)]
pub struct Feedback {
    pub sample: u64,
    pub arrival: u64,
    pub valid: bool,
    pub value: [f64; 4],
}

pub const MISSING: u8 = 1;
pub const OLD: u8 = 2;
pub const BAD: u8 = 4;
pub const CLOCK: u8 = 8;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Delivery {
    pub cause: u8,
    pub discarded: bool,
    /// Selected sample time and age in scenario nanoseconds.
    pub selected: Option<(u64, u64)>,
    pub remaining: u8,
    pub missed: bool,
}

type Navigation = Option<(nav::Report, nav::Estimate, TagV1<Scenario>)>;

enum Tracking<'a> {
    Fixed(Option<&'a candidate::Forecast>),
    Moving(Option<[u64; 3]>),
}

pub struct Output {
    pub indications: Indications,
    pub delivery: Delivery,
    pub mode: Mode,
    pub command: Command,
    pub navigation: Navigation,
    pub assessment: Option<(Coverage, shadow::Decision)>,
}

pub struct Observation<S: nav::Sqrt, N: source::Source<S> = nav::Navigator<S>> {
    monitor: Monitor,
    epoch: ScenarioEpoch,
    next: usize,
    feedback: Option<Feedback>,
    started: bool,
    remaining: u8,
    config: Config<'static>,
    orbit: N,
    scratch: N::Work,
    math: core::marker::PhantomData<S>,
    stage: [control::Staged; 4],
}

impl<S: nav::Sqrt> Observation<S> {
    pub fn new(
        epoch: ScenarioEpoch,
        prior: &nav::Prior,
        precision: Precision,
    ) -> Result<Self, IntegrationError> {
        let mut orbit = nav::Navigator::gnss_minute();
        orbit
            .initialize(prior)
            .map_err(|_| IntegrationError::Prior)?;
        Self::from_source(epoch, orbit, precision)
    }
    /// Consume one ordered sample. An error ends the replay; discard this caller.
    pub fn step(
        &mut self,
        t: &Tick,
        fix: Option<&nav::Fix>,
        request: Option<&mut shadow::Frame>,
    ) -> Result<Output, IntegrationError> {
        let navigation = self.navigate(t, fix, false)?;
        let indications = self.monitor.sample(t);
        self.finish(
            t,
            navigation,
            request,
            Tracking::Fixed(None),
            Some(&t.reference),
            indications,
        )
    }
}

impl<S: nav::Sqrt, N: source::Source<S>> Observation<S, N> {
    fn from_source(
        epoch: ScenarioEpoch,
        orbit: N,
        precision: Precision,
    ) -> Result<Self, IntegrationError> {
        Self::configured(epoch, orbit, precision, [5.; 3])
    }
    fn configured(
        epoch: ScenarioEpoch,
        orbit: N,
        precision: Precision,
        [x, y, z]: [f64; 3],
    ) -> Result<Self, IntegrationError> {
        let tag = epoch
            .map(orbit.nav().tag())
            .ok_or(IntegrationError::EpochRange)?;
        if tag.sample != Scenario(0) {
            return Err(IntegrationError::Time);
        }
        let config = Config::new(
            control::Spec {
                vehicle: Vehicle {
                    inertia_kg_m2: [[x, 0., 0.], [0., y, 0.], [0., 0., z]],
                    wheels: &WHEELS,
                },
                period_s: 1.,
                gains: Some(control::Gains {
                    omega_n: 0.1,
                    zeta: 0.8,
                }),
                allocation: Allocation { rows_body: &ROWS },
            },
            control::Capacity {
                wheels: 4,
                curve_points: 0,
            },
        )
        .map_err(|_| IntegrationError::Control)?;
        Ok(Self {
            monitor: Monitor::new(precision),
            epoch,
            next: 0,
            feedback: None,
            started: false,
            remaining: 0,
            config,
            orbit,
            scratch: Default::default(),
            math: core::marker::PhantomData,
            stage: Default::default(),
        })
    }

    #[inline(always)]
    fn navigate(
        &mut self,
        t: &Tick,
        fix: Option<&N::Fix>,
        estimated: bool,
    ) -> Result<Navigation, IntegrationError> {
        use IntegrationError::*;
        let k = self.next;
        if k > END
            || t.now != k as u64 * SECOND
            || t.attitude.sample.0 > t.arrival
            || t.arrival > t.now
            || t.attitude.source
                != if estimated {
                    Source::RecordedEstimate
                } else {
                    Source::ReferenceStandIn
                }
            || (!k.is_multiple_of(60) || k == 0) && fix.is_some()
        {
            return Err(Time);
        }
        // Never turn a failed time conversion into absence.
        let gps = self
            .epoch
            .0
            .0
            .checked_add_unsigned(t.now)
            .ok_or(GpsOverflow)?;
        let navigation = if k.is_multiple_of(60) {
            // Successful initialization installs an estimate. No step removes it.
            let report = if k == 0 {
                self.orbit.nav().estimate().unwrap().outcome
            } else {
                self.orbit.update(gps, fix, &mut self.scratch)
            };
            let mapped = self.epoch.map(self.orbit.nav().tag()).ok_or(EpochRange)?;
            Some((report, *self.orbit.nav().estimate().unwrap(), mapped))
        } else {
            None
        };

        Ok(navigation)
    }

    #[inline(always)]
    fn finish(
        &mut self,
        t: &Tick,
        navigation: Navigation,
        request: Option<&mut shadow::Frame>,
        tracking: Tracking<'_>,
        reference: Option<&Reference>,
        indications: Indications,
    ) -> Result<Output, IntegrationError> {
        use IntegrationError::*;
        let k = self.next;
        let mut delivery = Delivery {
            missed: t.missed,
            ..Delivery::default()
        };
        if let Some(f) = t.feedback {
            if f.sample > f.arrival || f.arrival > t.now {
                delivery.cause = CLOCK;
                delivery.discarded = true;
            } else if self.feedback.is_some_and(|old| old.sample >= f.sample) {
                delivery.discarded = true;
            } else {
                self.feedback = Some(f);
            }
        }
        let feedback = match &self.feedback {
            Some(f) => {
                let age = t.now - f.sample;
                delivery.selected = Some((f.sample, age));
                if !f.valid {
                    delivery.cause |= BAD;
                } else if age > 2 * SECOND {
                    delivery.cause |= OLD;
                }
                &f.value
            }
            None => {
                delivery.cause |= MISSING;
                &[0.; 4]
            }
        };
        let mut c = Command::default();
        let mode = if reference.is_none() {
            Mode::Suppressed
        } else if t.attitude.quality != Quality::Valid {
            Mode::Invalid
        } else if t.attitude.sample.0 != t.now || !t.attitude.covers(Scenario(t.now)) {
            Mode::Stale
        } else {
            let held = control::Held {
                command_nm: &mut c.body,
                predicted_reaction_nm: &mut c.reaction,
                requested_nm: &mut c.requested,
                limited_nm: &mut c.limited,
                clips: &mut c.clips,
                trace: None,
            };
            let interval = control::Interval {
                elapsed_s: if k == 0 { 0. } else { 1. },
                hold_s: if k == END { 0. } else { 1. },
            };
            match control::prepare(
                &self.config,
                &t.estimate,
                control::Demand::Track(reference.unwrap_or(&t.reference)),
                feedback,
                interval,
                held,
            ) {
                Ok(_) if delivery.cause != 0 => Mode::Suppressed,
                Ok(_) if self.remaining > 1 => {
                    self.remaining -= 1;
                    Mode::Recovering
                }
                Ok(p) => {
                    self.started = true;
                    self.remaining = 0;
                    match p.evaluate(&mut self.stage).map_err(|_| Control)?.status {
                        control::Status::Terminal => Mode::Terminal,
                        _ => Mode::Active,
                    }
                }
                Err(control::TickError::Feedback(_) | control::TickError::OverCapacity(_)) => {
                    delivery.cause |= BAD;
                    Mode::Suppressed
                }
                Err(control::TickError::EstimateAttitude | control::TickError::BodyRate) => {
                    Mode::Invalid
                }
                Err(_) => return Err(Control),
            }
        };
        if self.started && delivery.cause != 0 {
            self.remaining = 2;
        }
        delivery.remaining = self.remaining;
        let assessment = if let Some(frame) = request {
            let orbit = self.epoch.map(self.orbit.nav().tag()).ok_or(EpochRange)?;
            let coverage = compose::<S>(frame, t, mode, orbit, tracking)?;
            Some((coverage, shadow::decide(&shadow::prepare(frame))))
        } else {
            None
        };
        self.next += 1;
        self.monitor.published = if t.missed { [0.; 4] } else { c.limited };
        Ok(Output {
            indications,
            delivery,
            mode,
            command: c,
            navigation,
            assessment,
        })
    }
}

// Offsets in the resources SHDW v2 contract. Only pointing and conditions are composed.
#[inline(never)]
fn compose<S: nav::Sqrt>(
    f: &mut shadow::Frame,
    t: &Tick,
    mode: Mode,
    orbit: TagV1<Scenario>,
    tracking: Tracking<'_>,
) -> Result<Coverage, IntegrationError> {
    let word = |at: usize| u64::from_le_bytes(f[at..at + 8].try_into().unwrap());
    let (lo, hi, through) = (
        Scenario(word(LO)),
        Scenario(word(HI)),
        word(CONDITIONS + 16),
    );
    if lo.0 != t.now || hi < lo {
        return Err(IntegrationError::Time);
    }
    let evidence = match tracking {
        Tracking::Fixed(forecast) => {
            tracking::evidence::<S>(t, hi.0, word(shadow::layout::DURATION), forecast)
        }
        Tracking::Moving(evidence) => evidence,
    };
    let [error, speed, growth] = evidence.unwrap_or_default();
    for (at, x) in [
        (shadow::layout::SPEED, speed),
        (shadow::layout::GROWTH, growth),
    ] {
        f[at..at + 8].copy_from_slice(&x.to_le_bytes());
    }
    let coverage = if orbit.quality != Quality::Valid {
        Coverage::Invalid
    } else if orbit.covers(lo) && orbit.covers(hi) {
        Coverage::Covered
    } else {
        Coverage::Uncovered
    };
    if coverage == Coverage::Covered {
        f[CONDITIONS + 16..CONDITIONS + 24]
            .copy_from_slice(&through.min(orbit.valid_through.0).to_le_bytes());
    } else if f[QUALITY + 8] == Quality::Valid as u8 {
        f[QUALITY + 8] = Quality::Invalid as u8;
    }
    f[LABELS + 8] = Source::ReferenceStandIn as u8;
    for (dest, x) in f[POINT..POINT + 32].as_chunks_mut::<8>().0.iter_mut().zip([
        t.attitude.sample.0,
        t.arrival,
        t.attitude.valid_through.0,
        error,
    ]) {
        dest.copy_from_slice(&x.to_le_bytes());
    }
    f[ANGLE_HIGH..ANGLE_HIGH + 8].copy_from_slice(&t.bound_udeg.to_le_bytes());
    f[LABELS + 2] = t.attitude.source as u8;
    f[QUALITY + 2] = if evidence.is_some()
        && matches!(mode, Mode::Active | Mode::Terminal)
        && t.attitude.covers(hi)
    {
        Quality::Valid
    } else {
        Quality::Invalid
    } as u8;
    Ok(coverage)
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<guidance::Invalid>();
    check::<IntegrationError>();
    check::<moving::Refusal>();
};

#[cfg(test)]
mod tests {
    use super::*;
    struct Host;
    impl nav::Sqrt for Host {
        fn sqrt(x: f64) -> f64 {
            x.sqrt()
        }
    }

    #[test]
    fn composition_only_restricts_conditions() {
        let now = 360 * SECOND;
        let tag = TagV1 {
            sample: Scenario(now),
            valid_through: Scenario(now),
            quality: Quality::Valid,
            source: Source::ReferenceStandIn,
        };
        let t = Tick {
            now,
            attitude: tag,
            arrival: now,
            bound_udeg: 50,
            estimate: control::Estimate {
                attitude: Quaternion([1., 0., 0., 0.]),
                body_rate: Vector3::ZERO,
            },
            feedback: None,
            rotor: None,
            drive: None,
            missed: false,
            reference: control::decode_reference([1., 0., 0., 0., 0., 0., 0., 0., 0., 0.]),
        };
        let plan = include_bytes!("../fixtures/plan.bin");
        let mut frame: shadow::Frame = plan[8 + shadow::SIZE..].try_into().unwrap();
        for quality in 0..=2 {
            for value in 0..=2 {
                frame[QUALITY + 8] = quality;
                frame[CONDITIONS + 24] = value;
                for end in [now - 1, now, now + 1] {
                    let orbit = TagV1 {
                        source: Source::RecordedEstimate,
                        valid_through: Scenario(end),
                        ..tag
                    };
                    let mut out = frame;
                    compose::<Host>(&mut out, &t, Mode::Active, orbit, Tracking::Fixed(None))
                        .unwrap();
                    assert_eq!(
                        out[QUALITY + 8],
                        if end < now && quality == 2 {
                            1
                        } else {
                            quality
                        }
                    );
                    assert_eq!(
                        out[CONDITIONS..CONDITIONS + 16],
                        frame[CONDITIONS..CONDITIONS + 16]
                    );
                    assert_eq!(
                        out[CONDITIONS + 24..CONDITIONS + 32],
                        frame[CONDITIONS + 24..CONDITIONS + 32]
                    );
                    assert_eq!(
                        out[CONDITIONS + 16..CONDITIONS + 24],
                        if end < now { u64::MAX } else { end }.to_le_bytes()
                    );
                    let d = shadow::decide(&shadow::prepare(&out));
                    let bit = if quality != 2 || end < now {
                        13
                    } else {
                        [28, 18, 19][value as usize]
                    };
                    assert_eq!(d.reasons, 1 << bit);
                }
            }
        }
    }
}
