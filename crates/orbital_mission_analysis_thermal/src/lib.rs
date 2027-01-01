//! Sampled lumped thermal networks. Times are seconds from a caller-chosen
//! epoch. All vectors use declaration order. Preview the heater at the left
//! edge, compute electrical dissipation, then advance with the resulting heat.
//! Only publish the candidate electrical state if the thermal row succeeds.
mod dense;
mod replay;
mod solver;
pub mod surface;
pub use dense::Scan;
pub use replay::*;
pub use solver::{Integrator, Screen, diffuse_flux, earth_view_factor, evolve};

pub const MAX: usize = 32;
type Vector = [f64; MAX];
/// Prepared (capacity J/K, signed input W, sink W/K, sink K, emission W/K⁴).
pub type Coefficients = (f64, f64, f64, f64, f64);
/// (first index, second index, conductance W/K, exchange coefficient W/K⁴).
pub type Coupling = (usize, usize, f64, f64);
/// (cold +1 or hot −1, threshold K, previous outside seconds, crossing seen).
pub type Bound = (f64, f64, f64, bool);

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Failure {
    Missing,
    Invalid,
    Integration {
        trials: usize,
        retries: usize,
    },
    /// Only for compact screening. Replay the row for detailed evidence.
    DenseLimit,
}

impl core::fmt::Display for Failure {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Missing => f.write_str("missing thermal input"),
            Self::Invalid => f.write_str("invalid thermal input"),
            Self::Integration { trials, retries } => write!(
                f,
                "thermal integration failed after {trials} trials and {retries} retries"
            ),
            Self::DenseLimit => f.write_str("thermal dense output limit reached"),
        }
    }
}

impl core::error::Error for Failure {}

/// A single sampled switch. Disabled switches retain memory and draw zero.
pub fn thermostat(
    t: f64,
    previous: bool,
    on: f64,
    off: f64,
    power: f64,
    enabled: bool,
) -> (bool, f64) {
    let latch = if !enabled {
        previous
    } else if t <= on {
        true
    } else if t >= off {
        false
    } else {
        previous
    };
    (latch, if enabled && latch { power } else { 0. })
}

fn positive(x: f64) -> bool {
    x.is_finite() && x > 0.
}
fn nonnegative(x: f64) -> bool {
    x.is_finite() && x >= 0.
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Failure>();
};
