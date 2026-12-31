//! Decode the ground phase clock without translating its edges.
use orbital_attitude_phase::Phase;
pub use orbital_attitude_phase::Rotation;
type Triple = (f64, f64, f64);
pub type Command = (f64, f64, f64, (f64, f64, f64, f64), Triple, Triple);
pub fn phase((origin_s, start_s, stop_s, (w, x, y, z), rate, acc): Command) -> Phase {
    Phase {
        origin_s,
        start_s,
        stop_s,
        wxyz: [w, x, y, z],
        rate_deg_s: rate.into(),
        accel_deg_s2: acc.into(),
    }
}
