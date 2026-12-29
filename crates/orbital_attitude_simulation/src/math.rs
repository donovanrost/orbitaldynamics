pub use orbital_trajectory::{dot, V};
pub type Q = [f64; 4];
pub type M = [V; 3];
pub const ZERO: V = [0.; 3];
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

#[cfg(test)]
#[path = "../../orbital_attitude_control/tests/support/rotations.rs"]
mod rotations;

#[cfg(test)]
#[test]
fn rotation_contract() {
    use rotations::{algebra, group, image, real};
    algebra(product, |q| unit(q).0);
    let v = [1., 2., 3.];
    for a in group() {
        let q = real(a);
        assert_eq!(rotate(q, v), image(a));
        assert_eq!(rotate(q.map(|x| -x), v), image(a));
        assert_eq!(rotate(conj(q), rotate(q, v)), v);
        for b in group() {
            assert_eq!(
                rotate(product(q, real(b)), v),
                rotate(q, rotate(real(b), v))
            );
        }
    }
    let h = std::f64::consts::FRAC_1_SQRT_2;
    let z = rotate([h, 0., 0., h], [1., 0., 0.]);
    assert!(z[0].abs() <= f64::EPSILON && (z[1] - 1.).abs() <= f64::EPSILON && z[2] == 0.);
    // The yz block is [[-7,-24],[24,-7]] / 25. Bits below pin rounding separately.
    let r = rotate([0.6, 0.8, 0., 0.], [0.1, -0.3, 0.7]);
    for (x, y) in r.into_iter().zip([0.1, -0.588, -0.484]) {
        assert!((x - y).abs() <= 2. * f64::EPSILON);
    }
    assert_eq!(
        r.map(f64::to_bits),
        [0x3fb999999999999a, 0xbfe2d0e560418936, 0xbfdef9db22d0e560]
    );
}
