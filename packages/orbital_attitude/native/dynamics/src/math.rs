pub(crate) use orbital_foundation_rotation::{Quaternion as Q, Vector3 as V};
pub const ZERO: V = V::ZERO;
pub fn norm(a: V) -> f64 {
    a.dot(a).sqrt()
}
pub type Triple = (f64, f64, f64);
pub fn v(t: Triple) -> V {
    V([t.0, t.1, t.2])
}
