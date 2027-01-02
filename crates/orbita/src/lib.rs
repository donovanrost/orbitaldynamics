#![forbid(unsafe_code)]
//! Forward, binary64 point-mass propagation in Earth-centred GCRF.
//!
//! Supply resolved TAI, an immutable context revision and a unique run key.
//! The caller declares the source units, axes, origin and revision. Only
//! [`Orbit::propagate`] can produce a [`Propagated`] result.
//!
//! ```
//! use orbita::*;
//! let epoch = Tai::new(536_500_800, 1)?;
//! let earth = PointMass::from_km3_per_s2(398_600.441_8)?;
//! let s = (earth.km3_per_s2() / 35_000.).sqrt();
//! let initial = At {
//!     frame: Frame(EarthCentre, Gcrf),
//!     stamp: Stamp { epoch, context: Context(17) },
//!     value: State {
//!         position: Position::from_km([6000., 3000., 2000.]).unwrap(),
//!         velocity: Velocity::from_km_per_s([-s, 2. * s, 0.]).unwrap(),
//!     },
//! };
//! let orbit = Orbit::new(earth, initial)?;
//! let stop = epoch.checked_add(Interval::from_seconds(600)?)?;
//! let end = orbit.propagate(Run(1), stop)?;
//! assert_eq!(end.state().stamp.epoch.parts(), (536_501_400, 1));
//! let gradient = end.force_jacobian()?;
//! assert_eq!(gradient.value().acceleration().position(), end.state().value.position);
//! # Ok::<(), Box<dyn std::error::Error>>(())
//! ```
//!
//! # Type and provenance boundaries
//! ```compile_fail
//! use orbita::*;
//! fn station(m: PointMass, row: At<Frame<ardatz::Station, Gcrf>, State>) {
//!     Orbit::new(m, row);
//! }
//! ```
//! ```compile_fail
//! use orbita::*;
//! fn fixed(m: PointMass, row: At<Frame<EarthCentre, ardatz::Itrf>, State>) {
//!     Orbit::new(m, row);
//! }
//! ```
//! ```compile_fail
//! use orbita::*;
//! fn swapped(v: Velocity) -> State { State { position: v, velocity: v } }
//! ```
//! ```compile_fail
//! use orbita::*;
//! fn relabel(mut end: Propagated) { end.run = Run(2); }
//! ```
//! ```compile_fail
//! use orbita::*;
//! fn fabricate(run: Run, orbit: Orbit, stop: Tai, state: State, stats: Stats) -> Propagated {
//!     Propagated { run, orbit, stop, state, stats }
//! }
//! ```
//! ```compile_fail
//! use orbita::*;
//! fn certify(custom: Cartesian) -> Propagated { custom }
//! ```

mod error;
pub use ardatz::{At, Context, EarthCentre, Frame, Gcrf, Stamp, State};
pub use denbora::{Error as TimeError, Interval, Tai};
pub use error::{DirectionalError, Error, Mismatch, StageError};
pub use grabitate::{
    Directional, Error as ForceError, InvalidParameter, Jacobian, PointMass, Quantity,
};
pub use neurri::{Displacement, Error as QuantityError, Position, Velocity};
pub use orbital_astro_numerical::{Cartesian, Stats};
use orbital_astro_numerical::{Cursor, Dynamics, Settings, Stage};

pub type SolverError = orbital_astro_numerical::Error<StageError>;
/// A caller declaration, including exact time and revision.
pub type Dated = At<Frame<EarthCentre, Gcrf>, State>;

/// Caller-assigned key unique to one invocation. Reuse on identical
/// requests cannot be detected. No global counter or clock is consulted.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Run(pub u64);

/// Raw data for a direct solver call, with no claim about its force law.
#[derive(Clone, Copy, Debug)]
pub struct SolverInput {
    pub initial: Cartesian,
    pub seconds: f64,
}

/// Subtract exact labels before projecting elapsed time to solver seconds.
/// Use an origin of zero in the cursor. A time-dependent force must map
/// potentially repeated or out-of-order trial times to its own clock.
pub fn solver_input(initial: &Dated, stop: Tai) -> Result<SolverInput, Error> {
    let elapsed = stop.since(initial.stamp.epoch);
    if elapsed < Interval::ZERO {
        return Err(Error::Backward);
    }
    Ok(SolverInput {
        initial: Cartesian {
            position_km: initial.value.position.km(),
            velocity_km_s: initial.value.velocity.km_per_s(),
        },
        seconds: elapsed.seconds().map_err(Error::Time)?,
    })
}

struct Adapter(PointMass);

impl Dynamics for Adapter {
    type Error = StageError;

    fn acceleration(&self, stage: Stage) -> Result<[f64; 3], StageError> {
        let position = Position::from_km(stage.state.position_km).map_err(StageError::Position)?;
        Ok(self
            .0
            .acceleration(position)
            .map_err(StageError::Gravity)?
            .km_per_s2())
    }
}

/// A checked initial state and its central attraction model.
#[derive(Clone, Copy, Debug)]
pub struct Orbit {
    model: PointMass,
    initial: Dated,
}

impl Orbit {
    /// Check the force domain even for a zero-length arc, which performs no stages.
    pub fn new(model: PointMass, initial: Dated) -> Result<Self, Error> {
        model
            .acceleration(initial.value.position)
            .map_err(Error::Force)?;
        Ok(Self { model, initial })
    }

    pub fn model(&self) -> PointMass {
        self.model
    }
    pub fn initial(&self) -> Dated {
        self.initial
    }

    /// DOP853 with [`Settings::default`], no interior stops or retained steps.
    /// Absolute tolerances are 1e-6 km and 1e-9 km/s, relative tolerance 1e-12.
    /// Automatic first step, 1e-6 to 300 s steps (shorter landings allowed)
    /// and a million attempts. No derivatives are requested.
    pub fn propagate(&self, run: Run, stop: Tai) -> Result<Propagated, Error> {
        let input = solver_input(&self.initial, stop)?;
        let mut cursor = Cursor::new(
            Adapter(self.model),
            input.initial,
            0.,
            input.seconds,
            Settings::default(),
            &[],
        )
        .map_err(Error::Solver)?;
        let end = cursor.sample(input.seconds).map_err(Error::Solver)?;
        let state = State {
            position: Position::from_km(end.position_km).map_err(Error::Position)?,
            velocity: Velocity::from_km_per_s(end.velocity_km_s).map_err(Error::Velocity)?,
        };
        Ok(Propagated {
            run,
            orbit: *self,
            stop,
            state,
            stats: cursor.stats(),
        })
    }
}

/// Accepted endpoint with the complete producing request.
#[derive(Clone, Copy, Debug)]
pub struct Propagated {
    run: Run,
    orbit: Orbit,
    stop: Tai,
    state: State,
    stats: Stats,
}

impl Propagated {
    pub fn run(&self) -> Run {
        self.run
    }
    pub fn orbit(&self) -> &Orbit {
        &self.orbit
    }
    pub fn stop(&self) -> Tai {
        self.stop
    }
    pub fn stats(&self) -> Stats {
        self.stats
    }

    /// Return a detached declaration suitable as input to another arc.
    pub fn state(&self) -> Dated {
        At {
            frame: self.orbit.initial.frame,
            stamp: Stamp {
                epoch: self.stop,
                context: self.orbit.initial.stamp.context,
            },
            value: self.state,
        }
    }

    /// Compare run, model, initial epoch, revision, initial component bits
    /// (including the sign of zero) and exact stop, in that order.
    pub fn check(&self, run: Run, orbit: &Orbit, stop: Tai) -> Result<(), Mismatch> {
        let a = self.orbit.initial;
        let b = orbit.initial;
        if self.run != run {
            return Err(Mismatch::Run);
        }
        if self.orbit.model != orbit.model {
            return Err(Mismatch::Model);
        }
        if a.stamp.epoch != b.stamp.epoch {
            return Err(Mismatch::Epoch);
        }
        if a.stamp.context != b.stamp.context {
            return Err(Mismatch::Context);
        }
        if a.value.position.km().map(f64::to_bits) != b.value.position.km().map(f64::to_bits)
            || a.value.velocity.km_per_s().map(f64::to_bits)
                != b.value.velocity.km_per_s().map(f64::to_bits)
        {
            return Err(Mismatch::State);
        }
        if self.stop != stop {
            return Err(Mismatch::Stop);
        }
        Ok(())
    }

    /// Local acceleration rows by position columns in s⁻² at fixed μ.
    /// This does not differentiate the trajectory or the adaptive solver.
    pub fn force_jacobian(&self) -> Result<Local<Jacobian>, ForceError> {
        let value = self.orbit.model.position_jacobian(self.state.position)?;
        Ok(Local {
            result: *self,
            value,
        })
    }

    /// First and second derivatives of acceleration along r + u d at u = 0,
    /// with dimensionless u and a displacement at this endpoint.
    pub fn force_directional(
        &self,
        d: At<Frame<EarthCentre, Gcrf>, Displacement>,
    ) -> Result<Local<Directional>, DirectionalError> {
        if d.stamp.epoch != self.stop {
            return Err(DirectionalError::Epoch);
        }
        if d.stamp.context != self.orbit.initial.stamp.context {
            return Err(DirectionalError::Context);
        }
        let value = self
            .orbit
            .model
            .directional(self.state.position, d.value)
            .map_err(DirectionalError::Force)?;
        Ok(Local {
            result: *self,
            value,
        })
    }
}

/// A local force evaluation and the accepted endpoint that produced it.
/// A failed derivative request leaves the original propagation available.
#[derive(Clone, Copy, Debug)]
pub struct Local<T> {
    result: Propagated,
    value: T,
}

impl<T> Local<T> {
    pub fn result(&self) -> &Propagated {
        &self.result
    }
    pub fn value(&self) -> &T {
        &self.value
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::RefCell;

    struct Recorder<'a>(&'a Adapter, &'a RefCell<Vec<Stage>>);

    impl Dynamics for Recorder<'_> {
        type Error = StageError;
        fn acceleration(&self, stage: Stage) -> Result<[f64; 3], StageError> {
            self.1.borrow_mut().push(stage);
            self.0.acceleration(stage)
        }
    }

    #[test]
    fn stage_order_does_not_change_the_force() {
        let adapter = Adapter(PointMass::from_km3_per_s2(398_600.441_8).unwrap());
        let initial = Cartesian {
            position_km: [7000., 0., 0.],
            velocity_km_s: [0., 7.5, 0.],
        };
        let stages = RefCell::new(Vec::new());
        let mut cursor = Cursor::new(
            Recorder(&adapter, &stages),
            initial,
            0.,
            600.,
            Settings::default(),
            &[],
        )
        .unwrap();
        let first = Stage {
            model_seconds: 0.,
            state: initial,
        };
        let before = adapter.acceleration(first).unwrap();
        cursor.sample(600.).unwrap();
        let calls = stages.borrow();
        assert!(
            calls
                .windows(2)
                .any(|w| w[1].model_seconds < w[0].model_seconds)
        );
        assert!(
            calls
                .windows(2)
                .any(|w| w[1].model_seconds == w[0].model_seconds)
        );
        assert_eq!(
            before.map(f64::to_bits),
            adapter.acceleration(first).unwrap().map(f64::to_bits)
        );
    }
}
