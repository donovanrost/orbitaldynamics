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

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidCovariance => f.write_str("invalid measurement covariance"),
            Self::Malformed => f.write_str("malformed measurement"),
            Self::MissingState => f.write_str("missing measurement state"),
            Self::Overflow => f.write_str("measurement arithmetic overflow"),
            Self::Invalid(_) => f.write_str("invalid measurement geometry"),
        }
    }
}

impl core::error::Error for Error {
    fn source(&self) -> Option<&(dyn core::error::Error + 'static)> {
        match self {
            Self::Invalid(cause) => Some(cause),
            Self::InvalidCovariance | Self::Malformed | Self::MissingState | Self::Overflow => None,
        }
    }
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

impl core::fmt::Display for Invalid {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::CoincidentStation => f.write_str("station and spacecraft coincide"),
            Self::BelowMask => f.write_str("below elevation mask"),
            Self::LightTimeNotConverged => f.write_str("light time did not converge"),
            Self::SingularAngles => f.write_str("singular measurement angles"),
            Self::RefractionBelowHorizon => f.write_str("refraction below horizon"),
            Self::TroposphereBelowHorizon => f.write_str("troposphere below horizon"),
        }
    }
}

impl core::error::Error for Invalid {}

fn finite(x: f64) -> Result<f64, Error> {
    if x.is_finite() {
        Ok(x)
    } else {
        Err(Error::Overflow)
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
    check::<Invalid>();
};
