//! Static exterior spherical harmonics in a body-fixed Cartesian frame.
//!
//! Supply fully normalized geodetic coefficients (IERS Conventions 2010,
//! §6.1, positive sectoral phase, no Condon–Shortley sign). The potential
//! is μ/r times the sum of (R/r)ⁿ P̄ₙₘ(sin latitude) (C̄ₙₘ cos mλ + S̄ₙₘ sin mλ).
//! Set C̄₀₀ to one for full gravity or zero for the perturbation alone.
//! The caller supplies any licensed data, selects the epoch and rotates
//! positions, vectors and tensors. Convergence inside the Brillouin sphere
//! is not assured. We do not impose r ≥ R.
//!
//! Prepare once with [Field::prepare]. Cartesian differentiation raises
//! degree by one and shifts order by ±1 for x/y or zero for z. We apply
//! these shifts to the coefficients, then scale first derivatives by μ/R²
//! and second derivatives by μ/R³. All channels share one recurrence.
//! The immutable field can be shared across threads. Evaluation allocates
//! nothing and rejects zero or nonfinite squared distance and nonfinite
//! results. See [packed] for the borrowed representation.

pub mod packed;
mod prepare;

/// Maximum degree before differentiation.
pub const MAX_DEGREE: usize = 360;

/// Dense triangle of dimensionless normalized pairs before differentiation.
#[derive(Clone, Copy)]
pub struct Coefficients<'a> {
    pub degree: usize,
    /// Maximum retained order, at most degree.
    pub order: usize,
    /// Positive gravitational parameter in km³/s².
    pub mu_km3_s2: f64,
    /// Positive reference radius in km.
    pub radius_km: f64,
    /// Exactly (degree+1)(degree+2)/2 finite `[cosine, sine]` pairs.
    /// Index n(n+1)/2+m. Zero all zonal sines and both entries above order.
    pub pairs: &'a [[f64; 2]],
}

/// Tables to retain. Partials include acceleration in the same evaluation.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Outputs {
    Acceleration,
    Partials,
    Both,
}

/// Validation failures from preparation and evaluation.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[non_exhaustive]
pub enum Error {
    /// The input or packed degree exceeds its respective limit.
    Degree,
    /// Order exceeds degree.
    Order,
    /// Counts pairs for source coefficients and bytes for packed tables.
    Length { expected: usize, actual: usize },
    /// Invalid radius, gravitational parameter or derived scale.
    Constant,
    /// Nonfinite pair, nonzero zonal sine or nonzero padding.
    Coefficient,
    /// Squared distance is zero or nonfinite.
    Position,
    /// A generated coefficient or evaluation result is nonfinite.
    NonFinite,
    /// The requested table was omitted at preparation.
    MissingLayout,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        f.write_str(match self {
            Self::Degree => "gravity degree exceeds the supported limit",
            Self::Order => "gravity order exceeds degree",
            Self::Length { expected, actual } => {
                return write!(f, "expected length {expected}, got {actual}");
            }
            Self::Constant => "invalid gravity constant or scale",
            Self::Coefficient => "invalid gravity coefficient",
            Self::Position => "invalid squared distance",
            Self::NonFinite => "nonfinite gravity result",
            Self::MissingLayout => "requested gravity table was not prepared",
        })
    }
}

impl std::error::Error for Error {}

/// Body-fixed acceleration and its symmetric position derivative.
#[derive(Debug, PartialEq)]
pub struct Partials {
    /// km/s²
    pub acceleration: [f64; 3],
    /// Row i, column j is ∂aᵢ/∂rⱼ in s⁻².
    pub gradient: [[f64; 3]; 3],
}

/// Owned, reusable tables for one static field.
pub struct Field {
    degree: usize,
    order: usize,
    radius: f64,
    acceleration: Option<Vec<u8>>,
    partials: Option<Vec<u8>>,
}

impl Field {
    /// Evaluate at a body-fixed position in km, returning km/s².
    /// Requires the acceleration or both layout selection.
    pub fn acceleration(&self, position: [f64; 3]) -> Result<[f64; 3], Error> {
        packed::acceleration(
            self.acceleration.as_deref().ok_or(Error::MissingLayout)?,
            self.degree + 1,
            self.order + 1,
            self.radius,
            position,
        )
    }

    /// Evaluate at a body-fixed position in km. Requires partials or both.
    pub fn partials(&self, position: [f64; 3]) -> Result<Partials, Error> {
        let [x, y, z, xx, xy, xz, yy, yz] = packed::partials(
            self.partials.as_deref().ok_or(Error::MissingLayout)?,
            self.degree + 2,
            self.order + 2,
            self.radius,
            position,
        )?;
        let zz = -xx - yy;
        if !zz.is_finite() {
            return Err(Error::NonFinite);
        }
        Ok(Partials {
            acceleration: [x, y, z],
            gradient: [[xx, xy, xz], [xy, yy, yz], [xz, yz, zz]],
        })
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};
