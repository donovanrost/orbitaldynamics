//! Dated rigid transforms between right-handed Cartesian frames.
//!
//! A caller supplies resolved motion and immutable context identity. The
//! same binary64 operations serve a single edge and a precomposed path.
//! There is no clock, provider lookup, interpolation or allocation.
//!
//! ```
//! use ardatz::*;
//! use denbora::Tai;
//! use neurri::{AngularVelocity, Position, Velocity};
//! use orbital_foundation_rotation::{Quaternion, UnitQuaternion};
//!
//! let stamp = Stamp { epoch: Tai::new(0, 1).unwrap(), context: Context(17) };
//! let fixed = Frame(EarthCentre, Itrf);
//! let space = Frame(EarthCentre, Gcrf);
//! let origin = State {
//!     position: Position::from_km([0.; 3])?,
//!     velocity: Velocity::from_km_per_s([0.; 3])?,
//! };
//! // Synthetic aligned axes at this instant, rotating about +z.
//! let edge = Transform::new(fixed, space, stamp, Motion {
//!     attitude: UnitQuaternion::checked(Quaternion([1., 0., 0., 0.])).unwrap(),
//!     target_rate: AngularVelocity::from_rad_per_s([0., 0., -0.00007])?,
//!     origin,
//! });
//! let site = State { position: Position::from_km([6378., 0., 0.])?, ..origin };
//! let sample = edge.state(At { frame: fixed, stamp, value: site })?;
//! assert_eq!(sample.frame, space);
//! assert!(sample.value.velocity.km_per_s()[1] > 0.44);
//! let offset = neurri::Displacement::from_m([0., 1., 0.])?;
//! edge.displacement(At { frame: fixed, stamp, value: offset })?;
//! edge.point(At { frame: fixed, stamp, value: site.position })?;
//! edge.then(edge.inverse()?)?;
//! # Ok::<(), ardatz::Error>(())
//! ```
//!
//! A destination state cannot enter the forward edge again.
//! ```compile_fail
//! use ardatz::*;
//! type Fixed = Frame<EarthCentre, Itrf>;
//! type Space = Frame<EarthCentre, Gcrf>;
//! fn reversed(edge: Transform<Fixed, Space>, output: At<Space, State>) {
//!     edge.state(output);
//! }
//! ```
//! A point includes an origin and cannot stand in for a displacement.
//! ```compile_fail
//! use ardatz::*;
//! type Fixed = Frame<EarthCentre, Itrf>;
//! fn offset(edge: Transform<Fixed, Fixed>, point: At<Fixed, neurri::Position>) {
//!     edge.displacement(point);
//! }
//! ```
//! Adjacent edges must agree on the intermediate frame.
//! ```compile_fail
//! use ardatz::*;
//! type Site = Frame<Station, Itrf>;
//! type Fixed = Frame<EarthCentre, Itrf>;
//! type Space = Frame<EarthCentre, Gcrf>;
//! fn reversed(first: Transform<Site, Fixed>, last: Transform<Fixed, Space>) {
//!     last.then(first);
//! }
//! ```
//! An axis family cannot occupy the origin slot.
//! ```compile_fail
//! use ardatz::*;
//! let frame = Frame(Itrf, Gcrf);
//! ```
#![no_std]
#![forbid(unsafe_code)]

use denbora::Tai;
use neurri::{AngularVelocity, Displacement, Position, Velocity};
use orbital_foundation_rotation::{UnitQuaternion, Vector3};

/// Equality must distinguish instances within a context.
pub trait Origin: Copy + Eq {}
/// Equality must distinguish axis sets within a context.
pub trait Axes: Copy + Eq {}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct EarthCentre;
impl Origin for EarthCentre {}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Station(pub u64);
impl Origin for Station {}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Gcrf;
impl Axes for Gcrf {}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Itrf;
impl Axes for Itrf {}

/// Origin and axes, in that order.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Frame<O: Origin, A: Axes>(pub O, pub A);

/// Caller-assigned key unique to one complete immutable context revision.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Context(pub u64);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Stamp {
    pub epoch: Tai,
    pub context: Context,
}

/// A caller's declaration of where and when a value applies.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct At<F, T> {
    pub frame: F,
    pub stamp: Stamp,
    pub value: T,
}

/// A point and its coordinate derivative in the same frame.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct State {
    pub position: Position,
    pub velocity: Velocity,
}

/// For q = R r, return q + p and R v − ω × q + u.
/// The cross product excludes p because u already transports the origin.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Motion {
    /// R maps source components to target components (+90° about z maps x to y).
    pub attitude: UnitQuaternion,
    /// ω is target relative to source, expressed in target axes.
    /// For increasing z angle use negative z rate. For body to inertial,
    /// negate the body's spatial spin expressed in inertial axes.
    pub target_rate: AngularVelocity,
    /// Source origin (p, u) in the target frame.
    pub origin: State,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    Origin,
    Axes,
    Epoch,
    Context,
    /// The product exceeds the rotation library's squared norm tolerance.
    Rotation,
    Quantity(neurri::Error),
}

impl From<neurri::Error> for Error {
    fn from(error: neurri::Error) -> Self {
        Self::Quantity(error)
    }
}

impl Stamp {
    fn check(self, other: Self) -> Result<(), Error> {
        if self.epoch != other.epoch {
            Err(Error::Epoch)
        } else if self.context != other.context {
            Err(Error::Context)
        } else {
            Ok(())
        }
    }
}

impl<O: Origin, A: Axes> Frame<O, A> {
    fn check(self, other: Self) -> Result<(), Error> {
        if self.0 != other.0 {
            Err(Error::Origin)
        } else if self.1 != other.1 {
            Err(Error::Axes)
        } else {
            Ok(())
        }
    }
}

impl Motion {
    #[inline]
    fn translated(&self, q: Vector3) -> Result<Position, neurri::Error> {
        Position::from_km((q + Vector3(self.origin.position.km())).0)
    }

    #[inline]
    fn transport(&self, state: State) -> Result<State, Error> {
        let q = self.attitude.rotate(Vector3(state.position.km()));
        let v = self.attitude.rotate(Vector3(state.velocity.km_per_s()));
        let spin = Vector3(self.target_rate.rad_per_s()).cross(q);
        Ok(State {
            position: self.translated(q)?,
            velocity: Velocity::from_km_per_s(
                (v - spin + Vector3(self.origin.velocity.km_per_s())).0,
            )?,
        })
    }
}

/// A directed edge at one exact instant. Apply the left edge first in [Self::then].
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Transform<S, D> {
    from: S,
    to: D,
    stamp: Stamp,
    motion: Motion,
}

type TransformResult<S, D> = Result<Transform<S, D>, Error>;

impl<O: Origin, A: Axes, P: Origin, B: Axes> Transform<Frame<O, A>, Frame<P, B>> {
    /// Quantities and rotation are already checked. The caller establishes
    /// physical consistency, including motion for coincident endpoints.
    pub const fn new(from: Frame<O, A>, to: Frame<P, B>, stamp: Stamp, motion: Motion) -> Self {
        Self {
            from,
            to,
            stamp,
            motion,
        }
    }

    /// Check a supplied edge against both requested endpoints and date.
    pub fn bind(self, from: Frame<O, A>, to: Frame<P, B>, stamp: Stamp) -> Result<Self, Error> {
        self.from.check(from)?;
        self.to.check(to)?;
        self.stamp.check(stamp)?;
        Ok(self)
    }

    #[inline]
    fn map<T>(
        &self,
        input: At<Frame<O, A>, T>,
        apply: impl FnOnce(&Motion, T) -> Result<T, Error>,
    ) -> Result<At<Frame<P, B>, T>, Error> {
        self.from.check(input.frame)?;
        self.stamp.check(input.stamp)?;
        Ok(At {
            frame: self.to,
            stamp: self.stamp,
            value: apply(&self.motion, input.value)?,
        })
    }

    /// Rotate and translate a point.
    pub fn point(
        &self,
        input: At<Frame<O, A>, Position>,
    ) -> Result<At<Frame<P, B>, Position>, Error> {
        self.map(input, |m, p| {
            Ok(m.translated(m.attitude.rotate(Vector3(p.km())))?)
        })
    }

    /// Rotate an offset without translating it.
    pub fn displacement(
        &self,
        input: At<Frame<O, A>, Displacement>,
    ) -> Result<At<Frame<P, B>, Displacement>, Error> {
        self.map(input, |m, d| {
            Ok(Displacement::from_km(m.attitude.rotate(Vector3(d.km())).0)?)
        })
    }

    /// Transport the point and its coordinate derivative together.
    pub fn state(&self, input: At<Frame<O, A>, State>) -> Result<At<Frame<P, B>, State>, Error> {
        self.map(input, Motion::transport)
    }

    /// Compose in application order. Recheck the Hamilton product without normalizing.
    pub fn then<Q: Origin, C: Axes>(
        &self,
        next: Transform<Frame<P, B>, Frame<Q, C>>,
    ) -> TransformResult<Frame<O, A>, Frame<Q, C>> {
        self.to.check(next.from)?;
        self.stamp.check(next.stamp)?;
        let a = &self.motion;
        let b = &next.motion;
        let product = b.attitude.quaternion().product(a.attitude.quaternion());
        let attitude = UnitQuaternion::checked(product).ok_or(Error::Rotation)?;
        let rate = Vector3(b.target_rate.rad_per_s())
            + b.attitude.rotate(Vector3(a.target_rate.rad_per_s()));
        let motion = Motion {
            attitude,
            target_rate: AngularVelocity::from_rad_per_s(rate.0)?,
            origin: b.transport(a.origin)?,
        };
        Ok(Transform::new(self.from, next.to, self.stamp, motion))
    }

    /// Reverse direction at the same stamp using the conjugate rotation.
    pub fn inverse(&self) -> TransformResult<Frame<P, B>, Frame<O, A>> {
        let m = &self.motion;
        let attitude = m.attitude.conjugate();
        let back = |v| attitude.rotate(v).scale(-1.);
        let p = Vector3(m.origin.position.km());
        let u = Vector3(m.origin.velocity.km_per_s());
        let rate = Vector3(m.target_rate.rad_per_s());
        let motion = Motion {
            attitude,
            target_rate: AngularVelocity::from_rad_per_s(back(rate).0)?,
            origin: State {
                position: Position::from_km(back(p).0)?,
                velocity: Velocity::from_km_per_s(back(u + rate.cross(p)).0)?,
            },
        };
        Ok(Transform::new(self.to, self.from, self.stamp, motion))
    }
}
