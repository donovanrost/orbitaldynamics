#![no_std]
//! Bounded energy storage for lumped, signed activity changes in watt-hours.
//! Callers determine order and eligibility. There are no rate or efficiency terms.

#[derive(Debug, Copy, Clone, PartialEq, Eq)]
pub enum Error {
    NonFinite,
    InvalidCapacity,
    OutsideCapacity,
    OutputTooShort,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::NonFinite => f.write_str("non-finite energy value"),
            Self::InvalidCapacity => f.write_str("invalid energy capacity"),
            Self::OutsideCapacity => f.write_str("energy outside capacity bounds"),
            Self::OutputTooShort => f.write_str("energy output buffer too short"),
        }
    }
}

impl core::error::Error for Error {}

#[derive(Debug, Copy, Clone, Default, PartialEq)]
pub struct Outcome {
    pub unconstrained_wh: f64,
    pub depletion_wh: f64,
    pub overflow_wh: f64,
    pub remaining_wh: f64,
    pub charge_fraction: f64,
}

#[derive(Debug)]
pub struct Battery {
    capacity: f64,
    remaining: f64,
}

// Preserve the input sign on zero ties, including the negated residual.
fn lower_bound(value: f64) -> f64 {
    if value < 0.0 { 0.0 } else { value }
}

impl Battery {
    pub fn new(remaining_wh: f64, capacity_wh: f64) -> Result<Self, Error> {
        if !remaining_wh.is_finite() || !capacity_wh.is_finite() {
            return Err(Error::NonFinite);
        }
        if capacity_wh <= 0.0 {
            return Err(Error::InvalidCapacity);
        }
        if !(0.0..=capacity_wh).contains(&remaining_wh) {
            return Err(Error::OutsideCapacity);
        }
        Ok(Self {
            capacity: capacity_wh,
            remaining: remaining_wh,
        })
    }

    /// Apply generation minus consumption. A failed step leaves the state intact.
    pub fn advance(&mut self, delta_wh: f64) -> Result<Outcome, Error> {
        let u = self.remaining + delta_wh;
        let excess = u - self.capacity;
        if !u.is_finite() || !excess.is_finite() {
            return Err(Error::NonFinite);
        }
        self.remaining = lower_bound(u).min(self.capacity);
        Ok(Outcome {
            unconstrained_wh: u,
            depletion_wh: lower_bound(-u),
            overflow_wh: lower_bound(excess),
            remaining_wh: self.remaining,
            charge_fraction: self.remaining / self.capacity,
        })
    }
}

#[derive(Debug, PartialEq, Eq)]
pub struct StepError {
    /// Only the output prefix before this index has been written.
    pub index: usize,
    pub error: Error,
}

impl core::fmt::Display for StepError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        write!(f, "energy step {} failed", self.index)
    }
}

impl core::error::Error for StepError {
    fn source(&self) -> Option<&(dyn core::error::Error + 'static)> {
        Some(&self.error)
    }
}

/// Apply the complete ordered sequence into caller storage and return the final Wh.
pub fn trace(
    initial_wh: f64,
    capacity_wh: f64,
    deltas: &[f64],
    out: &mut [Outcome],
) -> Result<f64, StepError> {
    let mut battery =
        Battery::new(initial_wh, capacity_wh).map_err(|error| StepError { index: 0, error })?;
    if out.len() < deltas.len() {
        return Err(StepError {
            index: 0,
            error: Error::OutputTooShort,
        });
    }
    for (index, (&delta, slot)) in deltas.iter().zip(out).enumerate() {
        *slot = battery
            .advance(delta)
            .map_err(|error| StepError { index, error })?;
    }
    Ok(battery.remaining)
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
    check::<StepError>();
};
