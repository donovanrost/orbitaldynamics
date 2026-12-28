//! Ten-second J2 knots, evaluated at a member's phase and rotated about inertial Z.
use super::V;

#[inline]
pub fn state(arc: &[[f64; 6]], [delay, c, s]: [f64; 3], t: f64) -> Option<(V, V)> {
    let x = (t + delay) / 10.;
    if arc.len() < 2 || !(0.0..(arc.len() - 1) as f64).contains(&x) {
        return None;
    }
    let i = x as usize;
    let u = x - i as f64;
    let a = &arc[i];
    let b = &arc[i + 1];
    let w = u * u * (3. - 2. * u);
    let l = 10. * u * (1. - u) * (1. - u);
    let r = 10. * u * u * (u - 1.);
    let [x, y, z]: V =
        std::array::from_fn(|j| a[j] + w * (b[j] - a[j]) + l * a[j + 3] + r * b[j + 3]);
    let [vx, vy, vz]: V = std::array::from_fn(|j| {
        0.6 * u * (1. - u) * (b[j] - a[j])
            + (1. - u) * (1. - 3. * u) * a[j + 3]
            + u * (3. * u - 2.) * b[j + 3]
    });
    Some((
        [c * x - s * y, s * x + c * y, z],
        [c * vx - s * vy, s * vx + c * vy, vz],
    ))
}
