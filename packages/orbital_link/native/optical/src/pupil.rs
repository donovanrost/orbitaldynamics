//! Plane-wave weak log-irradiance variance. Each layer is weighted by
//! its own propagation distance, for both launch and receive pupils.
use std::{f64::consts::PI, sync::OnceLock};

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

// The Fourier transform of the pupil autocorrelation is the squared
// normalized amplitude. Convolve it with the radial Fresnel spectrum
// q^(-8/3) sin²(q²/2) dq on a common log grid. A shift by ln d then
// costs only a dot product. d = (D/2) sqrt(k/z).
const RES: usize = 128;
const STEP: usize = 8;
const LOW: usize = 6;
const HIGH: usize = 14;
const END: usize = (LOW + HIGH) * RES / STEP;
pub struct Annulus(Vec<f64>);

// Smoothly average rapid oscillations before they alias on the log grid.
fn blend(x: f64) -> f64 {
    let a = (x - 1.).clamp(0., 1.);
    a * a * (3. - 2. * a)
}
fn spectrum() -> &'static [f64] {
    static WEIGHTS: OnceLock<Vec<f64>> = OnceLock::new();
    WEIGHTS.get_or_init(|| {
        let mut w: Vec<_> = (-(20 * RES as i32)..8 * RES as i32)
            .map(|i| {
                let q = (i as f64 / RES as f64).exp();
                let phase = q * q;
                let a = blend(phase / 100.);
                q.powf(-5. / 3.) * ((1. - a) * (phase / 2.).sin().powi(2) + 0.5 * a)
            })
            .collect();
        let sum: f64 = w.iter().sum();
        for x in &mut w {
            *x /= sum
        }
        w
    })
}
fn power(u: f64, e: f64) -> f64 {
    let exact = || (2. * (libm::j1(u) - e * libm::j1(e * u)) / (u * (1. - e * e))).powi(2);
    if u <= 64. {
        return exact();
    }
    // Average the large-argument J1 carrier, retaining the beat between
    // the two edges until the *width* is also large in Fresnel units.
    let beat = u * (1. - e);
    let avg = 4. / (PI * u.powi(3) * (1. - e * e).powi(2))
        * ((1. - e.sqrt()).powi(2) + 2. * e.sqrt() * (1. - (1. - blend(beat / 64.)) * beat.cos()));
    if u >= 128. {
        avg
    } else {
        let a = blend(u / 64.);
        (1. - a) * exact() + a * avg
    }
}
impl Annulus {
    pub fn new(e: f64) -> Self {
        let w = spectrum();
        let f: Vec<_> = (0..w.len() + END * STEP)
            .map(|i| power((i as f64 / RES as f64 - (20 + LOW) as f64).exp(), e))
            .collect();
        let values = (0..=END)
            .map(|i| {
                let s = &f[i * STEP..i * STEP + w.len()];
                let mut a = [0.; 4];
                for (x, y) in s.as_chunks::<4>().0.iter().zip(w.as_chunks::<4>().0) {
                    for j in 0..4 {
                        a[j] += x[j] * y[j]
                    }
                }
                a.iter().sum()
            })
            .collect();
        Self(values)
    }
    pub fn at(&self, d2: f64) -> f64 {
        let x = (0.5 * d2.ln() + LOW as f64) * (RES / STEP) as f64;
        if x < 1. {
            return 1.
                - (1. - self.0[1]) * ((x - 1.) * (5. / 3.) * (STEP as f64 / RES as f64)).exp();
        }
        if x >= (END - 1) as f64 {
            return self.0[END - 1]
                * ((x - (END - 1) as f64) * (-7. / 3.) * (STEP as f64 / RES as f64)).exp();
        }
        let i = x as usize;
        let t = x - i as f64;
        let [a, b, c, d] = self.0[i - 1..=i + 2] else {
            unreachable!()
        };
        b + 0.5 * t * (c - a + t * (2. * a - 5. * b + 4. * c - d + t * (3. * (b - c) + d - a)))
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn annular_fresnel_integral() {
        // Direct Bessel quadrature at 8192 samples per natural log unit,
        // normalized by -Gamma(-5/6) cos(5 pi/12) / 4.
        for (e, reference) in [
            (
                0.,
                [
                    0.90436565,
                    0.54814895,
                    0.047090727,
                    1.5194006e-7,
                    1.52766e-14,
                ],
            ),
            (
                0.3,
                [
                    0.89810334,
                    0.52504796,
                    0.051475218,
                    1.8170548e-7,
                    1.83001e-14,
                ],
            ),
            (
                0.9,
                [
                    0.85457247,
                    0.38957315,
                    0.071489978,
                    1.6328723e-6,
                    1.67630e-13,
                ],
            ),
            (
                0.999,
                [
                    0.84439656,
                    0.36303671,
                    0.069691163,
                    2.4573380e-4,
                    7.36296e-11,
                ],
            ),
        ] {
            let p = Annulus::new(e);
            assert_eq!(p.at(0.), 1.);
            for (d, a) in [0.3, 1., 4., 1000., 1e6].into_iter().zip(reference) {
                assert!((p.at(d * d) / a - 1.).abs() < if e <= 0.9 { 0.005 } else { 0.02 });
            }
            assert!((p.at(1e16) / p.at(1e14) * 10_f64.powf(7. / 3.) - 1.).abs() < 1e-12);
        }
    }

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
}
