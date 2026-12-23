pub use orbital_trajectory::{dot, V};
pub type Q = [f64; 4];
pub type M = [V; 3];
pub type Triple = (f64, f64, f64);
pub const ZERO: V = [0.; 3];
pub fn v(t: Triple) -> V {
    [t.0, t.1, t.2]
}
pub fn vec3(a: &[f64]) -> V {
    [a[0], a[1], a[2]]
}
pub fn q4(a: &[f64]) -> Q {
    [a[0], a[1], a[2], a[3]]
}
pub fn add(a: V, b: V) -> V {
    [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
}
pub fn sub(a: V, b: V) -> V {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}
pub fn mul(a: V, x: f64) -> V {
    a.map(|e| e * x)
}
pub fn cross([a, b, c]: V, [x, y, z]: V) -> V {
    [b * z - c * y, c * x - a * z, a * y - b * x]
}
pub fn norm(a: V) -> f64 {
    dot(a, a).sqrt()
}
pub fn mv(m: M, a: V) -> V {
    m.map(|r| dot(r, a))
}
pub fn conj([a, b, c, d]: Q) -> Q {
    [a, -b, -c, -d]
}
pub fn product([a, b, c, d]: Q, [w, x, y, z]: Q) -> Q {
    [
        a * w - b * x - c * y - d * z,
        a * x + b * w + c * z - d * y,
        a * y - b * z + c * w + d * x,
        a * z + b * y - c * x + d * w,
    ]
}
pub fn unit(q: Q) -> (Q, f64) {
    let n = q.iter().map(|x| x * x).sum::<f64>().sqrt();
    (q.map(|x| x / n), (n - 1.).abs())
}
pub fn rotate([w, x, y, z]: Q, a: V) -> V {
    let u = [x, y, z];
    let c = cross(u, a);
    add(a, mul(add(mul(c, w), cross(u, c)), 2.))
}
