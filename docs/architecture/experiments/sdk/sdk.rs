//! Optional host entry point. Re-export the original types, including the checked transform.
pub use frame_study::{
    At, DisplacementKm, Error as FrameError, Frame, Motion, Path, PointKm, State, TargetRateRadS,
    Transform, V, VelocityKmPerS,
};
pub use orbit_model::{
    Context, Earth, Error, ForceError, Gcrf, MuKm3PerS2, Orbit, Partials, Sample, Space, Span, Tai,
};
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
