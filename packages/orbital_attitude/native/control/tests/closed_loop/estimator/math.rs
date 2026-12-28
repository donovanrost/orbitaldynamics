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
    a.map(|row| b.map(|col| dot(row, col)))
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
pub fn factor<const N: usize>(mut a: Matrix<N, N>) -> Option<Matrix<N, N>> {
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
                v.sqrt()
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
fn inject(q: Quaternion, v: Vector) -> Quaternion {
    let t = dot(v, v).sqrt();
    let (s, c) = (0.5 * t).sin_cos();
    let [x, y, z] = v.map(|x| x * if t == 0. { 0.5 } else { s / t });
    let a = product(q, [c, x, y, z]);
    let n = dot(a, a).sqrt();
    a.map(|x| x / n)
}
fn skew([x, y, z]: Vector) -> Matrix<3, 3> {
    [[0., -z, y], [z, 0., -x], [-y, x, 0.]]
}
fn id(i: usize, j: usize) -> f64 {
    f64::from(i == j)
}

impl State {
    pub fn predict(&self, mid: Vector) -> Self {
        // Tick enforces a one-second step, so rate and rotation vector coincide numerically.
        let v = from_fn(|i| mid[i] - self.bias[i]);
        let u = dot(v, v);
        // Rodrigues and the right Jacobian. Series avoid cancellation at rest.
        let (a, b, c) = if u < 1e-6 {
            (
                1. - u / 6. + u * u / 120.,
                0.5 - u / 24. + u * u / 720.,
                1. / 6. - u / 120. + u * u / 5040.,
            )
        } else {
            let t = u.sqrt();
            let (s, h) = t.sin_cos();
            (s / t, (1. - h) / u, (1. - s / t) / u)
        };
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
                p[i][j] = fp[i][j];
                p[j][i] = fp[i][j];
            }
        }
        for i in 0..3 {
            for j in 0..3 {
                p[i][j] = dot(fp[i], f[j]) + RATE * RATE * dot(jr[i], jr[j]);
            }
        }
        Self {
            q: inject(self.q, v),
            bias: self.bias,
            p: symmetric(p),
        }
    }
    pub fn update(&mut self, q: Quaternion) -> Option<f64> {
        let [w, x, y, z] = self.q;
        let [d, x, y, z] = product([w, -x, -y, -z], q);
        let r = [x, y, z].map(|v| if d < 0. { -2. * v } else { 2. * v });
        let mut l = factor::<3>(from_fn(|i| {
            from_fn(|j| self.p[i][j] + id(i, j) * ANGLE * ANGLE)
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
        self.q = inject(self.q, delta);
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
                p[i][j] += ANGLE * ANGLE * dot(gk[i], gk[j]);
            }
        }
        self.p = symmetric(p);
        Some(nis)
    }
}
