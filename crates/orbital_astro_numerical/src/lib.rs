//! Forward Cartesian DOP853 arcs with ordered, caller-supplied dynamics.
//! Integration uses elapsed coordinate seconds. Only force evaluations use
//! projected absolute model seconds. No frame or time scale conversion is implicit.
mod contact;
pub use contact::ContactError;
mod dense;
mod solver;
mod tableau;
pub use dense::{sample_packed, EarthView, History, ROW_BYTES};
pub use orbital_j2::{Gravity, GravityError, Zonal};
pub use solver::{Cursor, Settings, Stats, StepLength, StepSource};

pub type Vector = [f64; 3];

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Cartesian {
    pub position_km: Vector,
    pub velocity_km_s: Vector,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Stage {
    pub model_seconds: f64,
    pub state: Cartesian,
}

/// Return km/s² in the integration frame. Calls can repeat or move
/// backwards in model time during a trial, retry or continuous extension.
pub trait Dynamics {
    type Error;
    fn acceleration(&self, stage: Stage) -> Result<Vector, Self::Error>;

    /// Optional continuous outer and two mutually exclusive inner margins.
    /// Each is negative inside. Presence must be fixed throughout the arc.
    /// A crossing shortens the trial without resetting the derivative.
    fn switching_margins(&self, _stage: Stage) -> Result<Option<[f64; 3]>, Self::Error> {
        Ok(None)
    }
}

impl Dynamics for Gravity {
    type Error = GravityError;
    fn acceleration(&self, stage: Stage) -> Result<Vector, GravityError> {
        orbital_j2::gravity(stage.state.position_km, *self)
    }
}

#[derive(Debug, Clone, PartialEq)]
pub enum Error<E> {
    InvalidInput,
    Force(E),
    NumericalOverflow,
    StepSizeUnderflow,
    MaxStepsExceeded,
    RetainedStepLimit,
    Contact(ContactError),
}

/// Compose a non-empty sequence in declaration order. A single force
/// receives no shared data and keeps its own sign of zero. For multiple
/// forces with shared data,
/// prepare once before evaluating any force and accumulate from positive
/// zero. Without it, start from the first force (including signed zeros).
/// The iterator can be a borrowed slice of model variants or trait objects.
pub fn ordered<T, F, E>(
    stage: Stage,
    prepare: Option<&dyn Fn(Stage) -> Result<T, E>>,
    forces: impl IntoIterator<Item = F>,
    evaluate: impl Fn(F, Stage, Option<&T>) -> Result<Vector, E>,
) -> Result<Vector, Error<E>> {
    let mut iter = forces.into_iter().peekable();
    let first = iter.next().ok_or(Error::InvalidInput)?;
    let prepare = if iter.peek().is_some() { prepare } else { None };
    let shared = prepare
        .map(|p| p(stage))
        .transpose()
        .map_err(Error::Force)?;
    let force = |f| evaluate(f, stage, shared.as_ref()).map_err(Error::Force);
    let add = |a: Vector, b: Vector| {
        let sum: Vector = std::array::from_fn(|i| a[i] + b[i]);
        if sum.into_iter().all(f64::is_finite) {
            Ok(sum)
        } else {
            Err(Error::NumericalOverflow)
        }
    };
    let a = force(first)?;
    let mut sum = if shared.is_some() {
        add([0.; 3], a)?
    } else {
        a
    };
    if !sum.into_iter().all(f64::is_finite) {
        return Err(Error::NumericalOverflow);
    }
    for f in iter {
        sum = add(sum, force(f)?)?;
    }
    Ok(sum)
}

pub(crate) type Six = [f64; 6];
impl Cartesian {
    fn components(self) -> Six {
        let [x, y, z] = self.position_km;
        let [u, v, w] = self.velocity_km_s;
        [x, y, z, u, v, w]
    }
}
impl From<Six> for Cartesian {
    fn from([x, y, z, u, v, w]: Six) -> Self {
        Self {
            position_km: [x, y, z],
            velocity_km_s: [u, v, w],
        }
    }
}
