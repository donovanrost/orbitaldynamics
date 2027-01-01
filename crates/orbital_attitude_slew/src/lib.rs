#![forbid(unsafe_code)]
//! Host fixed-axis motion with closed inertial angular constraints.
//! Epochs use seconds from one caller-specified origin. Quaternions are
//! active scalar-first Hamilton body-to-inertial rotations. Angular units
//! are degrees, degrees/s and degrees/s² except for [Transition::reference_at],
//! which produces a radian reference for control. [Endpoint] and [Phase]
//! still expose unwrapped degree vectors for sizing and phase emission.
//! Indices start at zero.
mod clearance;
mod motion;
mod rotation;
mod search;
mod vehicle;
pub use clearance::*;
pub use motion::*;
pub use orbital_foundation_rotation::{Quaternion, UnitQuaternion as Q, Vector3 as V};
pub use rotation::attitude_for;
use rotation::*;
pub use search::*;
use std::f64::consts::PI;
pub use vehicle::*;
const RAD: f64 = PI / 180.;
const X: V = V([1., 0., 0.]);
const Y: V = V([0., 1., 0.]);
const Z: V = V([0., 0., 1.]);

#[derive(Clone, Copy, Debug)]
pub struct Caps {
    pub rate: f64,
    pub accel: f64,
}
impl Caps {
    fn valid(self) -> bool {
        self.rate.is_finite() && self.rate > 0. && self.accel.is_finite() && self.accel > 0.
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Error {
    InvalidLimits,
    WheelCount,
    Hardware(orbital_attitude_vehicle::Error),
    UnsupportedCurve(usize),
    InvalidDirection,
    InvalidCone,
    Inertia,
    RollReferenceSingular,
    Arithmetic,
    TerminalRate,
    EndpointRateWithWheels,
    EndpointRate,
    /// First wheel with no positive usable margin about the null bias.
    NullBias(usize),
    Capacity,
    Envelope,
    InsufficientTime {
        required_s: f64,
    },
    EndpointInCone(Block),
    BrakeOrRamp(Block),
    Unavailable {
        cone: usize,
    },
    Unresolved {
        cone: usize,
        arc: usize,
    },
    SearchExhausted {
        block: Block,
        tried: usize,
    },
    NoDetourWithinWindow {
        block: Block,
        fastest_s: f64,
    },
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidLimits => f.write_str("invalid slew limits"),
            Self::WheelCount => f.write_str("invalid wheel count"),
            Self::Hardware(_) => f.write_str("invalid slew hardware"),
            Self::UnsupportedCurve(i) => write!(f, "unsupported torque curve for wheel {i}"),
            Self::InvalidDirection => f.write_str("invalid direction"),
            Self::InvalidCone => f.write_str("invalid exclusion cone"),
            Self::Inertia => f.write_str("invalid inertia tensor"),
            Self::RollReferenceSingular => f.write_str("singular roll reference"),
            Self::Arithmetic => f.write_str("slew arithmetic failed"),
            Self::TerminalRate => f.write_str("invalid terminal rate"),
            Self::EndpointRateWithWheels => f.write_str("endpoint rate unsupported with wheels"),
            Self::EndpointRate => f.write_str("invalid endpoint rate"),
            Self::NullBias(i) => write!(f, "invalid null bias for wheel {i}"),
            Self::Capacity => f.write_str("wheel capacity exceeded"),
            Self::Envelope => f.write_str("wheel envelope exceeded"),
            Self::InsufficientTime { required_s } => write!(f, "slew requires {required_s} s"),
            Self::EndpointInCone(block) => write!(
                f,
                "endpoint in exclusion cone {} on arc {}",
                block.cone, block.arc
            ),
            Self::BrakeOrRamp(block) => write!(
                f,
                "brake or ramp blocked at cone {} on arc {}",
                block.cone, block.arc
            ),
            Self::Unavailable { cone } => write!(f, "cone {cone} unavailable"),
            Self::Unresolved { cone, arc } => write!(f, "unresolved cone {cone} on arc {arc}"),
            Self::SearchExhausted { block, tried } => write!(
                f,
                "search exhausted after {tried} attempts at cone {} on arc {}",
                block.cone, block.arc
            ),
            Self::NoDetourWithinWindow { block, fastest_s } => write!(
                f,
                "fastest detour requires {fastest_s} s at cone {} on arc {}",
                block.cone, block.arc
            ),
        }
    }
}

impl core::error::Error for Error {
    fn source(&self) -> Option<&(dyn core::error::Error + 'static)> {
        match self {
            Self::Hardware(cause) => Some(cause),
            Self::InvalidLimits
            | Self::WheelCount
            | Self::UnsupportedCurve(..)
            | Self::InvalidDirection
            | Self::InvalidCone
            | Self::Inertia
            | Self::RollReferenceSingular
            | Self::Arithmetic
            | Self::TerminalRate
            | Self::EndpointRateWithWheels
            | Self::EndpointRate
            | Self::NullBias(..)
            | Self::Capacity
            | Self::Envelope
            | Self::InsufficientTime { .. }
            | Self::EndpointInCone(..)
            | Self::BrakeOrRamp(..)
            | Self::Unavailable { .. }
            | Self::Unresolved { .. }
            | Self::SearchExhausted { .. }
            | Self::NoDetourWithinWindow { .. } => None,
        }
    }
}

#[derive(Debug)]
pub struct Plan {
    pub transition: Transition,
    pub clearance: Clearance,
    pub fixed_required_s: f64,
    pub obstruction: Option<Block>,
    pub search: Option<Search>,
}
// An uncertain stage must not mask a later proven violation or failed
// search. Across stages missing data takes precedence over a narrow margin.
fn stage(
    c: Clearance,
    pending: &mut Option<Error>,
    blocked: fn(Block) -> Error,
) -> Result<Vec<f64>, Error> {
    match c {
        Clearance::Clear { margins_deg, .. } => return Ok(margins_deg),
        Clearance::Unsafe(b) => return Err(blocked(b)),
        Clearance::Unavailable { cone } => *pending = Some(Error::Unavailable { cone }),
        Clearance::Unresolved { cone, arc } => {
            pending.get_or_insert(Error::Unresolved { cone, arc });
        }
    }
    Ok(Vec::new())
}

/// Check immutable endpoints and rate changes before attempting a detour.
/// The search budget covers 16 one-via and 24 two-via routes, not every
/// possible path. The limiting index addresses the caller's cone slice.
pub fn plan(
    vehicle: &Vehicle,
    a: Endpoint,
    b: Endpoint,
    hold: Hold,
    cones: &[Cone],
) -> Result<Plan, Error> {
    if cones
        .iter()
        .enumerate()
        .any(|(i, c)| cones[..i].iter().any(|x| x.id == c.id))
    {
        return Err(Error::InvalidCone);
    }
    vehicle.bind(a, b, |wheels, momentum| {
        let t = vehicle::direct_bound(vehicle, a, b, hold, &wheels, momentum)?;
        clear_path(vehicle, a, b, hold, cones, t, wheels)
    })
}

fn clear_path(
    vehicle: &Vehicle,
    a: Endpoint,
    b: Endpoint,
    hold: Hold,
    cones: &[Cone],
    mut t: Transition,
    wheels: Wheels,
) -> Result<Plan, Error> {
    let fixed_required_s = t.required_s;
    let mut pending = None;
    let mut ms = stage(
        clearance(
            &[Arc::new(a.attitude, V::ZERO), Arc::new(b.attitude, V::ZERO)],
            cones,
            false,
        ),
        &mut pending,
        Error::EndpointInCone,
    )?;
    let ends: Vec<_> = t
        .phases
        .iter()
        .filter(|p| matches!(p.kind, Kind::Brake | Kind::Ramp) && p.end_s > p.start_s)
        .map(|p| {
            let dt = p.end_s - p.start_s;
            Arc::new(
                normalized(p.q.quaternion()),
                (p.rate + p.acceleration.scale(dt / 2.)).scale(dt),
            )
        })
        .collect();
    let merge = |ms: &mut [f64], other: Vec<f64>| {
        for (x, y) in ms.iter_mut().zip(other) {
            *x = x.min(y)
        }
    };
    merge(
        &mut ms,
        stage(
            clearance(&ends, cones, false),
            &mut pending,
            Error::BrakeOrRamp,
        )?,
    );
    let front = hold == Hold::Terminal;
    let i = if front { 1 } else { 2 };
    let acc = t.phases[i];
    let stop = t.phases[i + 2].end_s;
    let dt = stop - acc.start_s;
    let ta = acc.end_s - acc.start_s;
    let arc = Arc::new(
        normalized(acc.q.quaternion()),
        acc.acceleration.scale(ta * (dt - ta)),
    );
    let result = clearance(&[arc], cones, false);
    let mut obstruction = None;
    let mut stats = None;
    if let Clearance::Unsafe(block) = result {
        let mut order: Vec<_> = (0..cones.len()).collect();
        order[..=block.cone].rotate_right(1);
        let ordered: Vec<_> = order.iter().map(|&i| cones[i].clone()).collect();
        let target = normalized(t.phases[i + 3].q.quaternion());
        let mut s = search(
            arc,
            target,
            Block { cone: 0, ..block },
            dt + (t.available_s - t.required_s).max(0.),
            &ordered,
            vehicle.caps,
            wheels,
        )?;
        let Some(best) = &mut s.best else {
            return Err(match s.fastest {
                Some(fastest_s) if !s.fits => Error::NoDetourWithinWindow { block, fastest_s },
                _ => Error::SearchExhausted {
                    block,
                    tried: s.tried,
                },
            });
        };
        best.margins_deg[..=block.cone].rotate_left(1);
        s.blocker = s.blocker.map(|i| order[i]);
        merge(&mut ms, best.margins_deg.clone());
        let extra = best.duration_s - dt;
        let mut start = if front {
            acc.start_s
        } else {
            stop - best.duration_s
        };
        let mut commands = Vec::with_capacity(3 * best.legs.len());
        for (index, leg) in best.legs.iter().enumerate() {
            commands.extend(leg.commands(&mut start, index))
        }
        if front {
            for p in &mut t.phases[i + 3..] {
                p.start_s += extra;
                if p.kind != Kind::Hold {
                    p.end_s += extra
                }
            }
        } else {
            t.phases[1].end_s -= extra
        }
        t.phases.splice(i..i + 3, commands);
        t.required_s += extra;
        t.slew_s += extra;
        t.angle_deg =
            t.angle_deg - arc.degrees + best.legs.iter().map(|l| l.arc.degrees).sum::<f64>();
        t.peak_deg_s = t
            .phases
            .iter()
            .map(|p| norm(p.rate))
            .fold(norm(b.rate_inertial_deg_s), f64::max);
        obstruction = Some(block);
        stats = Some(s);
    } else {
        merge(&mut ms, stage(result, &mut pending, Error::BrakeOrRamp)?)
    }
    if let Some(reason) = pending {
        return Err(reason);
    }
    Ok(Plan {
        transition: t,
        clearance: clear(ms),
        fixed_required_s,
        obstruction,
        search: stats,
    })
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};
