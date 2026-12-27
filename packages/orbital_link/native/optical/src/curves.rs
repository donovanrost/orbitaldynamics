// Prepared constant-bias CDFs. Accumulate the distribution of log X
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
    values: Box<[f32]>,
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
        cubic(
            &std::array::from_fn::<_, 4, _>(|k| self.values[i - 1 + k] as f64),
            x - i as f64,
        )
    }

    pub fn new(l: Law, p: f64) -> Option<Self> {
        let std = l.v.sqrt();
        let width = l.log_variance.sqrt();
        // Limit the grid extent and the number of offset panels. Very
        // small tail probabilities need more precision than this table.
        if (p > 0. && p < 1e-4)
            || std < 0.015
            || width > 64. * std
            || l.j > 256.
            || l.j * l.beam.halo > 12.
            || l.v > 16.
            || l.bias > 4.
        {
            return None;
        }
        let scale = SCALE / std;
        // Gaussian padding beyond the part of the CDF used for inversion.
        let left = (scale * (12. * width + 12.)).ceil() as usize;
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
            if b > 12. && b * std > 6. {
                // Standard-normal quadrature in r-b with the residual
                // Rice factor. The omitted r<0 tail is negligible here.
                for &(x, w) in &HERMITE {
                    let u = b + x;
                    add(a + 2. * (x / b).ln_1p(), weight * w * u * bessel(b * u));
                }
                return;
            }
            // Trapezoids in log radius. Resolve both the unit-width
            // density around b and the Gaussian smoothing in log power.
            let step = (0.45 * std).min(0.65 / (b + 2.));
            let factor = (-step).exp();
            let mut u = b + 8.;
            let end = (b - 8.).max(3e-6);
            let mut power = d + 2. * u.ln() - 2_f64.ln();
            while u > end {
                let m = weight * step * u * u * (-0.5 * (u - b).powi(2)).exp() * bessel(b * u);
                add(power, m);
                u *= factor;
                power -= 2. * step;
            }
        };
        if l.j < 1e-28 {
            offset(l.bias, 1.);
        } else if l.bias == 0. && l.j <= 0.43 * std && l.j <= 0.65 {
            let rule = if l.j <= 0.21 * std && l.j <= 0.25 {
                LAGUERRE_4
            } else {
                LAGUERRE_8
            };
            for &(x, w) in rule {
                offset(l.j * x, w);
            }
        } else {
            // Integrate the offset in units of its per-axis deviation.
            // Deep in the halo only h*t changes the power scale. In the
            // crossover the speckle itself broadens the conditional law.
            let bias = (2. * l.bias / l.j).sqrt();
            let mut x = -bias.min(8.);
            while x < 8. {
                let r = bias + x;
                let t = l.j * r * r / 2.;
                let log_ratio = ((1. - c) * h).ln() - c.ln() + t * (1. - h);
                let blur = std.max((0.5 * log_ratio).exp().min(1.));
                let slope = if log_ratio > 14. { h } else { 1. };
                let step = 7. * blur / (l.j * slope);
                let end = (x + 2.).min(x + step / ((r * r + step).sqrt() + r)).min(8.);
                let half = (end - x) / 2.;
                for (v, w) in RULE {
                    for y in [x + half * (1. - v), x + half * (1. + v)] {
                        let u = bias + y;
                        offset(
                            l.j * u * u / 2.,
                            half * w * u * (-y * y / 2.).exp() * bessel(bias * u),
                        );
                    }
                }
                x = end;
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
        let start = left as f64 + scale * l.v / 2.;
        let mut quantile = 0.;
        if p > 0. {
            let i = values.partition_point(|&v| v < p);
            if i <= HALF + 2 || i + 2 >= values.len() {
                return None;
            }
            let mut low = 0.;
            let mut high = 1.;
            for _ in 0..24 {
                let x = (low + high) / 2.;
                if cubic(&values[i - 2..], x) < p {
                    low = x;
                } else {
                    high = x;
                }
            }
            quantile = (i as f64 - 1. + low - start) / (width * scale);
        }
        // Keep at most 352 probabilities per cell. Invert before trimming
        // and decimating so allocation retains full quadrature precision.
        let first = values.partition_point(|&v| v < 1e-9).saturating_sub(3);
        let last = (values.partition_point(|&v| v < 1. - 1e-8) + 3).min(values.len());
        if last < first + 4 {
            return None;
        }
        let stride = (last - first).div_ceil(352).max(1);
        let values = values[first..last]
            .iter()
            .step_by(stride)
            .map(|&x| x as f32)
            .collect();
        Some(Self {
            start: (start - first as f64) / stride as f64,
            scale: width * scale / stride as f64,
            values,
            quantile,
        })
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
