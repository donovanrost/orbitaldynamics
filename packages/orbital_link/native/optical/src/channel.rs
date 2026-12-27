// ITU-R P.1621-2 and P.1622-1. Integrate the profile once on straight
// rays through spherical shells. All lengths in this module are metres.
use crate::{
    pointing::{Loss, Pointing},
    prepared,
};
use rustler::{Error, NifMap, NifResult};
use std::f64::consts::{PI, SQRT_2};

#[derive(NifMap)]
pub struct Input {
    pub mode: u8,
    pub diameter: f64,
    pub phase: f64,
    pub wavelength: f64,
    pub radius: f64,
    pub turbulence: Vec<(f64, f64)>,
    pub extinction: Vec<(f64, f64, f64, f64)>,
    pub background: Option<f64>,
}
const N: usize = 1024;
pub const MIN: f64 = 5. * PI / 180.;
const BRACKET: f64 = PI / 180.;
type Values = [f64; 9];
pub struct Channel {
    grid: Vec<Values>,
    scale: f64,
    mode: u8,
    z: f64,
    pub background: Option<f64>,
    pub random: bool,
}
fn cdf(x: f64) -> f64 {
    0.5 * libm::erfc(-x / SQRT_2)
}
impl Input {
    fn integrate(&self, sin: f64, theta: f64) -> Values {
        let r = self.radius;
        let ray = |h: f64| {
            let b = h * (2. * r + h);
            let root = ((r * sin).powi(2) + b).sqrt();
            (b / (root + r * sin), (r + h) / root)
        };
        let (mut m0, mut m56, mut m53, mut m2) = (0., 0., 0., 0.);
        for &(h, w) in &self.turbulence {
            let (s, d) = ray(h);
            let a = s.powf(5. / 6.);
            let c = w * d;
            m0 += c;
            m56 += c * a;
            m53 += c * a * a;
            m2 += c * s * s;
        }
        let (mut mol, mut aerosol) = (0., 0.);
        for &(l, h, m, a) in &self.extinction {
            let ds = ray(h).0 - ray(l).0;
            mol += m * ds;
            aerosol += a * ds;
        }
        let k = 2. * PI / self.wavelength;
        let fried = 0.423 * k * k * m0;
        let iso = 2.91 * k * k * m53;
        let rytov = 2.25 * k.powf(7. / 6.) * m56;
        // Eq. 6–7 expressed in slant moments: (1/z_slant)^(7/6)=M_5/6/M_2.
        let d = self.diameter;
        let variance = if self.mode == 0 && m2 > 0. {
            rytov / (1. + 1.1 * (d * d / self.wavelength).powf(7. / 6.) * m56 / m2)
        } else {
            rytov
        };
        let strength = d.powf(5. / 3.) * fried;
        let phase = self.phase * strength;
        let (extra, raw) = if self.mode == 1 {
            // Barrios et al. eq. 5, and ITU-R P.1622-1 eq. 11b (radial RMS).
            (
                theta * theta * (1.2 * strength.ln_1p()).exp_m1(),
                2.08_f64.powi(2) * m0 / d.cbrt(),
            )
        } else {
            (0., 0.)
        };
        [mol, aerosol, fried, iso, rytov, variance, phase, extra, raw]
    }
    pub fn prepare(&self, divergence: f64, sigma: f64, policy: f64) -> NifResult<Channel> {
        let scale = -(N as f64) / MIN.sin().ln();
        let grid: Vec<_> = (0..=(-BRACKET.sin().ln() * scale).ceil() as usize)
            .map(|i| self.integrate((-(i as f64) / scale).exp(), divergence))
            .collect();
        if grid.iter().flatten().any(|x| !x.is_finite() || *x < 0.) || self.mode > 2 {
            return Err(Error::BadArg);
        }
        let random = grid[0][5] > 0.;
        let split = random && (sigma > 0. || self.mode == 1);
        let prob = if split { policy / 2. } else { policy };
        let mut z = 0.;
        if prob > 0. {
            let (mut lo, mut hi) = (-10., 0.);
            for _ in 0..55 {
                z = (lo + hi) / 2.;
                if cdf(z) < prob {
                    lo = z
                } else {
                    hi = z
                }
            }
        }
        Ok(Channel {
            grid,
            scale,
            mode: self.mode,
            z,
            background: self.background,
            random,
        })
    }
}
pub struct Sample {
    pub values: Values,
    pub sigma: f64,
    pub width: f64,
    pub loss: Loss,
    pub factors: [f64; 5],
    pub raw: f64,
    pub effective: f64,
    pub long: f64,
    pub limited: bool,
    pub anisoplanatic_limit: bool,
}
impl Channel {
    pub fn wander(&self) -> bool {
        self.mode == 1
    }
    pub fn sample(
        &self,
        p: &Pointing,
        el: f64,
        paa: f64,
        bracket: bool,
    ) -> NifResult<Option<Sample>> {
        if !(-PI / 2. ..=PI / 2.).contains(&el) {
            return Err(Error::BadArg);
        }
        let minimum = if bracket { BRACKET } else { MIN };
        if el < minimum {
            return Ok(None);
        }
        let x = (-el.sin().ln() * self.scale).min((self.grid.len() - 1) as f64);
        let i = (x as usize).min(self.grid.len() - 2);
        let values = std::array::from_fn(|j| {
            let a = self.grid[i][j];
            a + (x - i as f64) * (self.grid[i + 1][j] - a)
        });
        let [m, a, _, iso, _, v, phase, extra, raw] = values;
        let aniso = if self.mode == 2 && paa > 0. {
            iso * paa.powf(5. / 3.)
        } else {
            0.
        };
        let d = p.beam.divergence;
        let wander = (raw / 2.).min(extra / 4.);
        let width = (1. + (extra - 4. * wander) / (d * d)).sqrt();
        let sigma = (p.sigma * p.sigma + wander).sqrt() / width;
        let residual = p.residual(paa);
        let bias = (p.bias + residual) / width;
        let fixed = if bias == 0. {
            1.
        } else {
            p.beam.intensity(bias)
        };
        let mean = if sigma == 0. {
            fixed
        } else {
            p.tables.mean(&p.beam, bias, sigma)
        };
        let allocated = if sigma == 0. || p.policy == 0. {
            mean
        } else {
            p.tables.allocated(&p.beam, bias, sigma, p.policy)
        };
        let fade = if p.policy == 0. {
            1.
        } else {
            (self.z * v.sqrt() - v / 2.).exp()
        };
        Ok(Some(Sample {
            values,
            sigma,
            width,
            loss: Loss {
                residual,
                bias,
                fixed,
                mean,
                allocated,
            },
            factors: [
                (-m - a).exp(),
                (-phase).exp(),
                (-aniso).exp(),
                1. / (width * width),
                fade,
            ],
            raw: raw.sqrt(),
            effective: (2. * wander).sqrt(),
            long: (d * d + extra).sqrt(),
            limited: raw > extra / 2.,
            anisoplanatic_limit: aniso > 1.,
        }))
    }
}

impl Sample {
    pub fn diagnostics(&self, theta: f64, km: f64) -> [f64; 21] {
        let [m, a, fried, iso, r, v, _, _, _] = self.values;
        let length = km * 1000.;
        let coherence = |x: f64| if x == 0. { -1. } else { x.powf(-0.6) };
        let [ext, phase, aniso, spread, fade] = self.factors;
        [
            m,
            a,
            coherence(fried),
            coherence(iso),
            r,
            v,
            v.min(709.).exp_m1(),
            (r > 1.) as u8 as f64,
            self.raw,
            self.effective,
            self.limited as u8 as f64,
            self.width * theta,
            self.long,
            self.effective * length,
            self.long * length,
            ext,
            phase,
            aniso,
            spread,
            fade,
            self.anisoplanatic_limit as u8 as f64,
        ]
    }
    pub fn outage(&self, p: &Pointing, ratio: f64) -> f64 {
        let sigma = self.sigma;
        let v = self.values[5];
        let loss = self.loss;
        if !ratio.is_finite() {
            return 1.;
        }
        if sigma == 0. {
            if v == 0. {
                return (loss.fixed < ratio) as u8 as f64;
            }
            let z = ((ratio / loss.fixed).ln() + v / 2.) / v.sqrt();
            return if z < -38. {
                0.
            } else if z > 8.3 {
                1.
            } else {
                cdf(z)
            };
        }
        let b = loss.bias / sigma;
        let rice = |t: f64| {
            if t >= 1. {
                1.
            } else if t == 0. {
                0.
            } else {
                prepared::survival(b, p.beam.radius(t) / sigma)
            }
        };
        if v == 0. {
            return rice(ratio);
        }
        let log_t = ratio.ln() + v / 2.;
        let std = v.sqrt();
        if b == 0. && !p.beam.aperture() {
            // With Rayleigh offset, minus log pointing efficiency is
            // exponential. Convolve with normal log irradiance analytically.
            let z = log_t / std;
            let a = std * (p.beam.divergence / sigma).powi(2) / 4.;
            let x = z + a;
            let tail = if x > 10. {
                // Scaled normal tail via the Mills ratio asymptotic expansion.
                let u = x.recip().powi(2);
                (-0.5 * z * z).exp() / (x * (2. * PI).sqrt())
                    * (1. - u * (1. - u * (3. - u * (15. - u * (105. - 945. * u)))))
            } else {
                (a * (z + a / 2.)).exp() * cdf(-x)
            };
            return (cdf(z) + tail).clamp(0., 1.);
        }
        // The conditional outage goes from one to zero as the allowable
        // pointing radius passes through the Rice distribution. Isolate that
        // transition even when platform jitter is tiny.
        let z = |r: f64| ((log_t - p.beam.intensity(r * sigma).ln()) / std).clamp(-9., 9.);
        let lo = z((b - 9.).max(0.));
        let hi = z(b + 9.);
        let mid = z(b);
        let mut result = cdf(lo);
        for (l, h) in [(lo, mid), (mid, hi)] {
            if l < h {
                result += normal_integral(l, h, |x| rice((log_t - std * x).exp()))
            }
        }
        result.clamp(0., 1.)
    }
}

// Composite Gauss-Legendre integration in standard normal coordinates.
fn normal_integral(l: f64, h: f64, f: impl Fn(f64) -> f64) -> f64 {
    const RULE: [(f64, f64); 4] = [
        (0.1834346424956498, 0.362683783378362),
        (0.525532409916329, 0.3137066458778873),
        (0.7966664774136267, 0.2223810344533745),
        (0.9602898564975363, 0.1012285362903763),
    ];
    let n = ((h - l) / 1.5).ceil() as usize;
    let half = (h - l) / (2. * n as f64);
    let mut sum = 0.;
    for i in 0..n {
        let mid = l + (2 * i + 1) as f64 * half;
        for (t, w) in RULE {
            for z in [mid - t * half, mid + t * half] {
                sum += w * (-0.5 * z * z).exp() * f(z)
            }
        }
    }
    sum * half / (2. * PI).sqrt()
}
