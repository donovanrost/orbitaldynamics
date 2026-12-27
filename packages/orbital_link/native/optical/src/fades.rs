// Unit-mean lognormal modulation of a coherent field plus circular
// Gaussian speckle. All intensities here are relative to vacuum.
#[path = "curves.rs"]
mod curves;
use crate::{
    channel::{integral, normal_cdf, normal_integral},
    pointing::scaled_i0,
    prepared,
    uplink::Beam,
};
pub use curves::{Curve, Lookup};
use std::f64::consts::PI;

// Integrate the layer Fresnel filter sin²(κ²z/2k) against the squared
// Gaussian pupil transform. The point limit is one. Use the binomial
// expansion at large u to avoid subtracting nearly equal powers.
pub fn gaussian(u: f64) -> f64 {
    let a = 5. / 6.;
    let c = (a * PI / 2.).cos();
    if u > 32. {
        let t = u.recip().powi(2);
        return a * (1. - a) / 2. / c
            * u.powf(a - 2.)
            * (1. - (2. - a) * (3. - a) / 12. * t * (1. - (4. - a) * (5. - a) / 30. * t));
    }
    (u.hypot(1.).powf(a) * (a * 1_f64.atan2(u)).cos() - u.powf(a)) / c
}

#[derive(Clone, Copy)]
pub struct Law {
    beam: Beam,
    j: f64,
    bias: f64,
    v: f64,
    pub mean: f64,
    pub log_variance: f64,
}
impl Law {
    pub fn aperture(self) -> f64 {
        self.v
    }
    pub fn new(beam: Beam, j: f64, bias: f64, v: f64) -> Self {
        // t = j/2 times a noncentral chi-square. Its Laplace transform
        // gives moments even with deterministic mispointing.
        let laplace = |u: f64| {
            let a = (1. + j * u).recip();
            if bias == 0. {
                a
            } else {
                a * (-bias * u * a).exp()
            }
        };
        let c = beam.core;
        let h = beam.halo;
        let d = (1. - c) * h;
        let mean = c * laplace(1.) + d * laplace(h);
        let second =
            c * c * laplace(2.) + 4. * c * d * laplace(1. + h) + 2. * d * d * laplace(2. * h);
        let log_variance = v + if mean > 1e-150 {
            (second / (mean * mean)).ln().max(0.)
        } else {
            // A far off-axis mean and especially its square can underflow.
            let log_laplace = |u: f64| -bias * u / (1. + j * u) - (j * u).ln_1p();
            let plus = |x: f64, y: f64| {
                if x == f64::NEG_INFINITY {
                    y
                } else {
                    x.max(y) + (-(x - y).abs()).exp().ln_1p()
                }
            };
            let m = plus(c.ln() + log_laplace(1.), d.ln() + log_laplace(h));
            let a = 2. * c.ln() + log_laplace(2.);
            let b = 4_f64.ln() + c.ln() + d.ln() + log_laplace(1. + h);
            let e = 2_f64.ln() + 2. * d.ln() + log_laplace(2. * h);
            (plus(plus(a, b), e) - 2. * m).max(0.)
        };
        Self {
            beam,
            j,
            bias,
            v,
            mean,
            log_variance,
        }
    }

    // At fixed pointing offset X=(B/2) Rice²(sqrt(2A/B),1).
    // Integrate over Y only where the Rice CDF changes appreciably.
    fn conditional(self, t: f64, log_power: f64) -> f64 {
        let c = self.beam.core;
        let h = self.beam.halo;
        let a = c.ln() - t;
        let d = ((1. - c) * h).ln() - t * h;
        let std = self.v.sqrt();
        let q = log_power + self.v / 2.;
        if d == f64::NEG_INFINITY {
            return if std == 0. {
                (a < q) as u8 as f64
            } else {
                normal_cdf((q - a) / std)
            };
        }
        let b = (2. * (a - d).exp()).sqrt();
        let radius = |x: f64| (2. * (q - d - std * x).exp()).sqrt();
        if std == 0. {
            return 1. - prepared::survival(b, radius(0.));
        }
        if b > 9. && b * std > 2. {
            // Integrate along the narrow Rice density instead, using
            // log1p to retain the deterministic coherent limit.
            if b > 1e9 {
                return normal_cdf((q - a) / std);
            }
            return (-4..4)
                .map(|i| {
                    integral(i as f64 * 2.25, (i + 1) as f64 * 2.25, |x| {
                        let r = b + x;
                        r * scaled_i0(b * r)
                            * (-x * x / 2.).exp()
                            * normal_cdf((q - a - 2. * (x / b).ln_1p()) / std)
                    })
                })
                .sum();
        }
        let bound = |r: f64| ((q - d - 2. * r.ln() + 2_f64.ln()) / std).clamp(-9., 9.);
        let lo = bound(b + 9.);
        let hi = bound((b - 9.).max(0.));
        let mut total = normal_cdf(lo);
        if hi > lo {
            total += {
                // Resolve the transition in radius as well as normal mass.
                let pieces = (std * (b + 4.) * (hi - lo) / 6.).ceil().clamp(1., 128.) as usize;
                let dx = (hi - lo) / pieces as f64;
                (0..pieces)
                    .map(|i| {
                        let x = lo + i as f64 * dx;
                        normal_integral(x, x + dx, |y| 1. - prepared::survival(b, radius(y)))
                    })
                    .sum::<f64>()
            };
        }
        total
    }

    pub fn cdf(self, log_power: f64) -> f64 {
        if self.j == 0. {
            return self.conditional(self.bias, log_power).clamp(0., 1.);
        }
        let b = (2. * self.bias / self.j).sqrt();
        if self.beam.core == 1. && self.v == 0. {
            return prepared::survival(b, (-2. * log_power.min(0.) / self.j).sqrt());
        }
        let offset = |x: f64| self.j / 2. * (b + x).powi(2);
        let density = |x: f64| (b + x) * scaled_i0(b * (b + x)) * (-x * x / 2.).exp();
        let f = |x: f64| density(x) * self.conditional(offset(x), log_power);
        // A near-deterministic core can cross the threshold between all
        // the quadrature nodes. Split around that radius explicitly.
        let lo = -b.min(9.);
        let center = self.beam.core.ln() - log_power - self.v / 2.;
        let diffuse = (1. - self.beam.core) * self.beam.halo;
        let scatter = diffuse * (-self.beam.halo * center.max(0.) - log_power - self.v / 2.).exp();
        let width = (self.v + 2. * scatter.min(1.)).sqrt();
        let mut x = lo;
        let mut sum = 0.;
        for t in [
            center - 7. * width,
            center,
            center + 7. * width,
            f64::INFINITY,
        ] {
            let limit = ((2. * t.max(0.) / self.j).sqrt() - b).min(9.);
            while x < limit {
                let end = (x + 1.5).min(limit);
                sum += refine(x, end, integral(x, end, f), &f, 0);
                x = end;
            }
        }
        sum.clamp(0., 1.)
    }

    pub fn reserve(self, p: f64) -> f64 {
        if p == 0. || self.mean == 0. {
            return 1.;
        }
        let m = self.mean.ln();
        if self.beam.core == 1. && self.v == 0. {
            if self.j == 0. {
                return 1.;
            }
            let b = (2. * self.bias / self.j).sqrt();
            let r = crate::pointing::quantile(b, p);
            return (-self.j * r * r / 2. - m).exp();
        }
        // Invert in log power and log probability. A factor of two is
        // an upper bound on the median by Markov's inequality.
        let mut hi = 2_f64.ln();
        let mut lo = -1.;
        let residual = |x| (self.cdf(m + x).max(1e-30) / p).ln();
        let mut a = residual(lo);
        while a > 0. {
            hi = lo;
            lo *= 2.;
            if lo < -1500. {
                return 0.;
            }
            a = residual(lo);
        }
        let mut b = residual(hi);
        for _ in 0..48 {
            let f = (-a / (b - a)).clamp(0.1, 0.9);
            let x = lo + (hi - lo) * f;
            let y = residual(x);
            if y.abs() < 1e-9 || hi - lo < 1e-10 {
                return x.exp();
            }
            if y > 0. {
                hi = x;
                b = y;
            } else {
                lo = x;
                a = y;
            }
        }
        lo.exp()
    }
}

fn refine(lo: f64, hi: f64, whole: f64, f: &impl Fn(f64) -> f64, depth: usize) -> f64 {
    let mid = (lo + hi) / 2.;
    let a = integral(lo, mid, f);
    let b = integral(mid, hi, f);
    if depth == 18 || (a + b - whole).abs() < 1e-11 + 1e-8 * whole {
        a + b
    } else {
        refine(lo, mid, a, f, depth + 1) + refine(mid, hi, b, f, depth + 1)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn point_and_wide_pupil_limits() {
        assert_eq!(gaussian(0.), 1.);
        // Direct integration of t^(-11/6) exp(-ut) (1-cos t).
        for (u, f) in [
            (0.001, 0.9908920090358708),
            (1., 0.22795716998450277),
            (32.01, 0.004703112888965638),
            (1e9, 8.484793505148914e-12),
        ] {
            assert!((gaussian(u) / f - 1.).abs() < 1e-9);
        }
        assert!((gaussian(32.) / gaussian(32.0000001) - 1.).abs() < 1e-7);
        assert!(gaussian(1e12) > 0.);
    }

    #[test]
    fn exponential_speckle_and_pure_pointing() {
        let halo = Law::new(
            Beam {
                core: 0.,
                halo: 0.1,
                ..Beam::VACUUM
            },
            0.,
            0.,
            0.,
        );
        assert!((halo.log_variance - 2_f64.ln()).abs() < 1e-14);
        for p in [1e-9_f64, 0.001, 0.01, 0.5] {
            assert!((halo.reserve(p) + (-p).ln_1p()).abs() < 1e-9);
            let pointing = Law::new(Beam::VACUUM, 0.7, 0., 0.);
            let q = pointing.reserve(p) * pointing.mean;
            assert!((q - p.powf(0.7)).abs() < 1e-14);
            assert!((pointing.cdf(q.ln()) - p).abs() < 1e-14);
        }
    }

    #[test]
    fn nearly_deterministic_core_crossing() {
        let law = Law::new(Beam::VACUUM, 40., 0., 0.2);
        // An exponential log pointing loss convolved with a normal.
        let x = (1e-4 * law.mean).ln();
        let expected = ((x + 0.1) / 40. + 0.1 / 1600.).exp();
        assert!((law.cdf(x) - expected).abs() < 1e-8);
        let off_axis = Law::new(Beam::VACUUM, 0., 1000., 0.2);
        assert_eq!(off_axis.log_variance, 0.2);
    }

    #[test]
    fn prepared_and_direct_joint_laws_agree() {
        for (core, halo, j, v, bias) in [
            (0.9, 0.02, 0.12, 0.24, 0.),
            (0.25, 0.07, 1., 0.12, 0.),
            (0., 0.06, 0.2, 0.4, 0.),
            (0.01, 0.003, 35., 0.002, 0.036),
        ] {
            let l = Law::new(
                Beam {
                    core,
                    halo,
                    ..Beam::VACUUM
                },
                j,
                bias,
                v,
            );
            let curve = Curve::new(l, 0.001).unwrap();
            let mut t = Lookup::new();
            t.push(&curve, 1.);
            let q = t.reserve(l);
            assert!((10. * (q / l.reserve(0.001)).log10()).abs() < 0.01);
            for ratio in [q, 0.01, 0.1, 0.5, 1., 2.] {
                let x = ratio * l.mean;
                let p = l.cdf(x.ln());
                assert!((t.cdf(l, x) - p).abs() < 1e-5 + 0.001 * p);
            }
            assert!(Curve::new(l, 1e-9).is_none());
        }
    }
}
