// ITU-R P.1621-2 and P.1622-1. Integrate the profile once on straight
// rays through spherical shells. All lengths in this module are metres.
use crate::{
    fades, gamma,
    pointing::{Loss, Pointing},
    prepared, uplink,
};
use rustler::{Error, NifMap, NifResult};
use std::f64::consts::{PI, SQRT_2};

#[derive(NifMap)]
pub struct Input {
    pub mode: u8,
    pub scintillation: u8,
    pub unity: bool,
    pub diameter: f64,
    pub obscuration: f64,
    pub phase: f64,
    pub wavelength: f64,
    pub radius: f64,
    pub turbulence: Vec<(f64, f64)>,
    pub extinction: Vec<(f64, f64, f64, f64)>,
    pub background: Option<f64>,
}
const N: usize = 1024;
pub const MIN: f64 = 5. * PI / 180.;
pub const BRACKET: f64 = PI / 180.;
type Values = [f64; 10];
pub struct Channel {
    grid: Vec<Values>,
    gamma: Option<gamma::Grid>,
    weak: bool,
    scale: f64,
    grid_up: Option<uplink::Grid>,
    single_z: f64,
    z: f64,
    pub background: Option<f64>,
    pub random: bool,
}
fn cdf(x: f64) -> f64 {
    0.5 * libm::erfc(-x / SQRT_2)
}
impl Input {
    pub fn ray(&self, sin: f64, h: f64) -> (f64, f64) {
        let r = self.radius;
        let b = h * (2. * r + h);
        let root = ((r * sin).powi(2) + b).sqrt();
        (b / (root + r * sin), (r + h) / root)
    }
    // Evaluate all filters on the same ray before advancing to the next
    // layer. The extended law uses three scales, the weak laws only one.
    pub(super) fn filtered_variance<const M: usize>(
        &self,
        sin: f64,
        filter: impl Fn(f64) -> [f64; M],
    ) -> [f64; M] {
        let k = 2. * PI / self.wavelength;
        let mut sums = [0.; M];
        for &(h, w) in &self.turbulence {
            let (s, d) = self.ray(sin, h);
            if s > 0. {
                let weight = w * d * s.powf(5. / 6.);
                for (sum, factor) in sums.iter_mut().zip(filter(s)) {
                    *sum += weight * factor;
                }
            }
        }
        let scale = 2.25 * k.powf(7. / 6.);
        sums.map(|x| scale * x)
    }
    fn integrate(&self, sin: f64) -> Values {
        let ray = |h| self.ray(sin, h);
        let (mut m0, mut m56, mut m53) = (0., 0., 0.);
        for &(h, w) in &self.turbulence {
            let (s, d) = ray(h);
            let a = s.powf(5. / 6.);
            let c = w * d;
            m0 += c;
            m56 += c * a;
            m53 += c * a * a;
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
        let phase = self.phase * self.diameter.powf(5. / 3.) * fried;
        [mol, aerosol, fried, iso, rytov, rytov, phase, 0., 0., 0.]
    }

    // Keep the fine grid for the point moments and gamma distributions.
    // Only smooth aperture ratios are sampled more sparsely in log(sin el).
    fn downlink(&self, grid: &mut [Values], scale: f64) {
        const STRIDE: usize = 8;
        let pupil = crate::pupil::Annulus::new(self.obscuration);
        let size = PI * self.diameter.powi(2) / (2. * self.wavelength);
        let extended = self.scintillation != 0;
        let factors = |i: usize, r: f64| {
            let sin = (-(i as f64) / scale).exp();
            if !extended {
                let [weak] = self.filtered_variance(sin, |z| [pupil.at(size / z)]);
                return [weak / r, 0., 0.];
            }
            let t = r.powf(1.2);
            let scales = [size, size / (1. + 1.11 * t), size * (1. + 0.69 * t)];
            self.filtered_variance(sin, |z| scales.map(|a| pupil.at(a / z)))
                .map(|v| v / r)
        };
        let mut left = factors(0, grid[0][4]);
        for start in (0..grid.len() - 1).step_by(STRIDE) {
            let end = (start + STRIDE).min(grid.len() - 1);
            let right = factors(end, grid[end][4]);
            for (j, row) in grid[start..=end].iter_mut().enumerate() {
                let f = j as f64 / (end - start) as f64;
                let r = row[4];
                let variance = |k: usize| r * (left[k] + f * (right[k] - left[k]));
                row[9] = variance(0);
                row[5] = if extended {
                    let t = r.powf(1.2);
                    row[7] = 0.49 * variance(1) / (1. + 1.11 * t).powf(7. / 6.);
                    row[8] = 0.51 * variance(2) / (1. + 0.69 * t).powf(5. / 6.);
                    row[7] + row[8]
                } else {
                    row[9]
                };
            }
            left = right;
        }
    }
    pub fn prepare(
        &self,
        beam: &crate::pointing::Pattern,
        sigma: f64,
        policy: f64,
    ) -> NifResult<Channel> {
        let divergence = beam.divergence;
        let scale = -(N as f64) / MIN.sin().ln();
        let mut grid: Vec<_> = (0..=(-BRACKET.sin().ln() * scale).ceil() as usize)
            .map(|i| self.integrate((-(i as f64) / scale).exp()))
            .collect();
        if self.mode == 0 && grid[0][4] > 0. {
            self.downlink(&mut grid, scale);
        }
        if grid.iter().flatten().any(|x| !x.is_finite() || *x < 0.)
            || self.mode > 3
            || self.scintillation > 2
            || (self.mode != 0 && self.scintillation != 0)
        {
            return Err(Error::BadArg);
        }
        let random = grid[0][5] > 0.;
        let split = random && sigma > 0. && self.mode == 0;
        let prob = if split { policy / 2. } else { policy };
        let quantile = |prob: f64| {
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
            z
        };
        Ok(Channel {
            weak: self.scintillation == 0,
            gamma: (random && self.scintillation == 2).then(|| {
                let j = if beam.aperture() {
                    0.
                } else {
                    4. * (sigma / divergence).powi(2)
                };
                gamma::Grid::new(grid.len(), |i| (grid[i][7], grid[i][8]), prob, j)
            }),
            grid,
            scale,
            grid_up: (self.mode != 0).then(|| uplink::Grid::new(self, divergence)),
            z: quantile(prob),
            single_z: quantile(policy),
            background: self.background,
            random,
        })
    }
}
pub const POINTING_SI: usize = 26;
pub const COLUMNS: usize = POINTING_SI + 2;
pub struct Sample<'a> {
    pub weak_limit: bool,
    gamma: Option<gamma::Law<'a>>,
    pub values: Values,
    pub sigma: f64,
    pub loss: Loss,
    pub factors: [f64; 5],
    pub beam: uplink::Beam,
    pub uplink: bool,
    rayleigh: f64,
    law: Option<fades::Law>,
    lookup: Option<fades::Lookup<'a>>,
}
impl Channel {
    pub fn corrected(&self) -> bool {
        self.grid_up.as_ref().is_some_and(|g| g.corrected())
    }
    pub fn is_uplink(&self) -> bool {
        self.grid_up.is_some()
    }
    pub fn sample(
        &self,
        p: &Pointing,
        el: f64,
        paa: f64,
        bracket: bool,
    ) -> NifResult<Option<Sample<'_>>> {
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
        let [m, a, _, _, r, v, phase, _, _, _] = values;
        let d = p.beam.divergence;
        let residual = p.residual(paa);
        let bias = p.bias + residual;
        let (beam, rayleigh, aperture, lookup) = if let Some(grid) = &self.grid_up {
            let Some((beam, lookup)) = grid.sample(
                x / self.scale,
                paa,
                4. * (p.sigma / d).powi(2),
                p.policy,
                (residual == 0.).then_some(2. * (bias / d).powi(2)),
            ) else {
                return Ok(None);
            };
            let lookup = if residual == 0. {
                lookup
            } else {
                grid.residual_lookup(p, x / self.scale, paa)
            };
            (beam, grid.rayleigh, grid.variance(x / self.scale), lookup)
        } else {
            (uplink::Beam::VACUUM, 0., 0., None)
        };
        let sigma = (p.sigma * p.sigma + beam.jitter * d * d / 4.).sqrt();
        let spread = beam.mean(0.);
        let intensity = |r: f64| {
            if r == 0. {
                1.
            } else if rayleigh == 0. {
                p.beam.intensity(r)
            } else {
                beam.intensity(2. * (r / d).powi(2)) / spread
            }
        };
        let fixed = intensity(bias);
        let law = self.grid_up.as_ref().map(|_| {
            fades::Law::new(
                beam,
                4. * (sigma / d).powi(2),
                2. * (bias / d).powi(2),
                aperture,
            )
        });
        let mean = if let Some(l) = law {
            l.mean / spread
        } else if sigma == 0. {
            fixed
        } else {
            p.tables.mean(&p.beam, bias, sigma)
        };
        let allocated = if sigma == 0. || p.policy == 0. || law.is_some() {
            mean
        } else {
            p.tables.allocated(&p.beam, bias, sigma, p.policy)
        };
        let z = if sigma == 0. { self.single_z } else { self.z };
        let gamma = self.gamma.as_ref().map(|g| g.sample(x, v.sqrt()));
        let fade = if p.policy == 0. {
            1.
        } else if let Some(l) = law {
            if beam.core == 1. && sigma == 0. {
                (self.single_z * aperture.sqrt() - aperture / 2.).exp()
            } else {
                lookup
                    .as_ref()
                    .map_or_else(|| l.reserve(p.policy), |t| t.reserve(l))
            }
        } else if let Some(law) = &gamma {
            law.fade()
        } else {
            (z * v.sqrt() - v / 2.).exp()
        };
        let corrected = self.corrected();
        Ok(Some(Sample {
            weak_limit: self.weak && r > 1.,
            gamma,
            values,
            sigma,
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
                if corrected { spread } else { 1. },
                if corrected { 1. } else { spread },
                fade,
            ],
            beam,
            uplink: rayleigh > 0.,
            rayleigh,
            law,
            lookup,
        }))
    }
}

impl Sample<'_> {
    pub fn near_field(&self, km: f64) -> bool {
        self.rayleigh > 100. * km
    }
    pub fn diagnostics(&self, p: &Pointing, km: f64, moments: bool) -> [f64; COLUMNS] {
        let theta = p.beam.divergence;
        let [m, a, fried, iso, r, v, _, large, small, aperture] = self.values;
        let coherence = |x: f64| if x == 0. { -1. } else { x.powf(-0.6) };
        let [ext, phase, aniso, spread, fade] = self.factors;
        let v = self.law.map_or(v, |l| l.log_variance);
        let si = v.min(709.).exp_m1();
        let pointing = if moments && !self.uplink {
            p.beam.scintillation(self.loss.bias, self.sigma)
        } else {
            None
        };
        let received = if self.uplink {
            Some(si)
        } else {
            pointing.map(|x| si + x + si * x).filter(|x| x.is_finite())
        };
        let b = self.beam;
        let long = theta / b.mean(b.jitter).sqrt();
        [
            m,
            a,
            coherence(fried),
            coherence(iso),
            r,
            v,
            si,
            self.weak_limit as u8 as f64,
            b.core,
            theta / b.halo.sqrt(),
            theta * b.jitter.sqrt() / 2.,
            b.gain,
            b.correlation,
            b.regime() as f64,
            theta / b.mean(0.).sqrt(),
            long,
            long * km * 1000.,
            ext,
            phase,
            aniso,
            spread,
            fade,
            self.near_field(km) as u8 as f64,
            large,
            small,
            self.law.map_or(aperture, |l| l.aperture()),
            pointing.unwrap_or(-1e300),
            received.unwrap_or(-1e300),
        ]
    }
    pub fn outage(&mut self, p: &Pointing, ratio: f64) -> f64 {
        let sigma = self.sigma;
        let v = self.values[5];
        let loss = self.loss;
        if !ratio.is_finite() {
            return 1.;
        }
        if let Some(l) = self.law {
            let power = ratio * self.beam.mean(0.);
            return self
                .lookup
                .as_ref()
                .map_or_else(|| l.cdf(power.ln()), |t| t.cdf(l, power));
        }
        if sigma == 0. {
            if v == 0. {
                return (loss.fixed < ratio) as u8 as f64;
            }
            if let Some(law) = &self.gamma {
                return law.cdf((ratio / loss.fixed).ln(), false);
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
                let radius = p.beam.radius(t) / sigma;
                prepared::survival(b, radius)
            }
        };
        if v == 0. {
            return rice(ratio);
        }
        if let Some(law) = &self.gamma {
            let log_t = ratio.ln();
            if b == 0. && !p.beam.aperture() {
                return law.cdf(log_t, true);
            }
            let bound = |r: f64| log_t - p.beam.intensity(r * sigma).ln();
            return law.integrate([bound((b - 9.).max(0.)), bound(b), bound(b + 9.)], |x| {
                rice((log_t - x).exp())
            });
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
        let z = |r: f64| {
            let intensity = p.beam.intensity(r * sigma);
            ((log_t - intensity.ln()) / std).clamp(-9., 9.)
        };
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

pub(super) const RULE: [(f64, f64); 4] = [
    (0.1834346424956498, 0.362683783378362),
    (0.525532409916329, 0.3137066458778873),
    (0.7966664774136267, 0.2223810344533745),
    (0.9602898564975363, 0.1012285362903763),
];
// Composite Gauss-Legendre integration in standard normal coordinates.
pub(super) fn normal_integral(l: f64, h: f64, f: impl Fn(f64) -> f64) -> f64 {
    let n = ((h - l) / 1.5).ceil() as usize;
    let step = (h - l) / n as f64;
    (0..n)
        .map(|i| {
            let x = l + i as f64 * step;
            integral(x, x + step, |z| (-0.5 * z * z).exp() * f(z))
        })
        .sum::<f64>()
        / (2. * PI).sqrt()
}

pub(super) fn integral(l: f64, h: f64, f: impl Fn(f64) -> f64) -> f64 {
    let half = (h - l) / 2.;
    let mid = l + half;
    RULE.iter()
        .map(|&(t, w)| w * (f(mid - t * half) + f(mid + t * half)))
        .sum::<f64>()
        * half
}

// Cubic interpolation at spacing 1/128 keeps the absolute CDF error
// below 1e-10 while evaluating many quadrature nodes per threshold.
pub(super) fn normal_cdf(z: f64) -> f64 {
    static VALUES: std::sync::LazyLock<Vec<f64>> =
        std::sync::LazyLock::new(|| (-1025..=1026).map(|i| cdf(i as f64 / 128.)).collect());
    if z.abs() >= 8. {
        return cdf(z);
    }
    let x = z * 128. + 1024.;
    let i = x as usize;
    prepared::cubic(&VALUES[i..], x - i as f64)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn point_limit_and_interpolated_pupil_scales() {
        let scale = -(N as f64) / MIN.sin().ln();
        let pupil = crate::pupil::Annulus::new(0.3);
        for diameter in [0., 0.05, 0.4, 1.016] {
            let input = Input {
                mode: 0,
                unity: false,
                scintillation: 1,
                diameter,
                obscuration: 0.3,
                phase: 0.,
                wavelength: 819e-9,
                radius: 6371000.,
                turbulence: vec![(0., 1e-10), (198., 2.06e-12), (9050., 5.49e-14)],
                extinction: vec![],
                background: None,
            };
            let sine = |i: usize| (-(i as f64) / scale).exp();
            let mut grid: Vec<_> = (0..1700).map(|i| input.integrate(sine(i))).collect();
            input.downlink(&mut grid, scale);
            for (i, row) in grid.iter().enumerate() {
                let r = row[4];
                let t = r.powf(1.2);
                let l = 1. + 1.11 * t;
                let h = 1. + 0.69 * t;
                let size = PI * diameter.powi(2) / (2. * input.wavelength);
                let direct = |a| input.filtered_variance(sine(i), |z| [pupil.at(size * a / z)])[0];
                let reference = [
                    direct(1.),
                    0.49 * direct(1. / l) / l.powf(7. / 6.),
                    0.51 * direct(h) / h.powf(5. / 6.),
                ];
                for (value, expected) in [row[9], row[7], row[8]].into_iter().zip(reference) {
                    if diameter == 0. {
                        assert_eq!(value, expected)
                    } else {
                        assert!((value / expected - 1.).abs() < 0.001);
                    }
                }
            }
        }
    }
}
