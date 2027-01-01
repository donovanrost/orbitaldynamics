// Independent Hamilton basis table. Entries are signed, one-based basis indices.
// Coordinates of group elements are doubled so even the half components are exact.
type D = [i32; 4];
pub fn group() -> [D; 24] {
    core::array::from_fn(|i| {
        if i < 8 {
            let mut q = [0; 4];
            q[i / 2] = if i % 2 == 0 { 2 } else { -2 };
            q
        } else {
            core::array::from_fn(|j| if (i - 8) & (1 << j) == 0 { 1 } else { -1 })
        }
    })
}

pub fn real(q: D) -> [f64; 4] {
    q.map(|x| f64::from(x) * 0.5)
}

pub fn inverse([w, x, y, z]: D) -> D {
    [w, -x, -y, -z]
}

fn multiply(a: D, b: D, conjugate_left: bool) -> (D, [bool; 4]) {
    const BASIS: [[i32; 4]; 4] = [[1, 2, 3, 4], [2, -1, 4, -3], [3, -4, -1, 2], [4, 3, -2, -1]];
    let mut out = [0; 4];
    // An exact zero sum is negative only when every term is negative zero.
    let mut negative_zero = [true; 4];
    for (i, (x, row)) in a.into_iter().zip(BASIS).enumerate() {
        for (y, index) in b.into_iter().zip(row) {
            // Negate the basis term so conjugation also flips a zero input.
            let index = if conjugate_left && i != 0 {
                -index
            } else {
                index
            };
            let k = index.unsigned_abs() as usize - 1;
            out[k] += x * y * index.signum();
            negative_zero[k] &= x * y == 0 && ((x < 0) ^ (y < 0) ^ (index < 0));
        }
    }
    assert!(out.iter().all(|x| x % 2 == 0));
    (out.map(|x| x / 2), negative_zero)
}

pub fn signed_product(a: D, b: D, conjugate_left: bool) -> [f64; 4] {
    let (p, minus) = multiply(a, b, conjugate_left);
    let values = real(p);
    core::array::from_fn(|i| if minus[i] { -0. } else { values[i] })
}

fn product(a: D, b: D) -> D {
    multiply(a, b, false).0
}

pub fn image(q: D) -> [f64; 3] {
    // Conjugation permutes the signed basis axes. Distinct weights expose swaps.
    let mut out = [0.; 3];
    for (axis, weight) in [(2, 1.), (4, 2.), (6, 3.)] {
        let p = product(product(q, group()[axis]), inverse(q));
        assert_eq!(p[0], 0);
        for (v, x) in out.iter_mut().zip(real(p)[1..].iter()) {
            *v += weight * x;
        }
    }
    out
}

pub fn algebra(mul: fn([f64; 4], [f64; 4]) -> [f64; 4], unit: fn([f64; 4]) -> [f64; 4]) {
    let all = group();
    for a in all {
        assert_eq!(unit(real(a)), real(a));
        for b in all {
            assert!(all.contains(&product(a, b)));
            let expected = signed_product(a, b, false);
            let ab = mul(real(a), real(b));
            assert_eq!(
                ab.map(f64::to_bits),
                expected.map(f64::to_bits),
                "{a:?} {b:?}"
            );
            for c in all {
                assert_eq!(mul(ab, real(c)), mul(real(a), mul(real(b), real(c))));
            }
        }
    }
    assert_eq!(mul([2., 0., 0., 0.], [0., 1., 2., 3.]), [0., 2., 4., 6.]);
    assert_eq!(unit([2., 0., 0., 0.]), [1., 0., 0., 0.]);
    assert!(unit([0.; 4]).iter().all(|x| x.is_nan()));
    for x in [1e-200, f64::from_bits(1)] {
        let u = unit([x, 0., 0., 0.]);
        assert_eq!(u[0], f64::INFINITY);
        assert!(u[1..].iter().all(|x| x.is_nan()));
    }
    assert_eq!(unit([f64::MAX, 0., 0., 0.]), [0.; 4]);
    for i in 0..4 {
        for x in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
            let mut q = [0.; 4];
            q[i] = x;
            assert!(unit(q)[i].is_nan());
            let p = mul(q, [1., 0., 0., 0.]);
            for (j, v) in p.into_iter().enumerate() {
                if i == j && x.is_infinite() {
                    assert_eq!(v, x);
                } else {
                    assert!(v.is_nan());
                }
            }
        }
    }
}
