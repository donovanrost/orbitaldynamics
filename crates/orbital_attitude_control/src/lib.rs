#![no_std]
#![forbid(unsafe_code)]
//! Validation, evaluation and storage for a single attitude control sample.
//!
//! Active Hamilton [w, x, y, z] maps body to inertial. Body rate is
//! body-relative-to-inertial in body axes (rad/s). Reference derivatives
//! are spatial in inertial axes (rad/s and rad/s²). Use the planner’s radian reference,
//! align frames and use seconds on one continuous scale without leap crossings.
//! All wheel slices follow configuration order. Feedback is axial momentum
//! (N m s), advanced by the simulator or supplied by sensors. Positive rotor
//! torque increases momentum. Predicted body reaction is minus the sum of
//! limited torques times their body axes, in N m.
//!
//! [prepare] validates without mutation. Elapsed time is carried separately
//! from the next hold. A zero hold observes tracking without replacing the
//! previous command or counting clips. Passive runs skip preparation.
//! Call [Prepared::evaluate] with one reusable [Staged] slot per wheel.

mod config;
pub mod estimator;
mod evaluate;
pub use config::*;
pub use evaluate::Staged;

use orbital_foundation_rotation::{
    Quaternion, RadPerSec, RadPerSec2, Reference, UnitQuaternion, Vector3,
};
pub const REFERENCE_WIDTH: usize = 10;
pub type ReferenceRow = [f64; REFERENCE_WIDTH];

#[derive(Clone, Copy, Debug)]
pub struct Estimate {
    pub attitude: Quaternion,
    pub body_rate: Vector3,
}

/// Decode scalar-first attitude, inertial rate (rad/s) and acceleration
/// (rad/s²) without normalizing or validating. [prepare] checks them in order.
pub fn decode_reference([w, x, y, z, u, v, r, a, b, c]: ReferenceRow) -> Reference {
    Reference {
        attitude: Quaternion([w, x, y, z]),
        rate_inertial_rad_s: RadPerSec::new(Vector3([u, v, r])),
        acceleration_inertial_rad_s2: RadPerSec2::new(Vector3([a, b, c])),
    }
}

#[derive(Clone, Copy, Debug)]
pub enum Demand<'a> {
    Track(&'a Reference),
    OpenLoop(&'a [f64]),
}

#[derive(Clone, Copy, Debug)]
pub struct Interval {
    pub elapsed_s: f64,
    pub hold_s: f64,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Clips {
    pub rating: bool,
    pub envelope: bool,
    pub momentum: bool,
}

/// Present only when the motoring curve was evaluated.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Envelope {
    pub reach_rad_s: f64,
    pub bound_nm: f64,
}

#[derive(Debug)]
pub struct Held<'a> {
    pub command_nm: &'a mut Vector3,
    pub predicted_reaction_nm: &'a mut Vector3,
    pub requested_nm: &'a mut [f64],
    pub limited_nm: &'a mut [f64],
    pub clips: &'a mut [Clips],
    pub trace: Option<&'a mut [Option<Envelope>]>,
}

#[derive(Clone, Copy, Debug)]
pub struct TrackingError {
    pub vector: Vector3,
    pub abs_scalar: f64,
    pub negated: bool,
    pub half_turn: bool,
    pub delta_rate: Vector3,
}

/// A command contributes one count and its duration to each set clip flag.
/// A terminal observation contributes neither, regardless of held flags.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Status {
    Commanded { hold_s: f64 },
    Terminal,
}

#[derive(Clone, Copy, Debug)]
pub struct Observation {
    pub tracking: Option<TrackingError>,
    pub stored_nms: Vector3,
    pub status: Status,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TickError {
    StageLength,
    StoredMomentum,
    TrackingRate,
    Command,
    OpenLoopCommand,
    Request(usize),
    MomentumRange(usize),
    EnvelopeSpeed(usize),
    Reaction,
    FeedbackLength,
    RequestedLength,
    LimitedLength,
    ClipsLength,
    TraceLength,
    DemandLength,
    Elapsed,
    Hold,
    EstimateAttitude,
    BodyRate,
    TrackingUnsupported,
    ReferenceAttitude,
    ReferenceRate,
    ReferenceAcceleration,
    Demand(usize),
    Feedback(usize),
    OverCapacity(usize),
}

impl core::fmt::Display for TickError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::StageLength => f.write_str("invalid staging buffer length"),
            Self::StoredMomentum => f.write_str("invalid stored momentum"),
            Self::TrackingRate => f.write_str("invalid tracking rate"),
            Self::Command => f.write_str("invalid torque command"),
            Self::OpenLoopCommand => f.write_str("invalid open-loop command"),
            Self::Request(i) => write!(f, "invalid request for wheel {i}"),
            Self::MomentumRange(i) => write!(f, "momentum out of range for wheel {i}"),
            Self::EnvelopeSpeed(i) => write!(f, "speed outside envelope for wheel {i}"),
            Self::Reaction => f.write_str("invalid reaction torque"),
            Self::FeedbackLength => f.write_str("invalid feedback buffer length"),
            Self::RequestedLength => f.write_str("invalid request buffer length"),
            Self::LimitedLength => f.write_str("invalid limited torque buffer length"),
            Self::ClipsLength => f.write_str("invalid clipping buffer length"),
            Self::TraceLength => f.write_str("invalid trace buffer length"),
            Self::DemandLength => f.write_str("invalid demand length"),
            Self::Elapsed => f.write_str("invalid elapsed time"),
            Self::Hold => f.write_str("invalid hold duration"),
            Self::EstimateAttitude => f.write_str("invalid attitude estimate"),
            Self::BodyRate => f.write_str("invalid body rate"),
            Self::TrackingUnsupported => f.write_str("tracking is unsupported"),
            Self::ReferenceAttitude => f.write_str("invalid reference attitude"),
            Self::ReferenceRate => f.write_str("invalid reference rate"),
            Self::ReferenceAcceleration => f.write_str("invalid reference acceleration"),
            Self::Demand(i) => write!(f, "invalid demand for wheel {i}"),
            Self::Feedback(i) => write!(f, "invalid feedback for wheel {i}"),
            Self::OverCapacity(i) => write!(f, "momentum capacity exceeded for wheel {i}"),
        }
    }
}

impl core::error::Error for TickError {}

// Borrow the field at the validation boundary. Keeping the predicate small
// allows callers to construct Prepared directly in the evaluation slot.
fn valid_attitude(q: &Quaternion) -> bool {
    UnitQuaternion::checked(*q).is_some()
}

/// Validated inputs and exclusive storage for a single evaluation.
#[derive(Debug)]
pub struct Prepared<'a> {
    stored: Vector3,
    sample: Preflight<'a>,
    estimate: &'a Estimate,
    demand: Demand<'a>,
}

impl<'a> Prepared<'a> {
    pub fn config(&self) -> &Config<'a> {
        self.sample.config
    }
    pub fn estimate(&self) -> &Estimate {
        self.estimate
    }
    pub fn demand(&self) -> Demand<'a> {
        self.demand
    }
    pub fn feedback(&self) -> &[f64] {
        self.sample.feedback
    }
    pub fn interval(&self) -> Interval {
        self.sample.interval
    }
    pub fn status(&self) -> Status {
        let hold_s = self.sample.interval.hold_s;
        if hold_s == 0.0 {
            Status::Terminal
        } else {
            Status::Commanded { hold_s }
        }
    }
    /// Consume this preparation after all fallible evaluation. Terminal
    /// samples never grant write access to the held command or its trace.
    pub fn into_command_storage(self) -> Option<Held<'a>> {
        match self.status() {
            Status::Terminal => None,
            Status::Commanded { .. } => Some(self.sample.held),
        }
    }
}

/// Check the entire sample without modifying any caller storage.
#[inline]
pub fn prepare<'a>(
    config: &'a Config<'a>,
    estimate: &'a Estimate,
    demand: Demand<'a>,
    feedback: &'a [f64],
    interval: Interval,
    held: Held<'a>,
) -> Result<Prepared<'a>, TickError> {
    let sample = preflight(config, feedback, interval, held)?;
    validate_motion(&estimate.attitude, &estimate.body_rate)?;
    let stored = sample.check(demand)?;
    Ok(Prepared {
        stored,
        sample,
        estimate,
        demand,
    })
}

/// Wheel sample with checked storage dimensions and interval. The caller
/// can validate motion before checking requests and rotor momentum.
#[derive(Debug)]
pub struct Preflight<'a> {
    config: &'a Config<'a>,
    feedback: &'a [f64],
    interval: Interval,
    held: Held<'a>,
}

/// Check shape and timing without reading feedback values or publishing a command.
#[inline]
pub fn preflight<'a>(
    config: &'a Config<'a>,
    feedback: &'a [f64],
    interval: Interval,
    held: Held<'a>,
) -> Result<Preflight<'a>, TickError> {
    use TickError as E;
    let spec = config.spec();
    let n = spec.vehicle.wheels.len();
    if feedback.len() != n {
        return Err(E::FeedbackLength);
    }
    if held.requested_nm.len() != n {
        return Err(E::RequestedLength);
    }
    if held.limited_nm.len() != n {
        return Err(E::LimitedLength);
    }
    if held.clips.len() != n {
        return Err(E::ClipsLength);
    }
    if held.trace.as_ref().is_some_and(|t| t.len() != n) {
        return Err(E::TraceLength);
    }
    if !interval.elapsed_s.is_finite() || interval.elapsed_s < 0.0 {
        return Err(E::Elapsed);
    }
    let t = spec.period_s;
    if !interval.hold_s.is_finite()
        || interval.hold_s < 0.0
        || interval.hold_s > t + (4e6 * f64::EPSILON) * t
    {
        return Err(E::Hold);
    }
    Ok(Preflight {
        config,
        feedback,
        interval,
        held,
    })
}

/// Validate attitude and body rate (rad/s) in the same order as [prepare].
#[inline]
pub fn validate_motion(attitude: &Quaternion, body_rate: &Vector3) -> Result<(), TickError> {
    use TickError as E;
    if !valid_attitude(attitude) {
        return Err(E::EstimateAttitude);
    }
    if !body_rate.0.into_iter().all(f64::is_finite) {
        return Err(E::BodyRate);
    }
    Ok(())
}

impl Preflight<'_> {
    #[inline]
    fn check(&self, demand: Demand<'_>) -> Result<Vector3, TickError> {
        use TickError as E;
        let spec = self.config.spec();
        let n = spec.vehicle.wheels.len();
        let feedback = self.feedback;
        match demand {
            Demand::Track(r) => {
                if spec.gains.is_none() {
                    return Err(E::TrackingUnsupported);
                }
                validate_reference(r)?;
            }
            Demand::OpenLoop(u) => {
                if n == 0 || u.len() != n {
                    return Err(E::DemandLength);
                }
                if let Some(i) = u.iter().position(|x| !x.is_finite()) {
                    return Err(E::Demand(i));
                }
            }
        }
        let mut stored = [0.; 3];
        for (i, (h, w)) in feedback.iter().zip(spec.vehicle.wheels).enumerate() {
            if !h.is_finite() {
                return Err(E::Feedback(i));
            }
            if h.abs() > w.capacity_nms {
                return Err(E::OverCapacity(i));
            }
            for (sum, axis) in stored.iter_mut().zip(w.axis_body.0) {
                *sum += axis * h;
            }
        }
        Ok(Vector3(stored))
    }
}

/// Check a typed tracking row without evaluating the control law.
#[inline]
pub fn validate_reference(r: &Reference) -> Result<(), TickError> {
    use TickError as E;
    if !valid_attitude(&r.attitude) {
        return Err(E::ReferenceAttitude);
    }
    if !r
        .rate_inertial_rad_s
        .vector()
        .0
        .into_iter()
        .all(f64::is_finite)
    {
        return Err(E::ReferenceRate);
    }
    if !r
        .acceleration_inertial_rad_s2
        .vector()
        .0
        .into_iter()
        .all(f64::is_finite)
    {
        return Err(E::ReferenceAcceleration);
    }
    Ok(())
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<ConfigError>();
    check::<TickError>();
};
