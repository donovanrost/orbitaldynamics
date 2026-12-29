pub(crate) use orbital_foundation_rotation::{Quaternion as Q, Vector3 as V};
pub const ZERO: V = V::ZERO;
pub fn norm(a: V) -> f64 {
    a.dot(a).sqrt()
}
pub type M = [[f64; 3]; 3];
pub fn vec3(a: &[f64]) -> V {
    V([a[0], a[1], a[2]])
}
pub fn q4(a: &[f64]) -> Q {
    Q([a[0], a[1], a[2], a[3]])
}
pub fn mv(m: M, a: V) -> V {
    V(m.map(|r| V(r).dot(a)))
}

// Initial samples are checked by the plan. Projected stages retain IEEE
// exceptions until the existing geometry, solver and output checks.
pub fn rotate(Q([w, x, y, z]): Q, v: V) -> V {
    v + V([x, y, z]).rotation_term(w, v)
}

#[cfg(test)]
#[path = "../../orbital_attitude_control/tests/support/rotations.rs"]
mod rotations;

#[cfg(test)]
#[test]
fn rotation_contract() {
    use rotations::{algebra, group, image, real};
    let product = |a, b| Q(a).product(Q(b)).0;
    let rotate = |q, v| rotate(Q(q), V(v)).0;
    algebra(product, |q| Q(q).normalize_with(f64::sqrt).0 .0);
    let v = [1., 2., 3.];
    for a in group() {
        let q = real(a);
        assert_eq!(rotate(q, v), image(a));
        assert_eq!(rotate(q.map(|x| -x), v), image(a));
        assert_eq!(rotate(Q(q).conjugate().0, rotate(q, v)), v);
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
