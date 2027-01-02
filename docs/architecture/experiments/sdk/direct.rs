use frame_study::{PointKm, State, V, VelocityKmPerS};
use orbit_model::{Context, Earth, Error, MuKm3PerS2, Orbit, Span, Tai};
use orbital_astro_numerical::{Cursor, Settings};

pub fn propagate(initial: Orbit, span: Span) -> Result<Orbit, Error> {
    let plan = initial.plan(span)?;
    let dt = plan.seconds();
    let mut cursor = Cursor::new(
        initial.model(),
        initial.cartesian(),
        0.,
        dt,
        Settings::default(),
        &[],
    )
    .map_err(Error::Solver)?;
    plan.finish(cursor.sample(dt).map_err(Error::Solver)?)
}

#[cfg(test)]
mod custom;
#[cfg(test)]
mod api {
    pub use frame_study::{
        At, Error as FrameError, Frame, Motion, Path, TargetRateRadS, Transform,
    };
    pub use orbit_model::{ForceError, Gcrf};
}
