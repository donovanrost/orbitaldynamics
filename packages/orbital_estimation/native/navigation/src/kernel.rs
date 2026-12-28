use super::{Fix, Matrix, Prior, Report, Sqrt, State, Status::*, valid};

// Six rows, each containing a state component and the corresponding row of Φ.
type Flow = [[f64; 7]; 6];
type Array = [[f64; 12]; 12];

/// The first RK stage remains live while the other storage becomes the QR array.
pub struct Scratch {
    pub(super) flow: Flow,
    work: Array,
}
impl Default for Scratch {
    fn default() -> Self {
        Self {
            flow: [[0.; 7]; 6],
            work: [[0.; 12]; 12],
        }
    }
}

#[derive(Clone, Copy)]
pub(super) struct Profile {
    pub period: i64,
    pub edit: bool,
    pub(super) steps: usize,
    h: f64,
    half: f64,
    sixth: f64,
    mu: f64,
    zonal: f64,
    pub(super) noise: [f64; 3],
}
fn index(i: usize, j: usize) -> usize {
    i * (i + 1) / 2 + j
}

impl Profile {
    pub fn new<S: Sqrt>(t: f64, steps: usize, q: f64, mu: f64, j2: f64) -> Self {
        let h = t / steps as f64;
        let a = S::sqrt(q * t * t * t / 3.);
        let b = q * t * t / (2. * a);
        Self {
            period: (t * 1e9) as i64,
            edit: true,
            steps,
            h,
            half: h / 2.,
            sixth: h / 6.,
            mu,
            zonal: 1.5 * j2 * 6378.1363 * 6378.1363,
            noise: [a, b, S::sqrt(q * t - b * b)],
        }
    }

    fn rhs<S: Sqrt>(&self, y: &Flow, d: &mut Flow) {
        let r = [y[0][0], y[1][0], y[2][0]];
        let [x, y0, z] = r;
        let s = x * x + y0 * y0 + z * z;
        let inv = 1. / s;
        let k = self.mu * inv / S::sqrt(s);
        let j = self.zonal * inv;
        let u = 5. * z * z * inv;
        for i in 0..3 {
            d[i] = y[i + 3];
            let c = if i == 2 { 3. } else { 1. };
            d[i + 3][0] = k * r[i] * (j * (u - c) - 1.);
            // Hessian of the positive potential. The two z cross terms are symmetric.
            let mut g = [0.; 3];
            for m in 0..3 {
                let cm = if m == 2 { 3. } else { 1. };
                let diagonal = if i == m { j * (u - c) - 1. } else { 0. };
                g[m] =
                    k * (diagonal + r[i] * r[m] * inv * (3. + j * (5. * (c + cm - 1.) - 7. * u)));
            }
            for col in 1..7 {
                d[i + 3][col] = g[0] * y[0][col] + g[1] * y[1][col] + g[2] * y[2][col];
            }
        }
    }

    pub(super) fn integrate<S: Sqrt>(&self, x: &State, s: &mut Scratch) {
        let y = &mut s.flow;
        for i in 0..6 {
            y[i] = [0.; 7];
            y[i][0] = x[i];
            y[i][i + 1] = 1.;
        }
        let (buffers, _) = s.work.as_flattened_mut().as_chunks_mut::<7>();
        let (stages, _) = buffers.as_chunks_mut::<6>();
        const { assert!(size_of::<Array>() >= 3 * size_of::<Flow>()) };
        let [stage, d, sum, ..] = stages else {
            unreachable!()
        };
        for _ in 0..self.steps {
            self.rhs::<S>(y, d);
            *sum = *d;
            for dt in [self.half, self.half, self.h] {
                for i in 0..6 {
                    for m in 0..7 {
                        stage[i][m] = y[i][m] + dt * d[i][m];
                    }
                }
                self.rhs::<S>(stage, d);
                let weight = if dt == self.h { 1. } else { 2. };
                for i in 0..6 {
                    for m in 0..7 {
                        sum[i][m] += weight * d[i][m];
                    }
                }
            }
            for i in 0..6 {
                for m in 0..7 {
                    y[i][m] += self.sixth * sum[i][m];
                }
            }
        }
    }

    pub fn predict<S: Sqrt>(&self, p: &mut Prior, s: &mut Scratch) -> bool {
        self.integrate::<S>(&p.state, s);
        let a = &mut s.work;
        let [rr, vr, vv] = self.noise;
        for (i, row) in a.iter_mut().take(6).enumerate() {
            *row = [0.; 12];
            for (j, v) in row.iter_mut().take(6).enumerate() {
                for k in j..6 {
                    *v += s.flow[i][k + 1] * p.factor[index(k, j)];
                }
            }
            row[6 + i] = if i < 3 { rr } else { vv };
            if i >= 3 {
                row[3 + i] = vr;
            }
        }
        if !lower::<S, 6>(a) {
            return false;
        }
        commit(p, a, 0, core::array::from_fn(|i| s.flow[i][0]))
    }

    pub fn correct<S: Sqrt>(&self, p: &mut Prior, f: &Fix, s: &mut Scratch) -> Report {
        let a = &mut s.work;
        *a = [[0.; 12]; 12];
        if !cholesky::<S>(&f.covariance, a) {
            return NonSpdCovariance.into();
        }
        for i in 0..6 {
            for j in 0..=i {
                let l = p.factor[index(i, j)];
                a[i][6 + j] = l;
                a[6 + i][6 + j] = l;
            }
        }
        if !lower::<S, 12>(a) {
            return NumericalError.into();
        }
        let mut w = [0.; 6];
        let mut nis = 0.;
        for i in 0..6 {
            let mut b = f.value[i] - p.state[i];
            for (j, &v) in w.iter().take(i).enumerate() {
                b -= a[i][j] * v;
            }
            // An overflowing subtraction alone does not prove a gate miss:
            // a large pivot can still yield a small whitened residual. Retry
            // that row with headroom for both inputs and five products.
            w[i] = if !b.is_finite() && !gated(nis) {
                let mut scaled = f.value[i] / 64. - p.state[i] / 64.;
                for (j, &v) in w.iter().take(i).enumerate() {
                    scaled -= (a[i][j] / 64.) * v;
                }
                (scaled / a[i][i]) * 64.
            } else {
                b / a[i][i]
            };
            nis += w[i] * w[i];
        }
        if !nis.is_finite() {
            if !self.edit {
                return NumericalError.into();
            }
            nis = f64::INFINITY;
        }
        let status = if self.edit && gated(nis) {
            InnovationGate
        } else {
            let mut x = p.state;
            for i in 0..6 {
                let mut dx = 0.;
                for (j, &v) in w.iter().enumerate() {
                    dx += a[i + 6][j] * v;
                }
                x[i] += dx;
            }
            if commit(p, a, 6, x) {
                Accepted
            } else {
                NumericalError
            }
        };
        Report {
            status,
            nis: Some(nis),
        }
    }
}
fn gated(nis: f64) -> bool {
    nis > 20.06
}

fn commit(p: &mut Prior, a: &Array, start: usize, x: State) -> bool {
    let mut l = [0.; 21];
    for i in 0..6 {
        for j in 0..=i {
            l[index(i, j)] = a[start + i][start + j];
        }
    }
    if !valid(&l) || !x.iter().all(|v| v.is_finite()) {
        return false;
    }
    p.state = x;
    p.factor = l;
    true
}

fn cholesky<S: Sqrt>(r: &Matrix, a: &mut Array) -> bool {
    for i in 0..6 {
        for j in 0..=i {
            if r[i][j] != r[j][i] {
                return false;
            }
            let mut v = r[i][j];
            for k in 0..j {
                v -= a[i][k] * a[j][k];
            }
            if !v.is_finite() {
                return false;
            }
            a[i][j] = if i == j {
                if v <= 0. {
                    return false;
                }
                S::sqrt(v)
            } else {
                v / a[j][j]
            };
        }
    }
    true
}

// Right reflectors leave LLᵀ invariant. Scale each active row before taking
// its norm, choose the non-cancelling sign, then flip the resulting column.
fn lower<S: Sqrt, const N: usize>(a: &mut Array) -> bool {
    for i in 0..N {
        let (head, tail) = a.split_at_mut(i + 1);
        let v = &mut head[i];
        let mut scale = 0_f64;
        for &x in &v[i..] {
            scale = scale.max(x.abs());
        }
        if scale == 0. || !scale.is_finite() {
            return false;
        }
        let mut sum = 0.;
        for x in &mut v[i..] {
            *x /= scale;
            sum += *x * *x;
        }
        let norm = S::sqrt(sum);
        let sign = 1_f64.copysign(v[i]);
        v[i] += sign * norm;
        let beta = 1. / (norm * v[i].abs());
        for row in tail.iter_mut().take(N - i - 1) {
            let mut dot = 0.;
            for j in i..12 {
                dot += v[j] * row[j];
            }
            let t = dot * beta;
            for j in i..12 {
                row[j] -= t * v[j];
            }
            row[i] *= -sign;
        }
        v[i] = scale * norm;
        if !v[i].is_finite() || v[i] <= 0. {
            return false;
        }
    }
    true
}

#[cfg(test)]
#[test]
fn equality_is_accepted() {
    assert!(!gated(20.06));
    assert!(gated(20.06_f64.next_up()));
}
