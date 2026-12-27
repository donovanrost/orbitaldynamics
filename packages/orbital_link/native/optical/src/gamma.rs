// Unit-mean gamma-gamma intensity. In log space the product becomes
// a convolution. Scale by sqrt(log(1+SI)) to resolve even the weak limit
// on the same mesh, with no special case for equal gamma shapes.
use crate::channel::integral;

const STEP: f64 = 0.1;
// The limiting small-scale shape is about one. Keep its exponential
// left tail well below the smallest split allocation (5e-10).
const LEFT: usize = 420;
const LEN: usize = LEFT + 81;
const STRIDE: usize = 16;

struct Row {
    cdf: Vec<f64>,
    pdf: Vec<f64>,
    centered: Vec<f64>,
    quantile: f64,
}
pub struct Grid {
    rows: Vec<Row>,
    stride: f64,
    jitter: f64,
}
pub struct Law<'a> {
    rows: &'a [Row],
    weights: [f64; 4],
    scale: f64,
    jitter: f64,
}

// Lagrange weights for nodes -1,0,1,2.
fn weights(t: f64) -> [f64; 4] {
    let a = t * (t - 1.) / 6.;
    let b = (t + 1.) * (t - 2.) / 2.;
    [a * (2. - t), b * (t - 1.), -b * t, a * (t + 1.)]
}
fn dot(w: [f64; 4], v: &[f64]) -> f64 {
    w[0] * v[0] + w[1] * v[1] + w[2] * v[2] + w[3] * v[3]
}
fn position(x: f64, n: usize) -> (usize, [f64; 4]) {
    let i = (x as usize).clamp(1, n - 3);
    (i - 1, weights(x - i as f64))
}

// For shape 1/v the log-density relative to its mode is
// (x - expm1(x))/v. Avoid cancellation for very weak fluctuations.
fn density(x: f64, v: f64) -> f64 {
    let loss = if x.abs() < 1e-4 {
        x * x * (0.5 + x * (1. / 6. + x / 24.))
    } else {
        x.exp_m1() - x
    };
    (-loss / v).exp()
}

fn convolution(large: f64, small: f64, scale: f64) -> Vec<f64> {
    let wide = large.max(small).exp_m1();
    let narrow = large.min(small).exp_m1();
    let h = STEP * scale;
    let mut out = vec![0.; LEN];
    // Sample the narrower density at no more than 0.25 of its
    // characteristic width. Each residue class reuses a shifted copy
    // of the wider density, so the inner loop only multiplies and adds.
    // Once the variance ratio drops below 1e-6 the narrow factor
    // changes the standardized CDF by less than the mesh error.
    let negligible = narrow <= wide * 1e-6;
    let parts = if negligible {
        1
    } else {
        (h / (0.25 * narrow.sqrt())).ceil() as usize
    };
    for part in 0..parts {
        let offset = part as f64 / parts as f64;
        let count = (9. * narrow.sqrt() / h).ceil() as usize + 1;
        let left = (42. * narrow.sqrt() / h).ceil() as usize + 1;
        let base: Vec<_> = (0..LEN + count + left)
            .map(|i| density((i as f64 - (LEFT + count) as f64 - offset) * h, wide))
            .collect();
        if negligible {
            out.copy_from_slice(&base[count..count + LEN]);
            break;
        }
        for i in -(left as isize)..=count as isize {
            let w = density((i as f64 + offset) * h, narrow);
            if w < 1e-16 {
                continue;
            }
            let start = (count as isize - i) as usize;
            for (a, b) in out.iter_mut().zip(&base[start..start + LEN]) {
                *a += w * b;
            }
        }
    }
    let norm = STEP * out.iter().sum::<f64>();
    for x in &mut out {
        *x /= norm;
    }
    out
}

// For a centered Gaussian, log pointing loss is exponential with mean j.
// Integrate a cubic interpolant of F(z+t) against that exponential, one
// interval at a time. Moments use a convergent series near zero.
fn centered(cdf: &[f64], rate: f64) -> Vec<f64> {
    let decay = (-rate).exp();
    let mut m = [0.; 4];
    m[0] = -(-rate).exp_m1();
    for k in 1..4 {
        if rate < 1. {
            let mut term = rate / (k + 1) as f64;
            for i in 1..=18 {
                m[k] += term;
                term *= -rate * (k + i) as f64 / ((k + i + 1) * i) as f64;
            }
        } else {
            m[k] = k as f64 * m[k - 1] / rate - decay;
        }
    }
    let [a, b, c, d] = m;
    let w = [
        (-2. * b + 3. * c - d) / 6.,
        a - b / 2. - c + d / 2.,
        b + c / 2. - d / 2.,
        (d - b) / 6.,
    ];
    let mut out = vec![1.; LEN];
    for i in (1..LEN - 2).rev() {
        out[i] = decay * out[i + 1] + dot(w, &cdf[i - 1..]);
    }
    out[0] = decay * out[1];
    out
}
impl Row {
    fn new((large, small): (f64, f64), prob: f64, j: f64) -> Self {
        let scale = (large + small).sqrt();
        let pdf = convolution(large, small, scale);
        let mut cdf = vec![0.; LEN];
        for i in 2..LEN - 1 {
            cdf[i] =
                cdf[i - 1] + STEP / 24. * (13. * (pdf[i - 1] + pdf[i]) - pdf[i - 2] - pdf[i + 1]);
        }
        cdf[LEN - 1] = 1.;
        let mut lo = 0.;
        let mut hi = (LEN - 1) as f64;
        for _ in 0..40 {
            let x = (lo + hi) / 2.;
            let (i, w) = position(x, LEN);
            if dot(w, &cdf[i..]) < prob {
                lo = x
            } else {
                hi = x
            }
        }
        let centered = if j > 0. {
            centered(&cdf, STEP * scale / j)
        } else {
            vec![]
        };
        Self {
            pdf,
            cdf,
            centered,
            quantile: (lo - LEFT as f64) * STEP,
        }
    }
}
impl Grid {
    pub fn new(n: usize, at: impl Fn(usize) -> (f64, f64), prob: f64, jitter: f64) -> Self {
        let last = (n - 1).div_ceil(STRIDE);
        let stride = (n - 1) as f64 / last as f64;
        let rows = (0..=last)
            .map(|i| {
                let x = i as f64 * stride;
                let k = (x as usize).min(n - 2);
                let t = x - k as f64;
                let (a, b) = at(k);
                let (c, d) = at(k + 1);
                Row::new((a + t * (c - a), b + t * (d - b)), prob, jitter)
            })
            .collect();
        Self {
            rows,
            stride,
            jitter,
        }
    }
    pub fn sample(&self, x: f64, scale: f64) -> Law<'_> {
        let (i, weights) = position(x / self.stride, self.rows.len());
        Law {
            rows: &self.rows[i..i + 4],
            weights,
            scale,
            jitter: self.jitter,
        }
    }
}
impl Law<'_> {
    fn interpolate(&self, f: impl Fn(&Row) -> f64) -> f64 {
        self.rows
            .iter()
            .zip(self.weights)
            .map(|(row, w)| w * f(row))
            .sum()
    }
    pub fn fade(&self) -> f64 {
        (self.scale * self.interpolate(|row| row.quantile)).exp()
    }
    pub fn cdf(&self, log_t: f64, center: bool) -> f64 {
        let x = log_t / self.scale / STEP + LEFT as f64;
        if x >= (LEN - 1) as f64 {
            return 1.;
        }
        if x < 0. {
            return if center {
                self.interpolate(|row| row.centered[0])
                    * ((log_t + LEFT as f64 * STEP * self.scale) / self.jitter).exp()
            } else {
                0.
            };
        }
        let (i, w) = position(x, LEN);
        self.interpolate(|row| {
            let table = if center { &row.centered } else { &row.cdf };
            dot(w, &table[i..])
        })
        .clamp(0., 1.)
    }
    // Restrict the integral to the Rice transition. Outside ±9 sigma
    // the conditional outage is effectively one or zero.
    pub fn integrate(&self, bounds: [f64; 3], rice: impl Fn(f64) -> f64) -> f64 {
        let mut sum = self.cdf(bounds[0], false);
        let z = bounds.map(|x| (x / self.scale).clamp(-26., 8.));
        for pair in z.windows(2) {
            let n = ((pair[1] - pair[0]) / 1.25).ceil() as usize;
            if n == 0 {
                continue;
            }
            let h = (pair[1] - pair[0]) / n as f64;
            for i in 0..n {
                let a = pair[0] + i as f64 * h;
                sum += integral(a, a + h, |u| {
                    let (i, w) = position(u / STEP + LEFT as f64, LEN);
                    self.interpolate(|row| dot(w, &row.pdf[i..])) * rice(u * self.scale)
                });
            }
        }
        sum.clamp(0., 1.)
    }
}
