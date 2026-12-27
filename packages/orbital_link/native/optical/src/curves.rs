// Prepared centered-tracking CDFs. Accumulate the distribution of log X
// once, then convolve with the Gaussian log-amplitude law. Cache only
// elevation / point-ahead nodes actually touched by a link.
use super::Law;
use crate::{
    channel::{normal_cdf, RULE},
    pointing::scaled_i0,
    prepared::cubic,
    uplink::weights,
};
use std::sync::LazyLock;

const SCALE: f64 = 6.;
const HALF: usize = 48;
static SMOOTH: LazyLock<[f64; 2 * HALF + 1]> =
    LazyLock::new(|| std::array::from_fn(|i| normal_cdf((i as f64 - HALF as f64) / SCALE)));

// The scaled Bessel function is smooth near zero. At large arguments
// use its inverse-power expansion (all omitted terms below 1e-8 relative).
fn bessel(x: f64) -> f64 {
    if x >= 32. {
        let y = 1. / (8. * x);
        return (1. + y * (1. + y * (4.5 + y * (37.5 + y * 459.375))))
            / (2. * std::f64::consts::PI * x).sqrt();
    }
    static TAB: LazyLock<Vec<f64>> = LazyLock::new(|| {
        (-1_i32..=4098)
            .map(|i| {
                let x = i as f64 / 128.;
                if x < 0. {
                    scaled_i0(-x) * (-2. * x).exp()
                } else {
                    scaled_i0(x)
                }
            })
            .collect()
    });
    let r = 128. * x;
    cubic(&TAB[r as usize..], r.fract())
}

pub struct Curve {
    start: f64,
    scale: f64,
    values: Vec<f64>,
    quantile: f64,
}

impl Curve {
    fn cdf(&self, z: f64) -> f64 {
        let x = z * self.scale + self.start;
        if x <= 1. {
            return 0.;
        }
        let i = x as usize;
        if i >= self.values.len() - 2 {
            return 1.;
        }
        cubic(&self.values[i - 1..], x - i as f64)
    }

    pub fn new(l: Law, p: f64) -> Option<Self> {
        let std = l.v.sqrt();
        let width = l.log_variance.sqrt();
        if (p > 0. && p < 1e-4)
            || std < 0.015
            || width > 8. * std
            || l.j > 6. * std
            || l.v > 16.
            || l.bias != 0.
        {
            return None;
        }
        let scale = SCALE / std;
        // Gaussian padding beyond the part of the CDF used for inversion.
        let left = (scale * (12. * width + 12.)).min(2400.).ceil() as usize;
        let right = (scale * 10. * width).ceil() as usize + HALF;
        let mut mass = vec![0.; left + right + 1];
        let center = left as f64 - scale * l.mean.ln();
        let mut add = |power: f64, weight: f64| {
            let x = (power * scale + center).clamp(1., (left + right - 2) as f64);
            let i = x as usize;
            for (v, w) in mass[i - 1..].iter_mut().zip(weights(x - i as f64)) {
                *v += weight * w;
            }
        };
        let c = l.beam.core;
        let h = l.beam.halo;
        let mut offset = |t: f64, weight: f64| {
            let a = c.ln() - t;
            let d = ((1. - c) * h).ln() - h * t;
            let b = (2. * (a - d).exp()).sqrt();
            if b > 1e8 {
                add(a, weight);
                return;
            }
            // Change variable to log radius near zero. In the body of
            // the Rice density resolve both its unit width and the width
            // of the smoothing kernel in log power.
            if b > 12. && b * std > 6. {
                // Standard-normal quadrature in r-b with the residual
                // Rice factor. The omitted r<0 tail is negligible here.
                for &(x, w) in &HERMITE {
                    let u = b + x;
                    add(a + 2. * (x / b).ln_1p(), weight * w * u * bessel(b * u));
                }
                return;
            }
            let mut r = b + 8.;
            // Discard only a disk with probability below 5e-12.
            let end = (b - 8.).max(3e-6);
            let step = (-std.min(1.) * 1.5).exp();
            while r > end {
                let lo = (r - 2.5).max(r * step).max(end);
                let half = (r - lo) * 0.5;
                for (x, w) in RULE {
                    for u in [r - half * (1. - x), r - half * (1. + x)] {
                        let m =
                            weight * half * w * u * (-0.5 * (u - b).powi(2)).exp() * bessel(b * u);
                        add(d + 2. * u.ln() - 2_f64.ln(), m);
                    }
                }
                r = lo;
            }
        };
        if l.j == 0. {
            offset(0., 1.);
        } else if l.j <= 0.43 * std && l.j <= 0.65 {
            let rule = if l.j <= 0.21 * std && l.j <= 0.25 {
                LAGUERRE_4
            } else {
                LAGUERRE_8
            };
            for &(x, w) in rule {
                offset(l.j * x, w);
            }
        } else {
            let mut r = 0.;
            while r < 8. {
                let end = (r + 2_f64).min((r * r + 7. * std / l.j).sqrt()).min(8.);
                let half = (end - r) / 2.;
                for (x, w) in RULE {
                    for u in [r + half * (1. - x), r + half * (1. + x)] {
                        offset(l.j * u * u / 2., half * w * u * (-u * u / 2.).exp());
                    }
                }
                r = end;
            }
        }
        let mut values = vec![0.; mass.len()];
        // Each mass contributes a step with only a finite transition.
        let mut tail = 0.;
        for (i, &m) in mass.iter().enumerate() {
            if i > HALF {
                tail += mass[i - HALF - 1];
            }
            values[i] += tail;
            if m != 0. {
                let start = i.saturating_sub(HALF);
                for (v, w) in values[start..].iter_mut().zip(&SMOOTH[start + HALF - i..]) {
                    *v += m * w;
                }
            }
        }
        let mut curve = Self {
            start: left as f64 + scale * l.v / 2.,
            scale: width * scale,
            values,
            quantile: 0.,
        };
        if p > 0. {
            let i = curve.values.partition_point(|&v| v < p);
            if i <= HALF + 2 || i + 2 >= curve.values.len() {
                return None;
            }
            let mut low = 0.;
            let mut high = 1.;
            for _ in 0..24 {
                let x = (low + high) / 2.;
                if cubic(&curve.values[i - 2..], x) < p {
                    low = x;
                } else {
                    high = x;
                }
            }
            curve.quantile = (i as f64 - 1. + low - curve.start) / curve.scale;
        }
        Some(curve)
    }
}

#[derive(Clone, Copy)]
pub struct Lookup<'a> {
    nodes: [Option<(&'a Curve, f64)>; 16],
    count: usize,
}
impl<'a> Lookup<'a> {
    pub fn new() -> Self {
        Self {
            nodes: [None; 16],
            count: 0,
        }
    }
    pub fn push(&mut self, curve: &'a Curve, weight: f64) {
        self.nodes[self.count] = Some((curve, weight));
        self.count += 1;
    }
    fn sum(&self, f: impl Fn(&Curve) -> f64) -> f64 {
        self.nodes[..self.count]
            .iter()
            .flatten()
            .map(|(c, w)| w * f(c))
            .sum()
    }
    pub fn reserve(&self, l: Law) -> f64 {
        (self.sum(|c| c.quantile) * l.log_variance.sqrt()).exp()
    }
    pub fn cdf(&self, l: Law, ratio: f64) -> f64 {
        let z = (ratio / l.mean).ln() / l.log_variance.sqrt();
        self.sum(|c| c.cdf(z)).clamp(0., 1.)
    }
}

// Gauss-Laguerre rules for slowly varying conditional distributions.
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

// Eight-point normal quadrature, weights include sqrt(2π).
const HERMITE: [(f64, f64); 8] = [
    (-4.1445471861258945, 0.00028228278602621646),
    (-2.8024858612875416, 0.024151915187061473),
    (-1.636519042435108, 0.2938768674600927),
    (-0.5390798113513752, 0.9350030718823197),
    (0.5390798113513752, 0.9350030718823197),
    (1.636519042435108, 0.2938768674600927),
    (2.8024858612875416, 0.024151915187061473),
    (4.1445471861258945, 0.00028228278602621646),
];
