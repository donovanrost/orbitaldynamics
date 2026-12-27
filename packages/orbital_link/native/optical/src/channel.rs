// ITU-R P.1621-2 and P.1622-1. Integrate the profile once on straight
// rays through spherical shells. All lengths in this module are metres.
use crate::{
    gamma,
    pointing::{scaled_i0, Loss, Pointing},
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
type Values = [f64; 9];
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
    fn integrate(&self, sin: f64) -> Values {
        let ray = |h| self.ray(sin, h);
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
        // Plane-wave aperture closure (Cohen et al., Eq. 8). Use a fixed
        // turbulent slab so a profile's sampling extent cannot set the pupil scale.
        let (variance, large, small) = if self.scintillation != 0 {
            let d2 = k * d * d / (4. * ray(20000.).0);
            let t = rytov.powf(1.2);
            let large = 0.49 * rytov / (1. + 0.65 * d2 + 1.11 * t).powf(7. / 6.);
            let small =
                0.51 * rytov / ((1. + 0.69 * t).powf(5. / 6.) * (1. + d2 * (0.90 + 0.62 * t)));
            (large + small, large, small)
        } else if self.mode == 0 && m2 > 0. {
            (
                rytov / (1. + 1.1 * (d * d / self.wavelength).powf(7. / 6.) * m56 / m2),
                0.,
                0.,
            )
        } else {
            (rytov, 0., 0.)
        };
        let strength = d.powf(5. / 3.) * fried;
        let phase = self.phase * strength;
        [
            mol, aerosol, fried, iso, rytov, variance, phase, large, small,
        ]
    }
    pub fn prepare(
        &self,
        beam: &crate::pointing::Pattern,
        sigma: f64,
        policy: f64,
    ) -> NifResult<Channel> {
        let divergence = beam.divergence;
        let scale = -(N as f64) / MIN.sin().ln();
        let grid: Vec<_> = (0..=(-BRACKET.sin().ln() * scale).ceil() as usize)
            .map(|i| self.integrate((-(i as f64) / scale).exp()))
            .collect();
        if grid.iter().flatten().any(|x| !x.is_finite() || *x < 0.)
            || self.mode > 3
            || self.scintillation > 2
            || (self.mode != 0 && self.scintillation != 0)
        {
            return Err(Error::BadArg);
        }
        let random = grid[0][5] > 0.;
        let split = random && (sigma > 0. || self.mode != 0);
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
pub const COLUMNS: usize = 25;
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
    shifts: Option<[f64; 24]>,
}
impl Channel {
    pub fn corrected(&self) -> bool {
        self.grid_up.as_ref().is_some_and(|g| g.corrected())
    }
    pub fn wander(&self) -> bool {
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
        let [m, a, _, _, r, v, phase, _, _] = values;
        let (beam, rayleigh) = if let Some(grid) = &self.grid_up {
            let Some(beam) = grid.sample(x / self.scale, paa) else {
                return Ok(None);
            };
            (beam, grid.rayleigh)
        } else {
            (uplink::Beam::VACUUM, 0.)
        };
        let d = p.beam.divergence;
        let sigma = (p.sigma * p.sigma + beam.jitter * d * d / 4.).sqrt();
        let residual = p.residual(paa);
        let bias = p.bias + residual;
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
        let mean = if sigma == 0. {
            fixed
        } else if rayleigh == 0. {
            p.tables.mean(&p.beam, bias, sigma)
        } else {
            let j = 4. * (sigma / d).powi(2);
            let t = 2. * (bias / d).powi(2);
            let avg = |u: f64| {
                let u = u / (1. + j * u);
                u * (-t * u).exp()
            };
            (beam.core * avg(1.) + (1. - beam.core) * avg(beam.halo)) / spread
        };
        let allocated = if sigma == 0. || p.policy == 0. {
            mean
        } else if rayleigh == 0. {
            p.tables.allocated(&p.beam, bias, sigma, p.policy)
        } else {
            intensity(p.tables.radius(bias, sigma, p.policy))
        };
        let z = if sigma == 0. { self.single_z } else { self.z };
        let gamma = self.gamma.as_ref().map(|g| g.sample(x, v.sqrt()));
        let fade = if p.policy == 0. {
            1.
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
            shifts: None,
        }))
    }
}

impl Sample<'_> {
    pub fn near_field(&self, km: f64) -> bool {
        self.rayleigh > 100. * km
    }
    pub fn diagnostics(&self, theta: f64, km: f64) -> [f64; COLUMNS] {
        let [m, a, fried, iso, r, v, _, large, small] = self.values;
        let coherence = |x: f64| if x == 0. { -1. } else { x.powf(-0.6) };
        let [ext, phase, aniso, spread, fade] = self.factors;
        let b = self.beam;
        let long = theta / b.mean(b.jitter).sqrt();
        [
            m,
            a,
            coherence(fried),
            coherence(iso),
            r,
            v,
            v.min(709.).exp_m1(),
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
        ]
    }
    pub fn outage(&mut self, p: &Pointing, ratio: f64) -> f64 {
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
        let beam = self.beam;
        let scale = beam.mean(0.);
        let mixture = self.uplink && beam.core > 0. && beam.core < 1. && beam.halo < 1.;
        let inverse = if beam.core == 0. { beam.halo } else { 1. };
        let j = 4. * (sigma / p.beam.divergence).powi(2);
        let rice = |t: f64| {
            if t >= 1. {
                1.
            } else if t == 0. {
                0.
            } else {
                let radius = p.beam.radius(t) / sigma / inverse.sqrt();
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
        if mixture {
            let z = log_t / std;
            if z > 8. {
                return 1.;
            }

            // Squared Rayleigh offset is exponential. Laguerre is
            // efficient when the fastest component changes slowly
            // over one exponential scale relative to log scintillation.
            if b == 0. && j <= 1.30 * std && j <= 1.8 {
                let rule = if j <= 0.21 * std && j <= 0.25 {
                    LAGUERRE_4
                } else if j <= 0.43 * std && j <= 0.65 {
                    LAGUERRE_8
                } else {
                    LAGUERRE_48
                };
                // The log pointing shifts are identical for every
                // detector threshold evaluated on this row.
                let shifts = self.shifts.get_or_insert_with(|| {
                    let mut a = [0.; 24];
                    let c = beam.core / scale;
                    let halo = (1. - beam.core) * beam.halo / scale;
                    for (dst, &(x, _)) in a.iter_mut().zip(rule) {
                        // Factor out the wider Gaussian.
                        *dst = (j * x * beam.halo
                            - (halo + c * (-j * x * (1. - beam.halo)).exp()).ln())
                            / std;
                    }
                    a
                });
                return rule
                    .iter()
                    .zip(shifts)
                    .map(|(&(_, w), t)| w * normal_cdf(z + *t))
                    .sum::<f64>()
                    .clamp(0., 1.);
            }
            // Integrate the Rice density directly for biased or steep
            // cases. A core/halo crossover may make the inverse beam
            // radius vary abruptly inside the scintillation CDF.
            let conditional = |x: f64| {
                let intensity = beam.intensity(0.5 * j * (b + x).powi(2)) / scale;
                ((log_t - intensity.ln()) / std).clamp(-9., 9.)
            };
            let density = |x: f64| {
                let r = b + x;
                r * (-x * x / 2.).exp() * scaled_i0(b * r) * normal_cdf(conditional(x))
            };
            let mut sum = 0.;
            let mut x = -b.min(9.);
            while x < 9. {
                let lo = conditional(x);
                let mut end = (x + 1.).min(9.);
                while end - x > 1e-9 && conditional(end) - lo > 1.5 {
                    end = (x + end) / 2.;
                }
                if conditional(end) > -9. {
                    sum += integral(x, end, density);
                }
                x = end;
            }
            return sum.clamp(0., 1.);
        }
        if b == 0. && !p.beam.aperture() {
            // With Rayleigh offset, minus log pointing efficiency is
            // exponential. Convolve with normal log irradiance analytically.
            let z = log_t / std;
            let a = std * (p.beam.divergence / sigma).powi(2) / 4. / inverse;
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
            let intensity = if self.uplink {
                beam.intensity(j * r * r / 2.) / scale
            } else {
                p.beam.intensity(r * sigma)
            };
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

// Composite Gauss-Legendre integration in standard normal coordinates.
fn normal_integral(l: f64, h: f64, f: impl Fn(f64) -> f64) -> f64 {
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
    const RULE: [(f64, f64); 4] = [
        (0.1834346424956498, 0.362683783378362),
        (0.525532409916329, 0.3137066458778873),
        (0.7966664774136267, 0.2223810344533745),
        (0.9602898564975363, 0.1012285362903763),
    ];
    let half = (h - l) / 2.;
    let mid = l + half;
    RULE.iter()
        .map(|&(t, w)| w * (f(mid - t * half) + f(mid + t * half)))
        .sum::<f64>()
        * half
}

// Cubic interpolation at spacing 1/128 keeps the absolute CDF error
// below 1e-10 while evaluating many quadrature nodes per threshold.
fn normal_cdf(z: f64) -> f64 {
    static VALUES: std::sync::LazyLock<Vec<f64>> =
        std::sync::LazyLock::new(|| (-1025..=1026).map(|i| cdf(i as f64 / 128.)).collect());
    if z.abs() >= 8. {
        return cdf(z);
    }
    let x = z * 128. + 1024.;
    let i = x as usize;
    prepared::cubic(&VALUES[i..], x - i as f64)
}

// Gauss–Laguerre rules for unit-mean exponential offsets. Nodes
// with weight below 1e-13 are omitted from the 48-point rule.
const LAGUERRE_4: &[(f64, f64)] = &[
    (0.3225476896193923, 0.6031541043416336),
    (1.7457611011583467, 0.35741869243779995),
    (4.536620296921128, 0.038887908515005384),
    (9.395070912301133, 0.0005392947055613296),
];
const LAGUERRE_8: &[(f64, f64)] = &[
    (0.170279632305101, 0.3691885893416374),
    (0.9037017767993799, 0.4187867808143431),
    (2.2510866298661307, 0.17579498663717177),
    (4.266700170287659, 0.0333434922612156),
    (7.0459054023934655, 0.0027945362352256686),
    (10.758516010180996, 9.076508773358204e-05),
    (15.740678641278004, 8.485746716272556e-07),
    (22.863131736889265, 1.0480011748715083e-09),
];
const LAGUERRE_48: &[(f64, f64)] = &[
    (0.02981123582996012, 0.07426200582802704),
    (0.15710799061787628, 0.152271949809353),
    (0.3862650375764556, 0.1904090882639108),
    (0.7175746941169723, 0.1866330594848057),
    (1.1513938340264347, 0.15342420015757835),
    (1.6881858234190472, 0.10877969280748974),
    (2.328527006653229, 0.06746073860921963),
    (3.073110861652639, 0.03688119411582135),
    (3.9227524130464806, 0.01785684426915672),
    (4.878393355921346, 0.00767761651449759),
    (5.941108054624559, 0.0029357859037394706),
    (7.112110535890744, 0.000999065537815886),
    (8.392762599091224, 0.0003025980169922576),
    (9.784583184687323, 8.153871180355385e-05),
    (11.289259168009528, 1.9531587157280905e-05),
    (12.90865777828553, 4.154182945052148e-06),
    (14.644840883209705, 7.833700380277549e-07),
    (16.500081428964585, 1.307394774920594e-07),
    (18.476882386874113, 1.9270714080170228e-08),
    (20.577998634022208, 2.502638937126299e-09),
    (22.80646229052137, 2.8557855087716276e-10),
    (25.165612156439106, 2.8546224120591035e-11),
    (27.65912804448053, 2.4910106849371965e-12),
    (30.291071001008568, 1.8903366069715402e-13),
];
