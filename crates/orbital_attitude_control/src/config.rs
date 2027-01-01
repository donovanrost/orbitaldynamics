use orbital_attitude_vehicle::{check_allocation, check_wheels, physical, Error};
pub use orbital_attitude_vehicle::{Allocation, Vehicle, Wheel};

/// Caller limits. Curve capacity applies independently to each wheel.
#[derive(Clone, Copy, Debug)]
pub struct Capacity {
    pub wheels: usize,
    pub curve_points: usize,
}

#[derive(Clone, Copy, Debug)]
pub struct Gains {
    pub omega_n: f64,
    pub zeta: f64,
}

#[derive(Clone, Copy, Debug)]
pub struct Spec<'a> {
    pub vehicle: Vehicle<'a>,
    pub allocation: Allocation<'a>,
    pub period_s: f64,
    pub gains: Option<Gains>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ConfigError {
    WheelCount,
    Inertia,
    Period,
    Gains,
    TrackingAxes,
    Axis(usize),
    Capacity(usize),
    Rating(usize),
    Rotor(usize),
    CurveLength(usize),
    Curve(usize),
    Allocation(usize),
}

impl core::fmt::Display for ConfigError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::WheelCount => f.write_str("invalid wheel count"),
            Self::Inertia => f.write_str("invalid inertia tensor"),
            Self::Period => f.write_str("invalid control period"),
            Self::Gains => f.write_str("invalid tracking gains"),
            Self::TrackingAxes => f.write_str("invalid tracking axes"),
            Self::Axis(i) => write!(f, "invalid axis for wheel {i}"),
            Self::Capacity(i) => write!(f, "invalid capacity for wheel {i}"),
            Self::Rating(i) => write!(f, "invalid rating for wheel {i}"),
            Self::Rotor(i) => write!(f, "invalid rotor inertia for wheel {i}"),
            Self::CurveLength(i) => write!(f, "invalid curve length for wheel {i}"),
            Self::Curve(i) => write!(f, "invalid torque curve for wheel {i}"),
            Self::Allocation(i) => write!(f, "invalid allocation for wheel {i}"),
        }
    }
}

impl core::error::Error for ConfigError {}

/// A validated view. Prepared allocation rows are never replaced.
#[derive(Debug)]
pub struct Config<'a>(Spec<'a>);

impl<'a> Config<'a> {
    pub fn spec(&self) -> &Spec<'a> {
        &self.0
    }

    pub fn new(spec: Spec<'a>, capacity: Capacity) -> Result<Self, ConfigError> {
        use ConfigError::*;
        let wheels = spec.vehicle.wheels;
        if wheels.len() > capacity.wheels {
            return Err(WheelCount);
        }
        if !physical(spec.vehicle.inertia_kg_m2) {
            return Err(Inertia);
        }
        if !spec.period_s.is_normal() || spec.period_s < 0.0 {
            return Err(Period);
        }
        if let Some(g) = spec.gains {
            if wheels.len() < 3 {
                return Err(TrackingAxes);
            }
            if !positive(g.omega_n)
                || !positive(g.zeta)
                || g.omega_n * spec.period_s >= (4.0 * g.zeta).min(1.0 / g.zeta)
            {
                return Err(Gains);
            }
        }
        check_wheels(wheels, capacity.curve_points)?;
        check_allocation(wheels, spec.allocation)?;
        Ok(Self(spec))
    }
}

fn positive(x: f64) -> bool {
    x.is_finite() && x > 0.0
}
impl From<Error> for ConfigError {
    fn from(error: Error) -> Self {
        match error {
            Error::TrackingAxes => Self::TrackingAxes,
            Error::Axis(i) => Self::Axis(i),
            Error::Capacity(i) => Self::Capacity(i),
            Error::Rating(i) => Self::Rating(i),
            Error::Rotor(i) => Self::Rotor(i),
            Error::CurveLength(i) => Self::CurveLength(i),
            Error::Curve(i) => Self::Curve(i),
            Error::Allocation(i) => Self::Allocation(i),
        }
    }
}
