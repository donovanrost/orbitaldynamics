#![no_std]
#![forbid(unsafe_code)]
//! Checked Cartesian inputs for frame and orbit models.
//!
//! The caller supplies the origin, axes, epoch and direction of relative motion.
//! Use the canonical components for arithmetic and check the result again when
//! constructing a new input.
//!
//! ```
//! use orbital_foundation_neurri::{AngularVelocity, Displacement, Position, Velocity};
//!
//! let site = Position::from_km([6378., 0., 0.])?;
//! let lever = Displacement::from_m([2., 1., 3.])?;
//! let drift = Velocity::from_m_per_s([0., 1., 0.])?;
//! let spin = AngularVelocity::from_rad_per_s([0., 0., 0.03])?;
//! assert_eq!(lever.km(), [0.002, 0.001, 0.003]);
//! assert_eq!(drift.km_per_s(), [0., 0.001, 0.]);
//! # Ok::<(), orbital_foundation_neurri::Error>(())
//! ```
//!
//! # Conversion limits
//! Canonical km, km/s and rad/s inputs preserve every finite binary64 bit
//! pattern, including signed zeros and subnormals. Metres and metres per
//! second convert by a single correctly rounded division by 1000 (IEEE 754
//! round to nearest). This preserves signed zero and cannot overflow. Prior rounding
//! of the input can change the result compared with a literal in km or km/s.
//! To keep nonzero results normal, conversion rejects nonzero magnitudes
//! below `1000.0 * f64::MIN_POSITIVE`, even for exactly representable
//! subnormal quotients.
//!
//! # Type boundaries
//! ```
//! # use orbital_foundation_neurri::*;
//! # fn accept(_: Position) {}
//! accept(Position::from_km([0.; 3]).unwrap());
//! ```
//! ```compile_fail
//! # use orbital_foundation_neurri::*;
//! # fn accept(_: Position) {}
//! accept(Displacement::from_km([0.; 3]).unwrap());
//! ```
//! ```
//! # use orbital_foundation_neurri::*;
//! # fn accept(_: Displacement) {}
//! accept(Displacement::from_km([0.; 3]).unwrap());
//! ```
//! ```compile_fail
//! # use orbital_foundation_neurri::*;
//! # fn accept(_: Displacement) {}
//! accept(Position::from_km([0.; 3]).unwrap());
//! ```
//! ```
//! # use orbital_foundation_neurri::*;
//! # fn accept(_: Position) {}
//! accept(Position::from_km([0.; 3]).unwrap());
//! ```
//! ```compile_fail
//! # use orbital_foundation_neurri::*;
//! # fn accept(_: Position) {}
//! accept(Velocity::from_km_per_s([0.; 3]).unwrap());
//! ```
//! ```
//! # use orbital_foundation_neurri::*;
//! # fn accept(_: Velocity) {}
//! accept(Velocity::from_km_per_s([0.; 3]).unwrap());
//! ```
//! ```compile_fail
//! # use orbital_foundation_neurri::*;
//! # fn accept(_: Velocity) {}
//! accept(AngularVelocity::from_rad_per_s([0.; 3]).unwrap());
//! ```
//! ```
//! # use orbital_foundation_neurri::*;
//! # fn accept(_: Position) {}
//! accept(Position::from_km([0.; 3]).unwrap());
//! ```
//! ```compile_fail
//! # use orbital_foundation_neurri::*;
//! # fn accept(_: Position) {}
//! accept([0.; 3]);
//! ```
//! ```
//! # use orbital_foundation_neurri::*;
//! let point = Position::from_km([0.; 3]).unwrap();
//! ```
//! ```compile_fail
//! # use orbital_foundation_neurri::*;
//! let point = Position([0.; 3]);
//! ```
//! ```
//! # use orbital_foundation_neurri::*;
//! # let point = Position::from_km([0.; 3]).unwrap();
//! let components = point.km();
//! ```
//! ```compile_fail
//! # use orbital_foundation_neurri::*;
//! # let point = Position::from_km([0.; 3]).unwrap();
//! let components = point.0;
//! ```

/// First invalid component in array order, indexed from zero.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    /// The input is NaN or infinite.
    NonFinite { component: usize },
    /// A nonzero input is too small for conversion to a normal value.
    Underflow { component: usize },
}

#[inline]
const fn checked(mut values: [f64; 3], metres: bool) -> Result<[f64; 3], Error> {
    let mut component = 0;
    while component < values.len() {
        let x = values[component];
        if !x.is_finite() {
            return Err(Error::NonFinite { component });
        }
        if metres {
            if x != 0.0 && x.abs() < 1000.0 * f64::MIN_POSITIVE {
                return Err(Error::Underflow { component });
            }
            values[component] = x / 1000.0;
        }
        component += 1;
    }
    Ok(values)
}

/// A point relative to a specified origin.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Position([f64; 3]);

impl Position {
    /// Check components in km.
    /// Returns [`Error::NonFinite`] for NaN or infinity.
    #[inline]
    pub const fn from_km(values: [f64; 3]) -> Result<Self, Error> {
        match checked(values, false) {
            Ok(v) => Ok(Self(v)),
            Err(e) => Err(e),
        }
    }

    /// Check components in m.
    /// Returns [`Error::NonFinite`] for NaN or infinity and [`Error::Underflow`]
    /// for a nonzero magnitude below `1000.0 * f64::MIN_POSITIVE`.
    #[inline]
    pub const fn from_m(values: [f64; 3]) -> Result<Self, Error> {
        match checked(values, true) {
            Ok(v) => Ok(Self(v)),
            Err(e) => Err(e),
        }
    }

    /// Components in km.
    #[inline]
    pub const fn km(self) -> [f64; 3] {
        self.0
    }
}

/// A difference between two points.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Displacement([f64; 3]);

impl Displacement {
    /// Check components in km.
    /// Returns [`Error::NonFinite`] for NaN or infinity.
    #[inline]
    pub const fn from_km(values: [f64; 3]) -> Result<Self, Error> {
        match checked(values, false) {
            Ok(v) => Ok(Self(v)),
            Err(e) => Err(e),
        }
    }

    /// Check components in m.
    /// Returns [`Error::NonFinite`] for NaN or infinity and [`Error::Underflow`]
    /// for a nonzero magnitude below `1000.0 * f64::MIN_POSITIVE`.
    #[inline]
    pub const fn from_m(values: [f64; 3]) -> Result<Self, Error> {
        match checked(values, true) {
            Ok(v) => Ok(Self(v)),
            Err(e) => Err(e),
        }
    }

    /// Components in km.
    #[inline]
    pub const fn km(self) -> [f64; 3] {
        self.0
    }
}

/// Linear velocity.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Velocity([f64; 3]);

impl Velocity {
    /// Check components in km/s.
    /// Returns [`Error::NonFinite`] for NaN or infinity.
    #[inline]
    pub const fn from_km_per_s(values: [f64; 3]) -> Result<Self, Error> {
        match checked(values, false) {
            Ok(v) => Ok(Self(v)),
            Err(e) => Err(e),
        }
    }

    /// Check components in m/s.
    /// Returns [`Error::NonFinite`] for NaN or infinity and [`Error::Underflow`]
    /// for a nonzero magnitude below `1000.0 * f64::MIN_POSITIVE`.
    #[inline]
    pub const fn from_m_per_s(values: [f64; 3]) -> Result<Self, Error> {
        match checked(values, true) {
            Ok(v) => Ok(Self(v)),
            Err(e) => Err(e),
        }
    }

    /// Components in km/s.
    #[inline]
    pub const fn km_per_s(self) -> [f64; 3] {
        self.0
    }
}

/// Angular velocity.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct AngularVelocity([f64; 3]);

impl AngularVelocity {
    /// Check components in rad/s.
    /// Returns [`Error::NonFinite`] for NaN or infinity.
    #[inline]
    pub const fn from_rad_per_s(values: [f64; 3]) -> Result<Self, Error> {
        match checked(values, false) {
            Ok(v) => Ok(Self(v)),
            Err(e) => Err(e),
        }
    }

    /// Components in rad/s.
    #[inline]
    pub const fn rad_per_s(self) -> [f64; 3] {
        self.0
    }
}
