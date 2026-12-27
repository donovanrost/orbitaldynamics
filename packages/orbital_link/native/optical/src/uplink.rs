// Gaussian pupil, Kolmogorov phase screens. Distances in the pupil are
// normalized by W, the 1/e amplitude radius. See the package README.
#[path = "projection.rs"]
mod projection;
#[path = "residual.rs"]
mod residual;
use crate::channel::{Input, BRACKET};
use crate::fades::{Curve, Law, Lookup};
use std::f64::consts::PI;
use std::sync::{LazyLock, OnceLock};

pub const MAX_PAA: f64 = 0.0005;
const STEP: f64 = 0.125;
const ANGLES: usize = 6;
const ELEVATIONS: usize = 48;
const POINTS: usize = 128;
const P: f64 = 5. / 3.;
// E[|x-y|^p] for independent amplitude-weighted pupil points.
const MOMENT: f64 = 1.676058196664317;

#[derive(Clone, Copy, Default)]
struct Kernel {
    // One minus normalized covariance for piston-free phase and Z tilt.
    phase: f64,
    tilt: f64,
    // Half the unit-gain residual structure function divided by D(rho).
    residual: [f64; ANGLES],
}

// For x=s²/2, phase correlation is M(-5/6,1,-x)-s^p/MOMENT,
// tilt correlation M(1/6,1,-x). Use Kummer's transformation at
// moderate x and subtract the leading power analytically at large x.
fn decorrelation(s: f64, a: f64, piston: bool) -> f64 {
    let x = s * s / 2.;
    let power = s.powf(P) / MOMENT;
    if x < 0.01 {
        let mut term = 1.;
        let mut sum = if piston { power } else { 0. };
        for n in 1..=6 {
            let k = n as f64;
            term *= -x * (a + k - 1.) / (k * k);
            sum -= term;
        }
        return sum;
    }
    if x > 32. {
        let mut sum = if piston { 0. } else { 1. };
        let mut term = 1.;
        for n in 1..=12 {
            let k = n as f64;
            term *= (a + k - 1.).powi(2) / (k * x);
            sum += term;
        }
        return 1. - sum * if piston { power } else { power * (5. / 6.) / x };
    }
    let mut term = (-x).exp();
    let mut sum = term;
    for n in 1..=120 {
        let k = n as f64;
        term *= x * (k - a) / (k * k);
        sum += term;
        if term < 1e-16 * sum {
            break;
        }
    }
    (1. - sum) + if piston { power } else { 0. }
}

impl Kernel {
    fn new(i: i32) -> Self {
        let s = (i as f64 * STEP).exp();
        let residual = std::array::from_fn(|j| {
            let c = ((j as f64 + 0.5) * PI / (2. * ANGLES as f64)).cos();
            let small = s.min(1. / s);
            let y = if small < 0.001 {
                small.powf(P) - P / 2. * (1. + (P - 2.) * c * c) * small * small
            } else {
                let u = 1. + small * small;
                1. + small.powf(P)
                    - 0.5 * ((u + 2. * small * c).powf(P / 2.) + (u - 2. * small * c).powf(P / 2.))
            };
            if s > 1. {
                y * s.powf(P)
            } else {
                y
            }
        });
        Self {
            phase: decorrelation(s, -5. / 6., true),
            tilt: decorrelation(s, 1. / 6., false),
            residual,
        }
    }
}
// Cover every log(s/rho) index including cubic support at both ends.
const BIN_CENTER: i32 = 192;
const OFFSET: i32 = BIN_CENTER + SHIFT;
static KERNEL: LazyLock<Vec<Kernel>> =
    LazyLock::new(|| (-OFFSET..=OFFSET).map(Kernel::new).collect());

pub(super) fn weights(t: f64) -> [f64; 4] {
    [
        -t * (t - 1.) * (t - 2.) / 6.,
        (t + 1.) * (t - 1.) * (t - 2.) / 2.,
        -(t + 1.) * t * (t - 2.) / 2.,
        (t + 1.) * t * (t - 1.) / 6.,
    ]
}

// Deposit the profile onto a log separation grid. Since log(s/rho)
// is a difference of grid indices, a single convolution serves every
// pointing angle and every radial quadrature node at this elevation.
fn profile(input: &Input, sin: f64, w: f64) -> (f64, Vec<Kernel>) {
    let mut bins = [0.; (2 * BIN_CENTER + 1) as usize];
    let mut total = 0.;
    for &(h, weight) in &input.turbulence {
        let (l, d) = input.ray(sin, h);
        let mass = weight * d;
        total += mass;
        let limit = (BIN_CENTER - 2) as f64;
        let x = ((MAX_PAA * l / w).ln() / STEP).clamp(-limit, limit);
        let i = x.floor();
        for (j, b) in weights(x - i).into_iter().enumerate() {
            bins[(i as i32 + BIN_CENTER - 1) as usize + j] += mass * b;
        }
    }
    let mut out = vec![Kernel::default(); POINTS + RANGE];
    if total > 0. && input.mode != 1 {
        for (i, mass) in bins.into_iter().enumerate().filter(|(_, v)| *v != 0.) {
            let u = mass / total;
            let start = (OFFSET - BIN_CENTER + SHIFT) as usize + i;
            for (dest, k) in out
                .iter_mut()
                .rev()
                .zip(&KERNEL[start + 1 - POINTS - RANGE..=start])
            {
                dest.phase += u * k.phase;
                dest.tilt += u * k.tilt;
                for (r, v) in dest.residual.iter_mut().zip(k.residual) {
                    *r += u * v
                }
            }
        }
    }
    (
        1.455 * (2. * PI / input.wavelength).powi(2) * total * w.powf(P),
        out,
    )
}

// Trapezoidal quadrature in log(rho/W). The stationary OTF is
// exp[-D(rho)/2 ((1-g)^2 + 2g * residual)], averaged over azimuth.
const SHIFT: i32 = 160;
const RANGE: usize = SHIFT as usize + 18;
struct Radius {
    index: usize,
    weight: f64,
    power: f64,
}
static RADII: LazyLock<Vec<Radius>> = LazyLock::new(|| {
    (-SHIFT..=17)
        .map(|i| {
            let r = (i as f64 * STEP).exp();
            Radius {
                index: (i + SHIFT) as usize,
                weight: STEP * r * r * (-r * r / 2.).exp(),
                power: r.powf(P),
            }
        })
        .collect()
});

fn peak(strength: f64, g: f64, kernels: &[Kernel]) -> f64 {
    let mut sum = 0.;
    for r in RADII.iter().rev() {
        let x = strength * r.power;
        if g == 0. {
            sum += r.weight * (-x).exp();
        } else {
            let base = (1. - g).powi(2);
            let angular = kernels[r.index]
                .residual
                .iter()
                .map(|a| (-x * (base + 2. * g * a.max(0.))).exp())
                .sum::<f64>();
            sum += r.weight * angular / ANGLES as f64;
        }
        if r.weight < sum * 1e-12 {
            break;
        }
    }
    sum.min(1.)
}

#[derive(Clone, Copy)]
pub struct Beam {
    pub core: f64,
    pub halo: f64,   // inverse squared width relative to the vacuum beam
    pub jitter: f64, // 4 times per-axis variance / divergence²
    pub gain: f64,
    pub correlation: f64,
}
impl Beam {
    pub const VACUUM: Self = Self {
        core: 1.,
        halo: 1.,
        jitter: 0.,
        gain: 0.,
        correlation: 0.,
    };
    fn partition(variance: f64, jitter: f64, h: f64) -> Self {
        // Conserve energy and the OTF peak. The independent Gaussian
        // tilt approximation can otherwise demand a negative halo.
        let jitter = jitter.min((1. / h - 1.).max(0.));
        let core = (-(variance - jitter).max(0.)).exp().min(h * (1. + jitter));
        let remainder = (h - core / (1. + jitter)).max(0.);
        let halo = if core == 1. {
            1.
        } else {
            (remainder / (1. - core - jitter * remainder)).clamp(1e-15, 1.)
        };
        Self {
            core,
            halo,
            jitter,
            ..Self::VACUUM
        }
    }
    pub fn intensity(self, t: f64) -> f64 {
        self.core * (-t).exp() + (1. - self.core) * self.halo * (-t * self.halo).exp()
    }
    pub fn mean(self, j: f64) -> f64 {
        self.core / (1. + j) + (1. - self.core) * self.halo / (1. + j * self.halo)
    }
    pub fn regime(self) -> usize {
        if self.jitter == 0. && self.core == 1. {
            return 0;
        }
        let fraction = self.core / ((1. + self.jitter) * self.mean(self.jitter));
        if fraction >= 0.8 {
            1
        } else if fraction <= 0.2 {
            3
        } else {
            2
        }
    }
}

pub struct Grid {
    cells: Vec<Beam>,
    cache: Vec<OnceLock<Option<Curve>>>,
    pieces: OnceLock<Vec<residual::Piece>>,
    variances: Vec<f64>,
    stride: usize,
    pub rayleigh: f64,
    adaptive: bool,
    empty: bool,
}
impl Grid {
    pub fn corrected(&self) -> bool {
        self.stride > 1
    }
    pub fn new(input: &Input, theta: f64) -> Self {
        let w = input.wavelength / (PI * theta);
        let stride = if input.mode == 1 { 1 } else { POINTS + 1 };
        let mut variances = Vec::with_capacity(ELEVATIONS + 1);
        let mut cells = Vec::with_capacity((ELEVATIONS + 1) * stride);
        for e in 0..=ELEVATIONS {
            let sin = (BRACKET.sin().ln() * e as f64 / ELEVATIONS as f64).exp();
            let k = 2. * PI / input.wavelength;
            variances.push(
                input.filtered_variance(sin, |z| [crate::pupil::gaussian(k * w * w / (2. * z))])[0],
            );
            let (strength, kernels) = profile(input, sin, w);
            let variance = strength * MOMENT;
            // The Gaussian Z projection accounts for p/2 of the
            // piston-free variance, by integration by parts.
            let tilt = variance * P / 2.;
            let free = Beam::partition(variance, tilt, peak(strength, 0., &[]));
            if input.mode == 1 {
                cells.push(free);
                continue;
            }
            let projected = (input.mode == 3).then(|| projection::partition(strength));
            for i in 0..=POINTS {
                let k = kernels[i + SHIFT as usize];
                let adaptive = input.mode == 2;
                let delta = if i == POINTS {
                    0.
                } else if adaptive {
                    k.phase
                } else {
                    k.tilt
                }
                .clamp(0., 1.);
                let correlation = 1. - delta;
                let gain = if input.unity { 1. } else { correlation };
                let residual = |d: f64| (1. - gain).powi(2) + 2. * gain * d.max(0.);
                let jitter = if i == POINTS {
                    0.
                } else {
                    tilt * residual(k.tilt)
                };
                let beam = if let Some((core, halo)) = projected {
                    // Independent Gaussian jitter on a tilt-removed beam does
                    // not reproduce the free OTF. Interpolate by the residual
                    // tilt fraction for continuity at zero controller gain.
                    let f = residual(k.tilt).min(1.);
                    let f = if i == POINTS { 0. } else { f };
                    Beam {
                        core: core + f * (free.core - core),
                        halo: halo + f * (free.halo - halo),
                        jitter,
                        ..free
                    }
                } else if i == POINTS || strength == 0. {
                    Beam::VACUUM
                } else {
                    Beam::partition(
                        variance * residual(delta),
                        jitter,
                        peak(strength, gain, &kernels[i..]),
                    )
                };
                cells.push(Beam {
                    gain,
                    correlation,
                    ..beam
                });
            }
        }
        Self {
            pieces: OnceLock::new(),
            cache: (0..cells.len()).map(|_| OnceLock::new()).collect(),
            cells,
            variances,
            stride,
            rayleigh: w / theta,
            adaptive: input.mode == 2,
            empty: input.turbulence.iter().all(|&(_, v)| v == 0.),
        }
    }
    pub fn variance(&self, log_cosecant: f64) -> f64 {
        let y = log_cosecant * ELEVATIONS as f64 / (-BRACKET.sin().ln());
        let i = (y as usize).clamp(1, ELEVATIONS - 2) - 1;
        crate::prepared::cubic(&self.variances[i..], y - i as f64 - 1.).max(0.)
    }
    pub fn sample(
        &self,
        log_cosecant: f64,
        paa: f64,
        mechanical: f64,
        policy: f64,
        fixed_bias: Option<f64>,
    ) -> Option<(Beam, Option<Lookup<'_>>)> {
        if self.stride > 1 && paa > MAX_PAA {
            return None;
        }
        if self.empty || (self.adaptive && paa == 0.) {
            let value = if self.corrected() { 1. } else { 0. };
            return Some((
                Beam {
                    gain: value,
                    correlation: value,
                    ..Beam::VACUUM
                },
                None,
            ));
        }
        let y = log_cosecant * ELEVATIONS as f64 / (-BRACKET.sin().ln());
        let x = if self.stride == 1 {
            0.
        } else if paa == 0. {
            POINTS as f64
        } else {
            ((MAX_PAA / paa).ln() / STEP).min(POINTS as f64)
        };
        let i = (y as usize).clamp(1, ELEVATIONS - 2) - 1;
        let j = if self.stride == 1 {
            0
        } else {
            (x as usize).clamp(1, POINTS - 2) - 1
        };
        let wx = if self.stride == 1 {
            [1., 0., 0., 0.]
        } else {
            weights(x - j as f64 - 1.)
        };
        let mut lookup = fixed_bias.map(|_| Lookup::new());
        let mut out = Beam {
            core: 0.,
            halo: 0.,
            ..Beam::VACUUM
        };
        for (r, wy) in weights(y - i as f64 - 1.).into_iter().enumerate() {
            let start = (i + r) * self.stride + j;
            for (k, (&v, b)) in self.cells[start..]
                .iter()
                .zip(wx)
                .take(self.stride)
                .enumerate()
            {
                let a = wy * b;
                if let Some(ref mut table) = lookup {
                    let slot = &self.cache[start + k];
                    if let Some(c) = slot.get_or_init(|| {
                        Curve::new(
                            Law::new(
                                v,
                                v.jitter + mechanical,
                                fixed_bias.unwrap_or_default(),
                                self.variances[i + r],
                            ),
                            policy,
                        )
                    }) {
                        table.push(c, a);
                    } else {
                        lookup = None;
                    }
                }
                out.core += a * v.core;
                out.halo += a * v.halo;
                out.jitter += a * v.jitter;
                out.gain += a * v.gain;
                out.correlation += a * v.correlation;
            }
        }
        out.core = out.core.clamp(0., 1.);
        out.halo = out.halo.clamp(1e-15, 1.);
        out.jitter = out.jitter.max(0.);
        out.gain = out.gain.clamp(0., 1.);
        out.correlation = out.correlation.clamp(0., 1.);
        Some((out, lookup))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decorrelated_beacon_and_zero_gain_limits() {
        let independent = vec![
            Kernel {
                phase: 1.,
                tilt: 1.,
                residual: [1.; ANGLES]
            };
            RANGE
        ];
        for x in [0.01, 0.1, 1., 10., 100.] {
            let free = peak(x, 0., &[]);
            assert_eq!(free, peak(x, 0., &independent));
            assert!((peak(x, 1., &independent) - peak(2. * x, 0., &[])).abs() < 1e-14);
            let beam = Beam::partition(x * MOMENT, x * MOMENT * P / 2., free);
            assert!((beam.mean(beam.jitter) - free).abs() < 1e-13);
        }
    }

    #[test]
    fn gaussian_tilt_limits() {
        assert!((1.455 * MOMENT * P / 2. - 2.03222056345548).abs() < 1e-13);
        let tilt = |s| decorrelation(s, 1. / 6., false);
        assert!((tilt(1e-5) / 1e-10 - 1. / 12.).abs() < 1e-10);
        assert!((2. * tilt(1e15) - 2.).abs() < 2.1e-5);
    }
}
