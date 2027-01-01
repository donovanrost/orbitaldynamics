//! Fixed vacuum operating points and single-tank propellant accounting.
//! Supply a correctly rounded binary64 square root. Slices are processed
//! in caller order without allocation. All mass and flow values use kg and s.
#![no_std]
#![forbid(unsafe_code)]

pub use orbital_foundation_rotation::Vector3;

/// Standard gravity in m/s².
pub const G0_M_S2: f64 = 9.80665;
const AXIS_TOLERANCE: f64 = 1e-10;
const FLOW_TOLERANCE: f64 = 1e-10;
const CANCELLATION: f64 = 1e-12;
const EXHAUSTION: f64 = 2e-14;

fn positive(x: f64) -> bool {
    x.is_finite() && x > 0.
}
fn axis_ok(axis: Vector3, sqrt: impl Fn(f64) -> f64) -> bool {
    let square = axis.dot(axis);
    square.is_finite() && (sqrt(square) - 1.).abs() <= AXIS_TOLERANCE
}

/// One selected physical thruster. The caller excludes disabled units.
#[derive(Debug, Clone, Copy)]
pub struct Unit {
    thrust_n: f64,
    isp_s: f64,
    axis_body: Vector3,
}
impl Unit {
    /// Check the mounting direction without renormalizing it.
    pub fn checked(
        thrust_n: f64,
        isp_s: f64,
        axis_body: Vector3,
        sqrt: impl Fn(f64) -> f64,
    ) -> Option<Self> {
        (positive(thrust_n) && positive(isp_s) && axis_ok(axis_body, sqrt)).then_some(Self {
            thrust_n,
            isp_s,
            axis_body,
        })
    }
}

/// Net delivered thrust and positive propellant consumption rate.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct OperatingPoint {
    thrust_n: f64,
    isp_s: f64,
    mass_flow_kg_s: f64,
    axis_body: Vector3,
}
impl OperatingPoint {
    pub fn thrust_n(&self) -> f64 {
        self.thrust_n
    }
    pub fn isp_s(&self) -> f64 {
        self.isp_s
    }
    pub fn mass_flow_kg_s(&self) -> f64 {
        self.mass_flow_kg_s
    }
    pub fn axis_body(&self) -> Vector3 {
        self.axis_body
    }

    /// Check serialized performance against the flow equation and unit axis.
    pub fn checked(
        thrust_n: f64,
        isp_s: f64,
        mass_flow_kg_s: f64,
        axis_body: Vector3,
        sqrt: impl Fn(f64) -> f64,
    ) -> Option<Self> {
        (positive(thrust_n)
            && positive(isp_s)
            && positive(mass_flow_kg_s)
            && (thrust_n - isp_s * G0_M_S2 * mass_flow_kg_s).abs() <= FLOW_TOLERANCE * thrust_n
            && axis_ok(axis_body, sqrt))
        .then_some(Self {
            thrust_n,
            isp_s,
            mass_flow_kg_s,
            axis_body,
        })
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PointError {
    Empty,
    Cancelled,
    Efficiency,
    Arithmetic,
}

impl core::fmt::Display for PointError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Empty => f.write_str("no active thrust"),
            Self::Cancelled => f.write_str("thrust vectors cancel"),
            Self::Efficiency => f.write_str("invalid propulsion efficiency"),
            Self::Arithmetic => f.write_str("thrust arithmetic failed"),
        }
    }
}

impl core::error::Error for PointError {}

/// Combine simultaneous units. Efficiency reduces thrust at fixed flow.
/// Reject cancellation before considering efficiency.
pub fn combine(
    units: &[Unit],
    efficiency: f64,
    sqrt: impl Fn(f64) -> f64,
) -> Result<OperatingPoint, PointError> {
    if units.is_empty() {
        return Err(PointError::Empty);
    }
    let mut net = Vector3::ZERO;
    let mut total = 0.;
    let mut flow = 0.;
    for u in units {
        net = net + u.axis_body.scale(u.thrust_n);
        total += u.thrust_n;
        let exhaust = G0_M_S2 * u.isp_s;
        if !exhaust.is_finite() {
            return Err(PointError::Arithmetic);
        }
        flow += u.thrust_n / exhaust;
    }
    let square = net.dot(net);
    if !square.is_finite() || !total.is_finite() {
        return Err(PointError::Arithmetic);
    }
    let force = sqrt(square);
    if !force.is_finite() || force < 0. {
        return Err(PointError::Arithmetic);
    }
    if force <= CANCELLATION * total {
        return Err(PointError::Cancelled);
    }
    if !positive(efficiency) || efficiency > 1. {
        return Err(PointError::Efficiency);
    }
    let thrust_n = force * efficiency;
    let isp_s = thrust_n / (flow * G0_M_S2);
    if !positive(thrust_n) || !positive(isp_s) || !positive(flow) {
        return Err(PointError::Arithmetic);
    }
    Ok(OperatingPoint {
        thrust_n,
        isp_s,
        mass_flow_kg_s: flow,
        axis_body: net.scale(1. / force),
    })
}

#[derive(Debug, Clone, Copy)]
pub enum Reserve {
    Kg(f64),
    FractionOfMaxLoad(f64),
}

#[derive(Debug, Clone, Copy)]
pub struct Volume {
    pub volume_m3: f64,
    pub density_kg_m3: f64,
}

#[derive(Debug, Clone, Copy)]
pub struct Tank {
    pub max_load_kg: f64,
    pub volume: Option<Volume>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LoadError {
    Rating,
    DryMass,
    OutputLength,
    Reserve,
    InsufficientLoad,
    Volume,
    Arithmetic,
}

impl core::fmt::Display for LoadError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Rating => f.write_str("invalid propulsion rating"),
            Self::DryMass => f.write_str("invalid dry mass"),
            Self::OutputLength => f.write_str("invalid load output length"),
            Self::Reserve => f.write_str("invalid reserve"),
            Self::InsufficientLoad => f.write_str("insufficient propellant load"),
            Self::Volume => f.write_str("propellant volume exceeded"),
            Self::Arithmetic => f.write_str("propellant arithmetic failed"),
        }
    }
}

impl core::error::Error for LoadError {}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Pool {
    held_kg: f64,
    balance: Balance,
    ullage_m3: Option<f64>,
}

impl Pool {
    pub fn held_kg(&self) -> f64 {
        self.held_kg
    }
    pub fn balance(&self) -> Balance {
        self.balance
    }
    pub fn ullage_m3(&self) -> Option<f64> {
        self.ullage_m3
    }
}

impl Tank {
    /// Write one mass per reserve in order. Discard the output on error.
    /// Held mass contributes to the inert floor. Equality is admissible.
    pub fn load(
        self,
        dry_kg: f64,
        loaded_kg: f64,
        reserves: &[Reserve],
        masses_kg: &mut [f64],
    ) -> Result<Pool, LoadError> {
        if !positive(self.max_load_kg) || !(0.0..=self.max_load_kg).contains(&loaded_kg) {
            return Err(LoadError::Rating);
        }
        if !positive(dry_kg) {
            return Err(LoadError::DryMass);
        }
        if reserves.len() != masses_kg.len() {
            return Err(LoadError::OutputLength);
        }
        let mut held_kg = 0.;
        for (reserve, out) in reserves.iter().zip(masses_kg) {
            let (value, scale) = match *reserve {
                Reserve::Kg(v) => (v, 1.),
                Reserve::FractionOfMaxLoad(v) => (v, self.max_load_kg),
            };
            if !value.is_finite() || value < 0. {
                return Err(LoadError::Reserve);
            }
            *out = value * scale;
            held_kg += *out;
        }
        if held_kg > loaded_kg {
            return Err(LoadError::InsufficientLoad);
        }
        let ullage_m3 = if let Some(v) = self.volume {
            if !positive(v.volume_m3) || !positive(v.density_kg_m3) {
                return Err(LoadError::Volume);
            }
            let free = v.volume_m3 - loaded_kg / v.density_kg_m3;
            if !free.is_finite() {
                return Err(LoadError::Arithmetic);
            }
            if free < 0. {
                return Err(LoadError::Volume);
            }
            Some(free)
        } else {
            None
        };
        let balance =
            Balance::checked(dry_kg + held_kg, loaded_kg - held_kg).ok_or(LoadError::Arithmetic)?;
        Ok(Pool {
            held_kg,
            balance,
            ullage_m3,
        })
    }
}

/// Ordered ledger for a single usable pool. Size each demand using the
/// current mass and stop on the first exhausted charge.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Balance {
    floor_kg: f64,
    usable_kg: f64,
    consumed_kg: f64,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Charge {
    pub shortfall_kg: f64,
    pub exhausted: bool,
    pub charged_kg: f64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ChargeError {
    InvalidDemand,
    Overflow,
}

impl core::fmt::Display for ChargeError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidDemand => f.write_str("invalid propulsion demand"),
            Self::Overflow => f.write_str("propulsion charge overflow"),
        }
    }
}

impl core::error::Error for ChargeError {}

impl Balance {
    /// Start a new accounting interval with zero cumulative consumption.
    pub fn checked(floor_kg: f64, usable_kg: f64) -> Option<Self> {
        (positive(floor_kg) && (floor_kg + usable_kg).is_finite() && usable_kg >= 0.).then_some(
            Self {
                floor_kg,
                usable_kg,
                consumed_kg: 0.,
            },
        )
    }
    pub fn floor_kg(&self) -> f64 {
        self.floor_kg
    }
    pub fn usable_kg(&self) -> f64 {
        self.usable_kg
    }
    pub fn consumed_kg(&self) -> f64 {
        self.consumed_kg
    }
    pub fn mass_kg(&self) -> f64 {
        self.floor_kg + self.usable_kg
    }

    /// Debit at most the available mass within relative roundoff tolerance.
    /// Report the original shortfall. Exhaustion and errors never debit.
    pub fn charge(&mut self, required_kg: f64) -> Result<Charge, ChargeError> {
        if !required_kg.is_finite() || required_kg < 0. {
            return Err(ChargeError::InvalidDemand);
        }
        let shortfall_kg = (required_kg - self.usable_kg).max(0.);
        let exhausted = shortfall_kg > EXHAUSTION * self.usable_kg.max(required_kg);
        let charged_kg = if exhausted {
            0.
        } else {
            required_kg.min(self.usable_kg)
        };
        let consumed = self.consumed_kg + charged_kg;
        if !consumed.is_finite() {
            return Err(ChargeError::Overflow);
        }
        self.usable_kg -= charged_kg;
        self.consumed_kg = consumed;
        Ok(Charge {
            shortfall_kg,
            exhausted,
            charged_kg,
        })
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<PointError>();
    check::<LoadError>();
    check::<ChargeError>();
};
