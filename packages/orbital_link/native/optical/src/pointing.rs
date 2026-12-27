use std::f64::consts::{PI, SQRT_2};
use std::sync::LazyLock;

pub fn db(power: f64) -> f64 {
    10.0 * power.max(1e-30).log10()
}

// Gauss-Legendre rule on [0,1], shared by the pupil and normal integrals.
static RULE: LazyLock<Vec<(f64, f64)>> = LazyLock::new(|| {
    let n = 48;
    (0..n)
        .map(|i| {
            let mut x = (PI * (i as f64 + 0.75) / (n as f64 + 0.5)).cos();
            let mut d = 0.;
            for _ in 0..8 {
                let (mut a, mut b) = (1., x);
                for j in 2..=n {
                    let k = j as f64;
                    (a, b) = (b, ((2. * k - 1.) * x * b - (k - 1.) * a) / k);
                }
                d = n as f64 * (a - x * b) / (1. - x * x);
                x -= b / d;
            }
            ((x + 1.) / 2., 1. / ((1. - x * x) * d * d))
        })
        .collect()
});
fn integral(f: impl Fn(f64) -> f64) -> f64 {
    RULE.iter().map(|&(x, w)| w * f(x)).sum()
}

// Condition on |Y|. For small disks y=r sin(t) removes the square-root
// singularity at the rim. Integrate the two outside normal tails directly.
pub fn fade(b: f64, r: f64) -> f64 {
    if r <= 0. || b - r >= 10. {
        return 1.;
    }
    if r - b >= 10. {
        return 0.;
    }
    if b == 0. {
        return (-0.5 * r * r).exp();
    }
    let edge = r.min(11.);
    let tail = libm::erfc(edge / SQRT_2);
    let p = integral(|u| {
        let (y, j) = if r <= 12. {
            let (s, c) = (u * PI / 2.).sin_cos();
            (r * s, r * c * PI / 2.)
        } else {
            (edge * u, edge)
        };
        let x = (r * r - y * y).sqrt();
        let delta = (r - b) - y * y / (r + x);
        j * (-0.5 * y * y).exp() * (libm::erfc(delta / SQRT_2) + libm::erfc((x + b) / SQRT_2))
    });
    (tail + p / (2. * PI).sqrt()).clamp(0., 1.)
}
fn quantile(b: f64, p: f64) -> f64 {
    if b == 0. {
        return (-2. * p.ln()).sqrt();
    }
    let (mut l, mut h) = ((b - 10.).max(0.), b + 10.);
    for _ in 0..45 {
        let x = (l + h) / 2.;
        if fade(b, x) > p {
            l = x
        } else {
            h = x
        }
    }
    (l + h) / 2.
}

pub struct Pattern {
    pub divergence: f64,
    pub gain: f64,
    scale: f64,
    samples: Vec<f64>,
}
impl Pattern {
    pub fn new((angle, diameter_lambda, alpha, gamma): (f64, f64, f64, f64)) -> Option<Self> {
        if angle > 0. {
            return Some(Self {
                divergence: angle,
                gain: 8. / angle.powi(2),
                scale: 0.,
                samples: vec![],
            });
        }
        let a = alpha * alpha;
        let g = gamma * gamma;
        let area = ((-a * g).exp() - (-a).exp()) / a;
        let gain = (PI * diameter_lambda).powi(2) * 2. * a * area * area;
        let amplitude = |x: f64| {
            integral(|t| {
                let u = g + (1. - g) * t;
                (-a * u).exp() * libm::j0(x * u.sqrt())
            }) * (1. - g)
                / area
        };
        let mut samples = vec![1.];
        let step = 0.004;
        for i in 1..=10000 {
            let amp = amplitude(i as f64 * step);
            samples.push(amp.max(0.).powi(2));
            if amp <= 0. {
                let mut beam = Self {
                    gain,
                    divergence: 0.,
                    scale: PI * diameter_lambda / step,
                    samples,
                };
                beam.divergence = beam.radius((-2f64).exp());
                return Some(beam);
            }
        }
        None
    }
    pub fn intensity(&self, theta: f64) -> f64 {
        if self.samples.is_empty() {
            return (-2. * (theta / self.divergence).powi(2)).exp();
        }
        let x = self.scale * theta.sin();
        let i = x as usize;
        if i >= self.samples.len() - 1 {
            return 0.;
        }
        self.samples[i] + (x - i as f64) * (self.samples[i + 1] - self.samples[i])
    }
    pub fn radius(&self, p: f64) -> f64 {
        if self.samples.is_empty() {
            return self.divergence * (-0.5 * p.ln()).sqrt();
        }
        let i = self
            .samples
            .partition_point(|&v| v > p)
            .max(1)
            .min(self.samples.len() - 1);
        let f = (self.samples[i - 1] - p) / (self.samples[i - 1] - self.samples[i]);
        ((i as f64 - 1. + f) / self.scale).asin()
    }
    fn mean(&self, b: f64, s: f64) -> f64 {
        if self.samples.is_empty() {
            let d = self.divergence.powi(2);
            return d / (d + 4. * s * s) * (-2. * b * b / (d + 4. * s * s)).exp();
        }
        // Radial Rice density in jitter units, scaled to avoid exp(b²).
        let low = (b / s - 10.).max(0.);
        let high = (b / s + 10.).min(self.radius(0.) / s);
        if high <= low {
            return 0.;
        }
        let density = |u: f64| {
            let r = low + (high - low) * u;
            r * (-0.5 * (r - b / s).powi(2)).exp() * scaled_i0(r * b / s) * self.intensity(r * s)
        };
        ((high - low) * integral(density)).min(1.)
    }
}

// exp(-x) I0(x), series near zero and asymptotic expansion at large x.
fn scaled_i0(x: f64) -> f64 {
    let (mut sum, mut term) = (1., 1.);
    if x < 32. {
        for k in 1..=64 {
            term *= (x / (2. * k as f64)).powi(2);
            sum += term;
            if term < sum * 1e-16 {
                break;
            }
        }
        sum * (-x).exp()
    } else {
        for k in 1..=12 {
            term *= ((2 * k - 1) as f64).powi(2) / (8. * k as f64 * x);
            sum += term;
        }
        sum / (2. * PI * x).sqrt()
    }
}

// For a tracked beam the residual is often identically zero. Tabulate
// just the transition band of its survival function, independent of range,
// detector and beam shape. Four-point interpolation keeps both tails smooth.
pub struct Survival {
    start: f64,
    samples: Vec<f64>,
}
impl Survival {
    pub fn new(bias: f64, sigma: f64, tracking: bool) -> Self {
        if !tracking || sigma == 0. || bias == 0. {
            return Self {
                start: 0.,
                samples: vec![],
            };
        }
        let b = bias / sigma;
        let start = (b - 10.).max(0.);
        let samples = (0..=5122)
            .map(|i| fade(b, start + i as f64 / 256.))
            .collect();
        Self { start, samples }
    }
    fn at(&self, b: f64, r: f64) -> f64 {
        let x = (r - self.start) * 256.;
        if x < 1. || self.samples.is_empty() {
            return fade(b, r);
        }
        let i = x as usize;
        if i >= self.samples.len() - 2 {
            return 0.;
        }
        let t = x - i as f64;
        let y = &self.samples[i - 1..i + 3];
        let value = -y[0] * t * (t - 1.) * (t - 2.) / 6.
            + y[1] * (t + 1.) * (t - 1.) * (t - 2.) / 2.
            - y[2] * (t + 1.) * t * (t - 2.) / 2.
            + y[3] * (t + 1.) * t * (t - 1.) / 6.;
        value.clamp(0., 1.)
    }
}
pub struct Pointing {
    pub survival: Survival,
    pub beam: Pattern,
    pub sigma: f64,
    pub bias: f64,
    pub policy: f64,
    pub compensation: (f64, f64),
}
#[derive(Clone, Copy)]
pub struct Loss {
    pub residual: f64,
    pub bias: f64,
    pub fixed: f64,
    pub mean: f64,
    pub allocated: f64,
}
impl Pointing {
    pub fn loss(&self, paa: f64) -> Loss {
        let (limit, scale) = self.compensation;
        let residual = if limit < 0. {
            (paa - scale).abs()
        } else {
            (paa - paa.min(limit) * scale).abs()
        };
        let b = self.bias + residual;
        let fixed = self.beam.intensity(b);
        let mean = if self.sigma == 0. {
            fixed
        } else {
            self.beam.mean(b, self.sigma)
        };
        let allocated = if self.sigma == 0. || self.policy == 0. {
            mean
        } else {
            self.beam
                .intensity(self.sigma * quantile(b / self.sigma, self.policy))
        };
        Loss {
            residual,
            bias: b,
            fixed,
            mean,
            allocated,
        }
    }
    pub fn outage(&self, loss: Loss, ratio: f64) -> f64 {
        if self.sigma == 0. {
            return (loss.fixed < ratio) as u8 as f64;
        }
        if ratio >= 1. {
            return 1.;
        }
        let b = loss.bias / self.sigma;
        let r = self.beam.radius(ratio) / self.sigma;
        if loss.residual == 0. {
            self.survival.at(b, r)
        } else {
            fade(b, r)
        }
    }
}
