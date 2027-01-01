#![forbid(unsafe_code)]
//! Host rigid-body simulation with passive, prescribed, ideal and measured control.
//!
//! For [Mode::Measured], call [Plan::simulate_measured] with separate
//! [Sensors], [Estimator] and [Controller] implementations. Only simulated
//! sensor readings reach estimation. Keep truth and diagnostics out of
//! controller initialization and any shared state.
//!
//! Prepare a [Run] against a [Model] and a [TorqueModel], size storage with [Plan::outputs], then
//! call [Plan::simulate] for built-in modes. All epochs are seconds on one continuous scale (ground
//! uses seconds from J2000 without leap crossings). Use one inertial frame, e.g.
//! GCRF. Attitudes are scalar-first active Hamilton quaternions mapping body to
//! inertial. The output is simulated plant truth, never an attitude estimate.
//!
//! The plant integrates J ω' = external torque − A h' − ω × (Jω + Ah),
//! where columns of A are body wheel axes. See [Markley et al.](https://ntrs.nasa.gov/citations/20110015369)
//! for wheel envelopes. The integrator uses [Dormand–Prince 5(4)](https://doi.org/10.1016/0771-050X(80)90013-3)
//! with [Shampine dense output](https://doi.org/10.1090/S0025-5718-1986-0815836-3).
mod control;
mod forces;
mod math;
mod measured;
pub use measured::*;
mod orbit;
mod plan;
mod simulation;
mod step;
pub use control::Limits;
pub use forces::{
    Environment, Loads, NoLoad, Plate, Stage, TorqueModel, SOLAR_FLUX_W_M2, SOLAR_RADIUS_KM,
    WGS84_SPIN_RAD_S,
};
use math::*;
pub use orbit::{Orbit, Sample};
pub use orbital_attitude_control::{ConfigError, Gains, ReferenceRow, TickError};
pub use orbital_attitude_vehicle::{Allocation, Vehicle, Wheel};
pub use plan::Plan;
pub use simulation::{Diagnostics, Node, Outcome, Summary};
pub use step::Stats;

/// Preparation reports invalid fields, grid or controller configuration.
/// Simulation may fail on control inputs, geometry, nonfinite arithmetic,
/// ambiguous profile interpolation, solver limits or output exhaustion.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Error {
    InvalidInput(&'static str),
    Configuration(ConfigError),
    Control(TickError),
    InvalidGrid,
    InvalidOrbit,
    InvalidSolarGeometry,
    NumericalRange,
    AmbiguousAttitudeInterval,
    StepLimit,
    StepUnderflow,
    /// The caller could not store a sample.
    Output,
}
impl From<TickError> for Error {
    fn from(e: TickError) -> Self {
        Self::Control(e)
    }
}
impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::InvalidInput(field) => write!(f, "invalid simulation input: {field}"),
            _ => write!(f, "attitude simulation failed: {self:?}"),
        }
    }
}
impl std::error::Error for Error {}

/// Random access to immutable rows of N binary64 words. Repeated reads must
/// return identical values, even across rejected steps and backward queries.
pub trait RowSource<const N: usize>: Copy {
    fn len(&self) -> usize;
    fn is_empty(&self) -> bool {
        self.len() == 0
    }
    fn row(&self, index: usize) -> Option<[f64; N]>;
}
impl<const N: usize> RowSource<N> for &[[f64; N]] {
    fn len(&self) -> usize {
        <[_]>::len(self)
    }
    fn row(&self, index: usize) -> Option<[f64; N]> {
        self.get(index).copied()
    }
}

/// Locked inertia about the centre of mass, in body axes. Use symmetric
/// physical inertia, unit wheel axes and prepared allocation rows (zero for
/// fewer than three wheels, otherwise rows of the axes' pseudoinverse).
#[derive(Clone, Copy, Debug)]
pub struct Model<'a> {
    pub vehicle: Vehicle<'a>,
    pub allocation: Allocation<'a>,
}

/// Holds start at i × tick_s and end at the next tick or duration, whichever
/// comes first. The final observation retains the previous hold without
/// counting another command. Output step must be a multiple of the active period.
#[derive(Clone, Copy, Debug)]
pub enum Mode<'a, R = &'a [ReferenceRow]> {
    Passive,
    /// Constant rotor torques in wheel order. Plant state is passed to the
    /// portable step for validation only.
    OpenLoop {
        tick_s: f64,
        command_nm: &'a [f64],
    },
    /// Sensor-driven control. Times are scenario nanoseconds, wheel age
    /// is inclusive. Optional references include the terminal observation.
    Measured {
        tick_ns: u64,
        wheel_max_age_ns: u64,
        references: Option<R>,
        settle_s: f64,
    },
    /// Perfect plant knowledge, without sensors or estimation. One row per
    /// tick including the endpoint: attitude, inertial angular velocity
    /// (rad/s), inertial angular acceleration (rad/s²). Score from settle_s.
    IdealTracking {
        tick_s: f64,
        gains: Gains,
        references: R,
        settle_s: f64,
    },
}

/// Integration bounds in seconds. Absolute tolerances are per component
/// (quaternion, body rad/s, inertial N m s). Rejected attempts count too.
#[derive(Clone, Copy, Debug)]
pub struct Solver {
    pub max_steps: usize,
    pub max_step_s: f64,
    pub min_step_s: f64,
    pub rtol: f64,
    pub atol_q: f64,
    pub atol_rate: f64,
    pub atol_impulse: f64,
}
impl Default for Solver {
    fn default() -> Self {
        Self {
            max_steps: 2_000_000,
            max_step_s: 30.,
            min_step_s: 1e-9,
            rtol: 1e-10,
            atol_q: 1e-12,
            atol_rate: 1e-13,
            atol_impulse: 1e-12,
        }
    }
}

/// Simulated initial plant state. Relative axial momenta follow wheel order.
#[derive(Clone, Copy, Debug)]
pub struct Initial<'a> {
    pub attitude: Q,
    pub body_rate_rad_s: V,
    pub wheel_momentum_nms: &'a [f64],
}

/// Output starts at epoch_s and includes the exact end even when off grid.
/// Passive arcs sample dense output. Active arcs restart integration at each
/// control boundary. Disabling diagnostics still produces nodes and summary.
#[derive(Clone, Copy, Debug)]
pub struct Run<'a, R = &'a [ReferenceRow], O = &'a [[f64; 11]]> {
    pub initial: Initial<'a>,
    pub epoch_s: f64,
    pub duration_s: f64,
    pub step_s: f64,
    pub mode: Mode<'a, R>,
    pub solver: Solver,
    pub diagnostics: bool,
    /// Optional forcing on the run clock, as required by the torque model.
    pub orbit: Option<Orbit<O>>,
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};
