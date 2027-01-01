#![no_std]
#![forbid(unsafe_code)]
//! Directional wheel limits at zero total momentum. The caller supplies the
//! allocation fan and wheel rows already transformed by the body inertia.
//! Storage is borrowed. Neither validation nor evaluation allocates.

pub mod envelope;
mod prepare;
pub use prepare::{prepare_into, Buffers, Policy};

use orbital_foundation_rotation::Vector3;

/// In wheel order, with usable momentum L, null bias b and d = 180/pi.
/// Supply `d*(L+b)`, `d*(L-b)` and `(d*motor)*(1-torque_headroom)`.
/// Keep this grouping for identical binary64 results.
#[derive(Clone, Copy, Debug)]
pub struct Caps {
    pub plus: f64,
    pub minus: f64,
    pub motor: f64,
}

/// Index a block of wheel rows or a contiguous range of planar facets.
#[derive(Clone, Copy, Debug)]
pub enum Region {
    Leaf(usize),
    Planar { start: usize, end: usize },
}

/// Gauges and rows are in the same body frame. Preserve construction order.
#[derive(Clone, Copy, Debug)]
pub struct Facet {
    pub gauge: Vector3,
    pub region: Region,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    InvalidModel,
    LengthMismatch,
    Arithmetic,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidModel => f.write_str("invalid agility model"),
            Self::LengthMismatch => f.write_str("input lengths differ"),
            Self::Arithmetic => f.write_str("agility arithmetic overflow"),
        }
    }
}

impl core::error::Error for Error {}

/// Bindings are one-based wheel numbers, or zero for a declared limit.
/// The leaf index is zero-based.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct AxisLimits {
    pub rate: f64,
    pub accel: f64,
    pub rate_binding: usize,
    pub accel_binding: usize,
    pub leaf: usize,
}

/// Validated wheel tables. The first largest absolute gauge projection
/// selects a region at each level. Both limits use its momentum allocation.
pub struct Prepared<'a> {
    caps: &'a [Caps],
    rows: &'a [Vector3],
    fan: &'a [Facet],
    planar: &'a [Facet],
}

fn finite(x: f64) -> Result<f64, Error> {
    if x.is_finite() {
        Ok(x)
    } else {
        Err(Error::Arithmetic)
    }
}

fn select(fan: &[Facet], axis: Vector3) -> Result<Region, Error> {
    let mut best = -1.0;
    let mut winner = Region::Leaf(0);
    for facet in fan {
        let score = finite(facet.gauge.dot(axis))?.abs();
        if score > best {
            best = score;
            winner = facet.region;
        }
    }
    Ok(winner)
}

impl<'a> Prepared<'a> {
    /// Each leaf occupies exactly caps.len() consecutive rows. For a
    /// fixed allocation supply one leaf and empty fan and planar slices.
    pub fn new(
        caps: &'a [Caps],
        rows: &'a [Vector3],
        fan: &'a [Facet],
        planar: &'a [Facet],
    ) -> Result<Self, Error> {
        let valid = |v: &Vector3| v.0.iter().all(|x| x.is_finite());
        if caps.is_empty()
            || rows.is_empty()
            || !rows.len().is_multiple_of(caps.len())
            || !rows.iter().all(valid)
            || caps.iter().any(|c| {
                !c.plus.is_finite()
                    || !c.minus.is_finite()
                    || !c.motor.is_finite()
                    || c.plus <= 0.0
                    || c.minus <= 0.0
                    || c.motor < 0.0
            })
        {
            return Err(Error::InvalidModel);
        }
        let count = rows.len() / caps.len();
        let leaf = |f: &Facet| valid(&f.gauge) && matches!(f.region, Region::Leaf(i) if i < count);
        if (fan.is_empty() && (count != 1 || !planar.is_empty()))
            || !planar.iter().all(leaf)
            || !fan.iter().all(|f| match f.region {
                Region::Leaf(_) => leaf(f),
                Region::Planar { start, end } => {
                    valid(&f.gauge) && start < end && end <= planar.len()
                }
            })
        {
            return Err(Error::InvalidModel);
        }
        Ok(Self {
            caps,
            rows,
            fan,
            planar,
        })
    }

    /// Input is a body direction, used verbatim. Rate and acceleration are
    /// in degrees/s and degrees/s². Strict comparisons preserve exact ties.
    pub fn limits(&self, axis: Vector3, rate: f64, accel: f64) -> Result<AxisLimits, Error> {
        let region = match select(self.fan, axis)? {
            Region::Planar { start, end } => select(
                self.planar.get(start..end).ok_or(Error::InvalidModel)?,
                axis,
            )?,
            leaf => leaf,
        };
        let Region::Leaf(leaf) = region else {
            return Err(Error::InvalidModel);
        };
        let start = leaf * self.caps.len();
        let rows = self
            .rows
            .get(start..start + self.caps.len())
            .ok_or(Error::InvalidModel)?;
        let mut result = AxisLimits {
            rate,
            accel,
            leaf,
            ..AxisLimits::default()
        };
        for (i, (row, cap)) in rows.iter().zip(self.caps).enumerate() {
            let x = finite(row.dot(axis))?;
            let h = if x < 0.0 { cap.minus } else { cap.plus };
            let c = x.abs();
            // Compare before dividing, against the running (rounded) value.
            if finite(result.rate * c)? > h {
                result.rate = finite(h / c)?;
                result.rate_binding = i + 1;
            }
            if finite(result.accel * c)? > cap.motor {
                result.accel = finite(cap.motor / c)?;
                result.accel_binding = i + 1;
            }
        }
        Ok(result)
    }

    /// Evaluate in order. On arithmetic failure a prefix may have been written.
    pub fn evaluate_into(
        &self,
        axes: &[Vector3],
        rate: f64,
        accel: f64,
        out: &mut [AxisLimits],
    ) -> Result<(), Error> {
        if axes.len() != out.len() {
            return Err(Error::LengthMismatch);
        }
        for (&axis, slot) in axes.iter().zip(out) {
            *slot = self.limits(axis, rate, accel)?;
        }
        Ok(())
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<envelope::Failure>();
    check::<Error>();
};
