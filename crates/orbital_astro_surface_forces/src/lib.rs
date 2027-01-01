//! Fixed-mass forces at a supplied Earth-centred EME2000 stage.
//! Positions are km, velocities km/s and accelerations km/s². The caller
//! supplies simultaneous geometric positions and owns time and event location.
//! Jacobian rows index output components, columns index Cartesian inputs.
pub mod drag;
pub mod pressure;

use orbital_trajectory::{dot, V};

fn norm(x: V) -> f64 {
    dot(x, x).sqrt()
}
fn scale(x: V, k: f64) -> V {
    x.map(|v| v * k)
}
fn sub(x: V, y: V) -> V {
    std::array::from_fn(|i| x[i] - y[i])
}
fn finite(x: V) -> bool {
    x.into_iter().all(f64::is_finite)
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<drag::DragError>();
    check::<pressure::PressureError>();
};
