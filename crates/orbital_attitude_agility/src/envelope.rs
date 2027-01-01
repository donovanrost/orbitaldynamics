//! Reductions for projected wheel envelopes. Inputs use radians, seconds,
//! N m and N m s. Preserve row order, including for identical constraints.

/// Bounds on stored momentum before subtracting inertia times angular rate.
#[derive(Clone, Copy, Debug)]
pub struct Interval {
    pub low: f64,
    pub high: f64,
    pub inertia: f64,
    pub capacity: f64,
}

/// Nonnegative coefficients in inertia * acceleration + gyro * speed <= available.
#[derive(Clone, Copy, Debug)]
pub struct Line {
    pub inertia: f64,
    pub gyro: f64,
    pub available: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Failure {
    Arithmetic,
    Capacity,
    Rate,
    Envelope,
    InvalidModel,
}

impl core::fmt::Display for Failure {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Arithmetic => f.write_str("arithmetic overflow"),
            Self::Capacity => f.write_str("wheel capacity exceeded"),
            Self::Rate => f.write_str("wheel speed limit exceeded"),
            Self::Envelope => f.write_str("wheel torque outside envelope"),
            Self::InvalidModel => f.write_str("invalid wheel model"),
        }
    }
}

impl core::error::Error for Failure {}

fn finite(x: f64) -> Result<f64, Failure> {
    x.is_finite().then_some(x).ok_or(Failure::Arithmetic)
}

/// Maximum of finite values, retaining the first sign on a zero tie.
#[inline]
pub fn max_first(a: f64, b: f64) -> f64 {
    if b > a {
        b
    } else {
        a
    }
}

/// Minimum of finite values, retaining the first sign on a zero tie.
#[inline]
pub fn min_first(a: f64, b: f64) -> f64 {
    if b < a {
        b
    } else {
        a
    }
}

/// First strict limiter, indexed from zero. None retains the declared limit.
pub fn speed(rows: &[Interval], mut best: f64) -> Result<(f64, Option<usize>), Failure> {
    finite(best)?;
    let mut binding = None;
    for (i, r) in rows.iter().enumerate() {
        if finite(r.low)? < finite(-r.capacity - 1e-12)?
            || finite(r.high)? > finite(r.capacity + 1e-12)?
        {
            return Err(Failure::Envelope);
        }
        let room = finite(if r.inertia > 0. {
            r.capacity + r.low
        } else {
            r.capacity - r.high
        })?;
        let room = max_first(room, 0.);
        let c = r.inertia.abs();
        if finite(c * best)? > room {
            best = finite(room / c)?;
            binding = Some(i);
        }
    }
    Ok((best, binding))
}

/// A nonpositive result rules out this speed. Continue scanning after a
/// gyro-only violation to preserve arithmetic failures in subsequent rows.
pub fn acceleration(
    lines: &[Line],
    speed: f64,
    mut best: f64,
) -> Result<(f64, Option<usize>), Failure> {
    finite(best)?;
    finite(speed)?;
    let mut binding = None;
    for (i, l) in lines.iter().enumerate() {
        let c = finite(l.inertia)?;
        let rem = finite(l.available - l.gyro * speed)?;
        if c == 0. && rem < -1e-14 {
            best = -1.;
            binding = Some(i);
        } else if c > 0. && rem < finite(c * best)? {
            best = finite(rem / c)?;
            binding = Some(i);
        }
    }
    Ok((best, binding))
}

impl Interval {
    /// Absolute wheel margin or normalized facet margin.
    pub fn margin(self, speed: f64) -> Result<f64, Failure> {
        let d = finite(self.inertia * speed)?;
        let upper = finite(self.high + max_first(-d, 0.))?;
        let lower = finite(-self.low + max_first(d, 0.))?;
        finite(self.capacity - max_first(upper, lower))
    }
}

/// Minimum normalized facet margin, shared by all wheels.
pub fn facet_margin(rows: &[Interval], speed: f64) -> Result<f64, Failure> {
    let mut best = f64::INFINITY;
    for row in rows {
        best = min_first(best, row.margin(speed)?);
    }
    finite(best)
}

/// Convert a normalized margin to N m s for one wheel.
pub fn scaled_margin(fraction: f64, capacity: f64) -> Result<f64, Failure> {
    finite(fraction * capacity)
}

impl Line {
    pub fn load(self, speed: f64, accel: f64) -> Result<f64, Failure> {
        finite(self.inertia * accel + self.gyro * speed)
    }
}

/// Each pair references a shared projected load and this wheel's own
/// available torque, which can exceed the tightest cap on the projection.
pub fn torque_margin(loads: &[f64], rows: &[(usize, f64)]) -> Result<f64, Failure> {
    let mut best = f64::INFINITY;
    for &(i, cap) in rows {
        let margin = finite(cap - loads.get(i).ok_or(Failure::InvalidModel)?)?;
        if margin < best {
            best = margin;
        }
    }
    finite(best)
}
