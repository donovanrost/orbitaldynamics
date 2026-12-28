//! Small dense operations. The update solves against the innovation factor
//! and keeps both terms of the Joseph covariance through the frame reset.
use super::*;
pub type Matrix<const R: usize, const C: usize> = [[f64; C]; R];
pub type Cov = Matrix<6, 6>;

fn dot<const N: usize>(a: [f64; N], b: [f64; N]) -> f64 {
    a.into_iter().zip(b).map(|(x, y)| x * y).sum()
}
fn abt<const R: usize, const C: usize, const N: usize>(
    a: &Matrix<R, N>,
    b: &Matrix<C, N>,
) -> Matrix<R, C> {
    // Index both inputs to avoid consuming nested arrays in the update.
    from_fn(|i| from_fn(|j| dot(a[i], b[j])))
}
fn transform<const N: usize>(a: &Matrix<N, N>, p: &Matrix<N, N>) -> Matrix<N, N> {
    abt(&abt(a, p), a)
}
fn symmetric(mut p: Cov) -> Cov {
    for i in 0..6 {
        for j in 0..i {
            p[i][j] = 0.5 * (p[i][j] + p[j][i]);
            p[j][i] = p[i][j];
        }
    }
    p
}
pub fn factor<S: Sqrt, const N: usize>(mut a: Matrix<N, N>) -> Option<Matrix<N, N>> {
    for i in 0..N {
        for j in 0..=i {
            let mut v = a[i][j];
            for k in 0..j {
                v -= a[i][k] * a[j][k];
            }
            a[i][j] = if i == j {
                if !(v > 0. && v.is_finite()) {
                    return None;
                }
                S::sqrt(v)
            } else {
                v / a[j][j]
            };
        }
    }
    Some(a)
}
fn solve(l: &Matrix<3, 3>, mut b: Vector) -> Vector {
    for i in 0..3 {
        for j in 0..i {
            b[i] -= l[i][j] * b[j];
        }
        b[i] *= l[i][i];
    }
    for i in (0..3).rev() {
        for j in i + 1..3 {
            b[i] -= l[j][i] * b[j];
        }
        b[i] *= l[i][i];
    }
    b
}
pub fn product([w, x, y, z]: Quaternion, [a, b, c, d]: Quaternion) -> Quaternion {
    [
        w * a - x * b - y * c - z * d,
        w * b + x * a + y * d - z * c,
        w * c - x * d + y * a + z * b,
        w * d + x * c - y * b + z * a,
    ]
}
// Alternating series through squared-angle power six, |angle| <= 1/4.
// The first omitted term is at most (1/4)^14 / 14! before rounding.
fn inject<S: Sqrt>(q: Quaternion, v: Vector) -> Option<Quaternion> {
    let u = dot(v, v);
    if !(0. ..=0.0625).contains(&u) {
        return None;
    }
    let c = 1.0
        + u * (-0.125
            + u * (0.0026041666666666665
                + u * (-2.170138888888889e-05
                    + u * (9.68812003968254e-08
                        + u * (-2.691144455467372e-10 + u * (5.096864498991235e-13))))));
    let scale = 0.5
        + u * (-0.020833333333333332
            + u * (0.00026041666666666666
                + u * (-1.5500992063492063e-06
                    + u * (5.382288910934745e-09
                        + u * (-1.2232474797578965e-11 + u * (1.9603324996120133e-14))))));
    let [x, y, z] = v.map(|x| x * scale);
    let a = product(q, [c, x, y, z]);
    let n = S::sqrt(dot(a, a));
    Some(a.map(|x| x / n))
}
fn skew([x, y, z]: Vector) -> Matrix<3, 3> {
    [[0., -z, y], [z, 0., -x], [-y, x, 0.]]
}
fn id(i: usize, j: usize) -> f64 {
    f64::from(i == j)
}

impl State {
    pub fn predict<S: Sqrt>(&self, mid: Vector, cfg: Config) -> Option<Self> {
        // Tick enforces a one-second step, so rate and rotation vector coincide numerically.
        let v = from_fn(|i| mid[i] - self.bias[i]);
        let u = dot(v, v);
        // Rodrigues and the right Jacobian. Series avoid cancellation at rest.
        let q = inject::<S>(self.q, v)?;
        let a = 1.0
            + u * (-0.16666666666666666
                + u * (0.008333333333333333
                    + u * (-0.0001984126984126984
                        + u * (2.7557319223985893e-06
                            + u * (-2.505210838544172e-08 + u * (1.6059043836821613e-10))))));
        let b = 0.5
            + u * (-0.041666666666666664
                + u * (0.001388888888888889
                    + u * (-2.48015873015873e-05
                        + u * (2.755731922398589e-07
                            + u * (-2.08767569878681e-09 + u * (1.1470745597729725e-11))))));
        let c = 0.16666666666666666
            + u * (-0.008333333333333333
                + u * (0.0001984126984126984
                    + u * (-2.7557319223985893e-06
                        + u * (2.505210838544172e-08
                            + u * (-1.6059043836821613e-10 + u * (7.647163731819816e-13))))));
        let walk = cfg.walk * cfg.walk;
        let k = skew(v);
        let mut f = [[0.; 6]; 3];
        let mut jr = [[0.; 3]; 3];
        for i in 0..3 {
            for j in 0..3 {
                let k2 = v[i] * v[j] - id(i, j) * u;
                jr[i][j] = id(i, j) - b * k[i][j] + c * k2;
                f[i][j] = id(i, j) - a * k[i][j] + b * k2;
                f[i][j + 3] = -jr[i][j];
            }
        }
        // The bias rows of the transition are identity.
        let fp = abt(&f, &self.p);
        let mut p = self.p;
        for i in 0..3 {
            for j in 3..6 {
                p[i][j] = fp[i][j] - id(i, j - 3) * walk * 0.5;
                p[j][i] = p[i][j];
            }
        }
        for i in 0..3 {
            for j in 0..3 {
                p[i][j] = dot(fp[i], f[j])
                    + cfg.rate * cfg.rate * dot(jr[i], jr[j])
                    + id(i, j) * walk / 3.;
            }
        }
        for (i, row) in p.iter_mut().enumerate().skip(3) {
            row[i] += walk;
        }
        Some(Self {
            q,
            bias: self.bias,
            p: symmetric(p),
        })
    }
    pub(super) fn update<S: Sqrt>(&mut self, q: Quaternion, cfg: Config) -> Option<f64> {
        let [w, x, y, z] = self.q;
        let [d, x, y, z] = product([w, -x, -y, -z], q);
        let r = [x, y, z].map(|v| if d < 0. { -2. * v } else { 2. * v });
        let mut l = factor::<S, 3>(from_fn(|i| {
            from_fn(|j| self.p[i][j] + id(i, j) * cfg.angle[i] * cfg.angle[i])
        }))?;
        // Reuse the same three reciprocals for all seven right-hand sides.
        for (i, row) in l.iter_mut().enumerate() {
            row[i] = row[i].recip();
        }
        let nis = dot(r, solve(&l, r));
        if nis > GATE {
            return Some(nis);
        }
        let gain = self.p.map(|row| solve(&l, [row[0], row[1], row[2]]));
        let dx = gain.map(|row| dot(row, r));
        let delta = [dx[0], dx[1], dx[2]];
        self.q = inject::<S>(self.q, delta)?;
        self.bias = from_fn(|i| self.bias[i] + dx[i + 3]);
        // Fold reset G into both Joseph factors: G - (GK)H and GK.
        let k = skew(delta);
        let reset = |i: usize, j: usize| id(i, j) - if i < 3 && j < 3 { 0.5 * k[i][j] } else { 0. };
        let mut gk = gain;
        for (i, row) in gk.iter_mut().take(3).enumerate() {
            for (j, value) in row.iter_mut().enumerate() {
                *value = (0..3).map(|h| reset(i, h) * gain[h][j]).sum();
            }
        }
        let a: Cov = from_fn(|i| from_fn(|j| reset(i, j) - if j < 3 { gk[i][j] } else { 0. }));
        let mut p = transform(&a, &self.p);
        for i in 0..6 {
            for j in 0..6 {
                p[i][j] += (0..3)
                    .map(|k| cfg.angle[k] * cfg.angle[k] * gk[i][k] * gk[j][k])
                    .sum::<f64>();
            }
        }
        self.p = symmetric(p);
        Some(nis)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    struct Host;
    impl Sqrt for Host {
        fn sqrt(x: f64) -> f64 {
            x.sqrt()
        }
    }
    #[test]
    fn covariance_products_preserve_scalar_order() {
        let a: Cov = from_fn(|i| from_fn(|j| 1. / (i + j + 1) as f64));
        let b: Cov = from_fn(|i| from_fn(|j| (i as f64 - j as f64) / 7.));
        let result = abt(&a, &b);
        for (row, actual) in a.iter().zip(result) {
            for (col, x) in b.iter().zip(actual) {
                let expected = row.iter().zip(col).fold(0., |s, (u, v)| s + u * v);
                assert_eq!(x.to_bits(), expected.to_bits());
            }
        }
    }

    #[test]
    fn rotation_domain() {
        for i in 0..=4096 {
            let t = i as f64 / 16384.;
            let q = inject::<Host>([1., 0., 0., 0.], [t, 0., 0.]).unwrap();
            assert!((q[0] - (t / 2.).cos()).abs() < 4e-16 && (q[1] - (t / 2.).sin()).abs() < 2e-16);
        }
        for x in [0.25_f64.next_up(), f64::NAN, f64::INFINITY] {
            assert!(State::default()
                .predict::<Host>([x, 0., 0.], Config::default())
                .is_none());
        }
    }
}
