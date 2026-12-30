//! Fixed-storage tracking caller. The simulator can only supply messages.
use orbital_attitude_control::*;
use orbital_foundation_rotation::{Quaternion, RadPerSec, RadPerSec2, Reference, Vector3};

pub const T: u64 = 1_000_000_000;
pub const N: usize = 4;
pub type Wheels = [f64; N];
pub fn seconds(ns: u64) -> f64 {
    ns as f64 / T as f64
}

pub use orbital_attitude_control::estimator::Message;
#[derive(Clone, Copy, Debug)]
pub struct Input {
    pub now: u64,
    pub hold: u64,
    pub estimate: Option<Message<Estimate>>,
    pub feedback: Option<Message<Wheels>>,
    pub reference: Option<Message<Reference>>,
}

#[derive(Clone, Copy, Default, Debug)]
pub struct Command {
    pub body: Vector3,
    pub reaction: Vector3,
    pub requested: Wheels,
    pub limited: Wheels,
    pub clips: [Clips; N],
}
impl Command {
    pub fn storage(&mut self) -> Held<'_> {
        Held {
            command_nm: &mut self.body,
            predicted_reaction_nm: &mut self.reaction,
            requested_nm: &mut self.requested,
            limited_nm: &mut self.limited,
            clips: &mut self.clips,
            trace: None,
        }
    }
}

pub const NO_ESTIMATE: u16 = 1;
pub const STALE_ESTIMATE: u16 = 2;
pub const BAD_ESTIMATE: u16 = 4;
pub const NO_FEEDBACK: u16 = 8;
pub const STALE_FEEDBACK: u16 = 16;
pub const BAD_FEEDBACK: u16 = 32;
pub const NO_REFERENCE: u16 = 64;
pub const CLOCK: u16 = 128;
pub const PREDICTION: u16 = 256;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Policy {
    #[default]
    Reuse,
    Body,
    Spatial,
}

impl Policy {
    // Precondition: both messages passed prepare. No changes to the cached sample.
    pub fn predict(self, e: &Estimate, r: &Reference, age: f64) -> Option<Estimate> {
        let rate = match self {
            Self::Reuse => return Some(*e),
            Self::Body => e.body_rate,
            Self::Spatial => r.rate_inertial_rad_s.vector(),
        };
        let [x, y, z] = rate.0.map(|v| v * (age * 0.5));
        let u = x * x + y * y + z * z;
        if !(0.0..=0.05 * 0.05).contains(&u) {
            return None;
        }
        let c = 1. + u * (-0.5 + u * (1. / 24. - u / 720.));
        let sinc = 1. + u * (-1. / 6. + u * (1. / 120. - u / 5040.));
        let delta = [c, x * sinc, y * sinc, z * sinc];
        let (left, right) = if self == Self::Body {
            (e.attitude.0, delta)
        } else {
            (delta, e.attitude.0)
        };
        let [a, b, c, d] = left;
        let [w, x, y, z] = right;
        let attitude = [
            a * w - b * x - c * y - d * z,
            a * x + b * w + c * z - d * y,
            a * y - b * z + c * w + d * x,
            a * z + b * y - c * x + d * w,
        ];
        Some(Estimate {
            attitude: Quaternion(attitude),
            ..*e
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
    Active,
    Suppressed,
    Recovering,
}
#[derive(Clone, Copy, Debug)]
pub struct Decision {
    pub mode: Mode,
    pub causes: u16,
    pub discarded: u8,
    pub observation: Option<Observation>,
}

#[derive(Default, Clone, Copy, Debug)]
pub struct Caller {
    last: Option<u64>,
    estimate: Option<Message<Estimate>>,
    feedback: Option<Message<Wheels>>,
    // Before first acquisition, no recovery delay applies.
    started: bool,
    remaining: u8,
}

fn select<V: Copy>(
    latest: &mut Option<Message<V>>,
    incoming: Option<Message<V>>,
    now: u64,
    channel: u8,
    decision: &mut Decision,
) {
    if let Some(m) = incoming {
        if m.sample > m.arrival || m.arrival > now {
            decision.causes |= CLOCK;
        } else if latest.is_some_and(|old| old.sample >= m.sample) {
            decision.discarded |= channel;
        } else {
            *latest = Some(m);
        }
    }
}

fn faults<V>(message: &Option<Message<V>>, now: u64, missing: u16, window: u64) -> u16 {
    match message {
        None => missing,
        Some(m) if !m.valid => missing << 2,
        Some(m) if now - m.sample > window => missing << 1,
        Some(_) => 0,
    }
}

impl Caller {
    #[inline]
    pub fn tick(
        &mut self,
        cfg: &Config,
        input: &Input,
        command: &mut Command,
        stage: &mut [Staged],
    ) -> Result<Decision, TickError> {
        self.tick_with(cfg, input, command, stage, Policy::Reuse, 2 * T)
    }

    #[inline]
    pub fn tick_with(
        &mut self,
        cfg: &Config,
        input: &Input,
        command: &mut Command,
        stage: &mut [Staged],
        policy: Policy,
        window: u64,
    ) -> Result<Decision, TickError> {
        let now = input.now;
        let elapsed = now
            .checked_sub(self.last.unwrap_or(now))
            .ok_or(TickError::Elapsed)?;
        let mut next = *self;
        next.last = Some(now);
        let mut d = Decision {
            mode: Mode::Suppressed,
            causes: 0,
            discarded: 0,
            observation: None,
        };
        select(&mut next.estimate, input.estimate, now, 1, &mut d);
        select(&mut next.feedback, input.feedback, now, 2, &mut d);
        let mut reference = None;
        select(&mut reference, input.reference, now, 4, &mut d);
        d.causes |= faults(&next.estimate, now, NO_ESTIMATE, window)
            | faults(&next.feedback, now, NO_FEEDBACK, 2 * T);
        if !reference.is_some_and(|r| r.sample == now && r.valid) {
            d.causes |= NO_REFERENCE;
        }
        let interval = Interval {
            elapsed_s: seconds(elapsed),
            hold_s: seconds(input.hold),
        };
        // Validate all channels even if another is missing or corrupt. Substitute
        // neutral values only to continue validation after a fault. A nonzero
        // cause mask prevents evaluating these stand-ins. At most three bad
        // channels can be removed before preparation succeeds.
        const IDENTITY: Quaternion = Quaternion([1., 0., 0., 0.]);
        const REST: Estimate = Estimate {
            attitude: IDENTITY,
            body_rate: Vector3([0.; 3]),
        };
        const FIXED: Reference = Reference {
            attitude: IDENTITY,
            rate_inertial_rad_s: RadPerSec::ZERO,
            acceleration_inertial_rad_s2: RadPerSec2::ZERO,
        };
        let mut estimate = next.estimate.as_ref().map_or(&REST, |m| &m.value);
        let mut feedback = next.feedback.as_ref().map_or(&[0.; N], |m| &m.value);
        let mut target = reference.as_ref().map_or(&FIXED, |m| &m.value);
        loop {
            match prepare(
                cfg,
                estimate,
                Demand::Track(target),
                feedback,
                interval,
                command.storage(),
            ) {
                Ok(_) if d.causes != 0 => break,
                Ok(_) if next.remaining > 1 => {
                    next.remaining -= 1;
                    d.mode = Mode::Recovering;
                    break;
                }
                Ok(p) => {
                    let observation =
                        if policy == Policy::Reuse || next.estimate.unwrap().sample == now {
                            p.evaluate(stage)?
                        } else {
                            let age = now
                                .checked_sub(next.estimate.unwrap().sample)
                                .ok_or(TickError::Elapsed)?;
                            let Some(copy) = policy.predict(estimate, target, seconds(age)) else {
                                d.causes |= PREDICTION;
                                break;
                            };
                            match prepare(
                                cfg,
                                &copy,
                                Demand::Track(target),
                                feedback,
                                interval,
                                command.storage(),
                            ) {
                                Ok(predicted) => predicted.evaluate(stage)?,
                                Err(TickError::EstimateAttitude) => {
                                    d.causes |= PREDICTION;
                                    break;
                                }
                                Err(error) => return Err(error),
                            }
                        };
                    d.observation = Some(observation);
                    d.mode = Mode::Active;
                    next.started = true;
                    next.remaining = 0;
                    break;
                }
                Err(TickError::EstimateAttitude | TickError::BodyRate) => {
                    d.causes |= BAD_ESTIMATE;
                    estimate = &REST;
                }
                Err(TickError::Feedback(_) | TickError::OverCapacity(_)) => {
                    d.causes |= BAD_FEEDBACK;
                    feedback = &[0.; N];
                }
                Err(
                    TickError::ReferenceAttitude
                    | TickError::ReferenceRate
                    | TickError::ReferenceAcceleration,
                ) => {
                    d.causes |= NO_REFERENCE;
                    target = &FIXED;
                }
                Err(error) => return Err(error),
            }
        }
        if d.causes != 0 && next.started {
            next.remaining = 2;
        }
        if d.mode != Mode::Active && input.hold > 0 {
            *command = Command::default();
        }
        *self = next;
        Ok(d)
    }
}
