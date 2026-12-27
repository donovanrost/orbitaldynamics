// Interpolate only dimensionless functions of radial bias and threshold.
// Where a cutoff or a very narrow transition would make the grid unreliable,
// evaluate the original integral instead.
use crate::pointing::{fade, quantile, Pattern};

pub fn cubic(y: &[f64], t: f64) -> f64 {
    -y[0] * t * (t - 1.) * (t - 2.) / 6. + y[1] * (t + 1.) * (t - 1.) * (t - 2.) / 2.
        - y[2] * (t + 1.) * t * (t - 2.) / 2.
        + y[3] * (t + 1.) * t * (t - 1.) / 6.
}

pub struct Tables {
    means: Vec<f64>,
    scale: f64,
    offsets: Vec<f64>,
}
impl Tables {
    pub fn new(beam: &Pattern, s: f64, p: f64, wander: bool) -> Self {
        let mut tables = Self {
            means: vec![],
            scale: 0.,
            offsets: vec![],
        };
        if s == 0. && !wander {
            return tables;
        }
        if beam.aperture() {
            let end = beam.null + 12. * s;
            tables.scale = 2048. / end;
            if end / s < 96. {
                tables.means = (-1..=2050)
                    .map(|i| {
                        beam.mean((i as f64).abs() / tables.scale, s)
                            .max(1e-40)
                            .ln()
                    })
                    .collect();
            }
        }
        if p > 0. {
            // The quantile tends to b plus a normal quantile at high bias.
            // Store the offset on a log1p grid to cover a wide range of b.
            tables.offsets = (-1..=768)
                .map(|i| {
                    let b = (i as f64 / 64.).exp_m1();
                    quantile(b.abs(), p) - b
                })
                .collect();
        }
        tables
    }
    pub fn mean(&self, beam: &Pattern, b: f64, s: f64) -> f64 {
        if self.means.is_empty() {
            return beam.mean(b, s);
        }
        let x = b * self.scale;
        if x >= 2048. {
            return 0.;
        }
        let i = x as usize;
        cubic(&self.means[i..], x - i as f64).exp().min(1.)
    }
    pub fn allocated(&self, beam: &Pattern, b: f64, s: f64, p: f64) -> f64 {
        if b >= beam.null {
            return 0.;
        }
        let r = self.radius(b, s, p);
        if beam.aperture() && (r - beam.null).abs() < 0.001 * s {
            return beam.intensity(s * quantile(b / s, p));
        }
        beam.intensity(r)
    }
    pub fn radius(&self, b: f64, s: f64, p: f64) -> f64 {
        if b == 0. {
            return s * (-2. * p.ln()).sqrt();
        }
        let u = b / s;
        let x = u.ln_1p() * 64.;
        let i = x as usize;
        let q = if i >= 766 || self.offsets.is_empty() {
            quantile(u, p)
        } else {
            u + cubic(&self.offsets[i..], x - i as f64)
        };
        q * s
    }
}

// For independent Poisson variables with means r²/2 and b²/2, the
// probability N_r <= N_b equals Rice survival. Accumulate rank-one
// products once, then interpolate the smooth even extension in b and r.
// The largest mean is below 212, so the omitted Poisson tail beyond 400
// contributes less than 1e-29. Outside this grid use the disk integral.
const GRID: usize = 333;
const STEP: f64 = 16.;
static RICE: std::sync::LazyLock<Vec<[f64; GRID]>> = std::sync::LazyLock::new(|| {
    let mut values = vec![[0.; GRID]; GRID];
    let mu: [f64; GRID] = std::array::from_fn(|i| 0.5 * ((i as f64 - 3.) / STEP).powi(2));
    let mut pmf = mu.map(|x| (-x).exp());
    let mut cdf = pmf;
    for k in 1..=400 {
        for (row, &p) in values.iter_mut().zip(&pmf) {
            if p > 1e-21 {
                for (v, &f) in row.iter_mut().zip(&cdf) {
                    *v += p * f
                }
            }
        }
        for i in 0..GRID {
            pmf[i] *= mu[i] / k as f64;
            cdf[i] += pmf[i];
        }
    }
    values
});
fn weights(t: f64) -> [f64; 8] {
    let mut w = [1.; 8];
    let mut left = 1.;
    let mut right = 1.;
    for i in 0..8 {
        w[i] *= left;
        w[7 - i] *= right;
        left *= (t + 3. - i as f64) / (i + 1) as f64;
        right *= (4. - t - i as f64) / (i + 1) as f64;
    }
    w
}
pub fn survival(b: f64, r: f64) -> f64 {
    if b == 0. || (b - r).abs() >= 10. || b.max(r) >= 20. {
        return fade(b, r);
    }
    let (x, y) = (b * STEP, r * STEP);
    let (i, j) = (x as usize, y as usize);
    let a = weights(x - i as f64);
    let c = weights(y - j as f64);
    let mut value = 0.;
    let rows = &RICE[i..i + 8];
    for (row, w) in rows.iter().zip(a) {
        let mut u = 0.;
        let slice = &row[j..j + 8];
        for k in 0..8 {
            u += slice[k] * c[k]
        }
        value += u * w;
    }
    value.clamp(0., 1.)
}
