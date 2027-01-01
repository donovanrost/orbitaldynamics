//! Prepared tracking measurements in Cartesian km and km/s.
//! The caller supplies matched states, site geometry, time intervals and axes.
//! No ephemeris, time policy, propagation or estimator is implicit.
mod dual;
mod gnss;
mod media;
mod replay;
mod station;

pub use gnss::*;
pub use orbital_orientation::Kinematic;
pub use replay::*;
pub use station::*;

/// A Cartesian state or a row of derivatives in x,y,z,vx,vy,vz order.
pub type State = [f64; 6];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    InvalidCovariance,
    Malformed,
    MissingState,
    Overflow,
    Invalid(Invalid),
}

/// Dynamic exclusions apply only to the current trial state.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Invalid {
    CoincidentStation,
    BelowMask,
    LightTimeNotConverged,
    SingularAngles,
    RefractionBelowHorizon,
    TroposphereBelowHorizon,
}

fn finite(x: f64) -> Result<f64, Error> {
    if x.is_finite() {
        Ok(x)
    } else {
        Err(Error::Overflow)
    }
}
