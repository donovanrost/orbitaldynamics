use super::{norm, V};
fn add(a: V, b: V, h: f64) -> V {
    std::array::from_fn(|i| a[i] + b[i] * h)
}
fn acceleration(r: V, mu: f64, zonal: f64) -> V {
    let d = norm(r);
    // Gravity uses :math.pow, not repeated multiplication.
    let pm = -mu / d.powf(std::hint::black_box(3.0));
    let k = zonal / d.powf(std::hint::black_box(5.0));
    let q = 5.0 * (r[2] * r[2] / (d * d));
    std::array::from_fn(|i| r[i] * pm + k * r[i] * (q - if i == 2 { 3.0 } else { 1.0 }))
}
pub(super) fn position(r: V, v: V, h: f64, mu: f64, zonal: f64) -> V {
    if h <= 1e-12 {
        return r;
    }
    let half = h / 2.0;
    let v2 = add(v, acceleration(r, mu, zonal), half);
    let v3 = add(v, acceleration(add(r, v, half), mu, zonal), half);
    let v4 = add(v, acceleration(add(r, v2, half), mu, zonal), h);
    // Only the velocity update would need the fourth acceleration.
    std::array::from_fn(|i| r[i] + (v[i] + v2[i] * 2.0 + v3[i] * 2.0 + v4[i]) * (h / 6.0))
}
