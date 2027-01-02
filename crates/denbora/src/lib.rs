//! Denbora represents resolved TAI labels and signed elapsed time.
//!
//! The origin is 2000-01-01 12:00:00 TAI. J2000.0 is noon TT, 32.184 s earlier.
//! Elapsed TAI and TT seconds agree because their offset is constant. These
//! intervals do not model TCG, TCB, TDB or spacecraft proper time. Callers
//! supply resolved labels and retain their realization and context identity.
//! Civil resolution, GPS and clock correlation are separate concerns.
//!
//! ```
//! use denbora::{Tai, Interval, Error};
//! let start = Tai::new(536_500_800, 1)?;
//! let stop = start.checked_add(Interval::from_seconds(600)?)?;
//! let seconds = stop.since(start).seconds()?;
//! assert_eq!(seconds, 600.0);
//! assert_eq!(stop.parts(), (536_501_400, 1));
//! # Ok::<(), Error>(())
//! ```
//!
//! Keep the requested stop for dating results. Callers using other arithmetic
//! can consume the same exact difference via [Interval::parts] or
//! [Interval::femtoseconds]. No derivatives or enclosures are implied.
#![no_std]
#![forbid(unsafe_code)]

use core::fmt;

const FS: i128 = 1_000_000_000_000_000;
const LIMIT: i128 = 1 << 52;

const fn parts(total: i128) -> (i64, i64) {
    (total.div_euclid(FS) as i64, total.rem_euclid(FS) as i64)
}

/// A rejected label, arithmetic operation or projection.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    /// The supplied fraction was outside [0, 10¹⁵).
    Parts,
    /// The exact result exceeds the type's range.
    Range,
    /// Binary64 seconds cannot recover this interval to the femtosecond.
    Precision,
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Self::Parts => "invalid femtosecond fraction",
            Self::Range => "time outside supported range",
            Self::Precision => "solver seconds lose femtosecond precision",
        })
    }
}

impl core::error::Error for Error {}

macro_rules! coordinate {
    ($(#[$meta:meta])* $name:ident) => {
        $(#[$meta])*
        #[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
        pub struct $name(i128);

        impl $name {
            /// Earliest label.
            pub const MIN: Self = Self(-LIMIT * FS);
            /// Latest label, including the final fractional second.
            pub const MAX: Self = Self((LIMIT + 1) * FS - 1);

            /// Validate floor seconds and a fraction in [0, 10¹⁵).
            pub const fn new(seconds: i64, femtoseconds: i64) -> Result<Self, Error> {
                if femtoseconds < 0 || femtoseconds >= FS as i64 {
                    return Err(Error::Parts);
                }
                Self::from_femtoseconds(seconds as i128 * FS + femtoseconds as i128)
            }

            /// Construct from signed femtoseconds since noon on 2000-01-01 in this scale.
            pub const fn from_femtoseconds(total: i128) -> Result<Self, Error> {
                if total < Self::MIN.0 || total > Self::MAX.0 {
                    Err(Error::Range)
                } else {
                    Ok(Self(total))
                }
            }

            /// Floor seconds and nonnegative femtosecond fraction.
            #[must_use]
            pub const fn parts(self) -> (i64, i64) {
                parts(self.0)
            }

            /// Signed femtoseconds since this scale’s origin.
            #[must_use]
            pub const fn femtoseconds(self) -> i128 {
                self.0
            }

            /// Exact signed difference, including when this label precedes the start.
            #[must_use]
            pub const fn since(self, start: Self) -> Interval {
                Interval(self.0 - start.0)
            }

            /// Shift in either direction, rejecting results outside the label range.
            pub const fn checked_add(self, delta: Interval) -> Result<Self, Error> {
                Self::from_femtoseconds(self.0 + delta.0)
            }
        }
    };
}

coordinate! {
    /// A TAI instant with floor seconds in −2⁵²..=2⁵² and any canonical fraction.
    ///
    /// ```compile_fail
    /// use denbora::Tai;
    /// let unchecked = Tai(0);
    /// ```
    /// ```compile_fail
    /// use denbora::Tai;
    /// let sum = Tai::MIN + Tai::MAX;
    /// ```
    /// ```compile_fail
    /// use denbora::Tai;
    /// let absolute = Tai::MAX as f64;
    /// ```
    /// ```compile_fail
    /// use denbora::{Tai, Interval};
    /// let stop = Tai::MIN + Interval::ZERO;
    /// ```
    Tai
}

/// Signed elapsed TAI time bounded by the largest difference of two labels.
/// Magnitudes are below 2¹⁰⁴ fs, so sums and differences fit i128 before
/// checking the narrower domain bounds.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Interval(i128);

impl Interval {
    /// No elapsed time.
    pub const ZERO: Self = Self(0);
    /// Largest forward span.
    pub const MAX: Self = Tai::MAX.since(Tai::MIN);
    /// Largest backward span.
    pub const MIN: Self = Self(-Self::MAX.0);

    /// Construct from whole signed seconds.
    pub const fn from_seconds(seconds: i64) -> Result<Self, Error> {
        Self::from_femtoseconds(seconds as i128 * FS)
    }

    /// Construct from signed femtoseconds.
    pub const fn from_femtoseconds(total: i128) -> Result<Self, Error> {
        if total < Self::MIN.0 || total > Self::MAX.0 {
            Err(Error::Range)
        } else {
            Ok(Self(total))
        }
    }

    /// Exact signed femtoseconds.
    #[must_use]
    pub const fn femtoseconds(self) -> i128 {
        self.0
    }

    /// Floor seconds and nonnegative fraction, even for negative intervals.
    #[must_use]
    pub const fn parts(self) -> (i64, i64) {
        parts(self.0)
    }

    /// Sum two intervals within the supported range.
    pub const fn checked_add(self, other: Self) -> Result<Self, Error> {
        Self::from_femtoseconds(self.0 + other.0)
    }

    /// Subtract another interval within the supported range.
    pub const fn checked_sub(self, other: Self) -> Result<Self, Error> {
        Self::from_femtoseconds(self.0 - other.0)
    }

    /// Nearest binary64 seconds (ties to even), or [Error::Precision] if
    /// rounding the exact value back to femtoseconds (ties away from zero)
    /// would change this interval.
    ///
    /// Do not reconstruct the stop with trajectory's floating-point shift.
    /// For example, 8.900000000000007 seconds recovers 8900000000000007 fs
    /// here, but rounding the fractional product in binary64 first gives
    /// 8900000000000008 fs. The same discrepancy occurs with reversed signs.
    pub fn seconds(self) -> Result<f64, Error> {
        let n = self.0.unsigned_abs();
        // Both operands are exact and the spacing below 8 s is < 1 fs.
        if n < 8 * FS as u128 {
            return Ok(self.0 as i64 as f64 / FS as f64);
        }
        // Common whole-second requests within the machine-word fast path
        // have at most 18446 seconds, exactly representable in binary64.
        if let Ok(ticks) = u64::try_from(n)
            && ticks.is_multiple_of(FS as u64)
        {
            let whole = (ticks / FS as u64) as f64;
            return Ok(if self.0 < 0 { -whole } else { whole });
        }
        let value = project(n)?;
        Ok(if self.0 < 0 { -value } else { value })
    }
}

impl core::ops::Neg for Interval {
    type Output = Self;

    fn neg(self) -> Self {
        Self(-self.0)
    }
}

// For magnitudes >= 8 seconds, work in units of one binary64 ulp.
// Avoid rounding the integer count before division.
fn project(n: u128) -> Result<f64, Error> {
    let unit = FS as u128;
    let mut exponent = unit.leading_zeros() - n.leading_zeros();
    if n < unit << exponent {
        exponent -= 1;
    }
    // At 2^53 seconds the only recoverable value in range is 2^53 itself.
    if exponent == 53 {
        return if n == unit << 53 {
            Ok((1_u64 << 53) as f64)
        } else {
            Err(Error::Precision)
        };
    }

    // scaled / unit lies in [2^52, 2^53), so scaled fits in 103 bits.
    let scale = 1_u128 << (52 - exponent);
    let scaled = n * scale;
    let lower = scaled / unit;
    let rem = scaled % unit;
    let up = rem > unit / 2 || (rem == unit / 2 && lower & 1 != 0);
    // The residual is measured in 1/scale fs. Exactly half a fs below
    // n rounds back to n, whereas half a fs above it rounds to n + 1.
    let lost = if up {
        2 * (unit - rem) >= scale
    } else {
        2 * rem > scale
    };
    if lost {
        return Err(Error::Precision);
    }

    // Include the implicit leading bit in the addition so a significand
    // carry advances the exponent automatically.
    let significand = lower as u64 + u64::from(up);
    Ok(f64::from_bits(
        ((exponent as u64 + 1022) << 52) + significand,
    ))
}

#[cfg(test)]
mod tests;
