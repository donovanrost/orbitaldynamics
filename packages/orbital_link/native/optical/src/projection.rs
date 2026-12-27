// Gaussian-pupil piston and Z-tilt projection. Coordinates are in units of
// launch radius. X,Y have density exp(-|x|²)/π, D(x)=2s |x|^p.
use super::{MOMENT, P};
use std::f64::consts::PI;
use std::sync::LazyLock;

const T: f64 = MOMENT * P / 2.;
const STEP: f64 = 0.125;

// M(r)=E|x-Y|^p and M'(r)/r by Kummer transformation.
fn kernel(r2: f64) -> (f64, f64) {
    let mut a = MOMENT / 2_f64.powf(P / 2.) * (-r2).exp();
    let mut b = a * P;
    let (mut m, mut g) = (a, b);
    for n in 1..200 {
        let k = n as f64;
        a *= r2 * (k + P / 2.) / (k * k);
        b *= r2 * (k + P / 2.) / (k * (k + 1.));
        m += a;
        g += b;
        if a < 1e-15 * m {
            break;
        }
    }
    (m, g)
}

// Integrate separately over separation d=X-Y and midpoint (X+Y)/2,
// which are independent. Compress the distribution of the residual
// structure function onto a fine log grid before taking Laplace transforms.
fn projected() -> Vec<(f64, f64)> {
    let mut bins = vec![0.; 32768];
    let mut pupil = Vec::new();
    let mut radial = Vec::new();
    for (x, w) in nodes(0., 5., 6) {
        let weight = 2. * x * (-x * x).exp() * w;
        let (m, g) = kernel(x * x);
        pupil.push((2. * m - MOMENT + (T - 2. * g) * x * x, weight));
        radial.push((x / 2_f64.sqrt(), weight));
    }
    let angle: Vec<_> = (0..16)
        .map(|i| ((i as f64 + 0.5) * PI / 32.).cos())
        .collect();
    for (u, w) in nodes(-20., 2.2, 28) {
        let d = u.exp();
        let base = d.powf(P) + T * d * d / 2.;
        let weight = w * d * d * (-d * d / 2.).exp() / angle.len() as f64;
        for &(m, v) in &radial {
            for &c in &angle {
                let grad = |a: f64| (m * c + a) * kernel(m * m + a * a + 2. * a * m * c).1;
                let delta = base - d * (grad(d / 2.) - grad(-d / 2.));
                let q = (delta.ln() * 768. + 28000.).clamp(0., 32766.);
                let i = q as usize;
                bins[i] += weight * v * (1. - q.fract());
                bins[i + 1] += weight * v * q.fract();
            }
        }
    }
    let terms: Vec<_> = bins
        .into_iter()
        .enumerate()
        .filter(|&(_, w)| w > 0.)
        .map(|(i, w)| (((i as f64 - 28000.) / 768.).exp(), w))
        .collect();
    (-65..=162)
        .map(|i| {
            let s = (i as f64 * STEP).exp();
            let core = pupil
                .iter()
                .map(|&(v, w)| w * (-s * v / 2.).exp())
                .sum::<f64>()
                .powi(2);
            let peak = terms.iter().map(|&(v, w)| w * (-s * v).exp()).sum::<f64>();
            (core, ((peak - core) / (1. - core)).clamp(1e-15, 1.))
        })
        .collect()
}

fn nodes(lo: f64, hi: f64, n: usize) -> Vec<(f64, f64)> {
    let half = (hi - lo) / (2. * n as f64);
    (0..n)
        .flat_map(|i| {
            let mid = lo + (2 * i + 1) as f64 * half;
            crate::channel::RULE
                .into_iter()
                .flat_map(move |(x, w)| [(mid - half * x, half * w), (mid + half * x, half * w)])
        })
        .collect()
}

pub(super) fn partition(s: f64) -> (f64, f64) {
    static TABLE: LazyLock<Vec<(f64, f64)>> = LazyLock::new(projected);
    if s == 0. {
        return (1., 1.);
    }
    let x = s.ln() / STEP;
    if x < -64. {
        // The diffuse peak starts at second order. Continue the
        // tabulated halo width linearly in strength at the weak end.
        return (
            (-s * (MOMENT - T)).exp(),
            (TABLE[1].1 * s * 8_f64.exp()).max(1e-15),
        );
    }
    if x > 160. {
        return (0., super::peak(s, 0., &[]));
    }
    let i = x.floor();
    let mut c = 0.;
    let mut h = 0.;
    for (&(a, b), w) in TABLE[(i as i32 + 64) as usize..]
        .iter()
        .zip(super::weights(x - i))
    {
        c += a * w;
        h += b * w;
    }
    (c.clamp(0., 1.), h.clamp(1e-15, 1.))
}

#[cfg(test)]
mod tests {
    #[test]
    fn gaussian_projection() {
        // Independent radial Laguerre and separation Legendre integrals.
        for (s, c, h) in [
            (3.1097, 0.4636, 0.0296),
            (24.3866, 0.0072, 0.0271),
            (80.5982, 0., 0.0054),
        ] {
            let (a, b) = super::partition(s);
            assert!(
                (a - c).abs() < 0.00015 && (b - h).abs() < 0.00015,
                "{a} {b}"
            );
        }
    }
}
