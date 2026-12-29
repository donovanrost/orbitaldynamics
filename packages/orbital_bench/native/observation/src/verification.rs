//! Independent stationary bench measurements for the fixed identity scene.
//! Units and statistical screens are registered in tracker_verification.md.
use crate::guidance::product;
use core::array::from_fn;
use orbital_foundation_rotation::Quaternion;
type Q = [f64; 4];
type V = [f64; 3];
const ARCSEC: f64 = 648000. / core::f64::consts::PI;
pub const SAMPLES: usize = 16384;

// Optical measurements and stationary gyro check in tracker_verification.md.
const RESIDUAL_ARCSEC: f64 = 1.9;
const SCATTER_FACTOR: f64 = 1.25;
const VARIANCE_ARCSEC2: V = [2.44, 2.44, 1.64];
const DEVIATION_DEG_H: V = [0.33, 0.050, 0.040];
const STEP_URAD_S: f64 = 1.000001;

pub fn inverse(q: Q) -> Q {
    Quaternion(q).conjugate().0
}
pub(crate) fn rotation(q: Q) -> bool {
    (q.iter().map(|x| x * x).sum::<f64>() - 1.).abs() < 1e-10
}
pub(crate) fn principal(q: Q) -> Q {
    if q[0] < 0. { q.map(|x| -x) } else { q }
}
pub(crate) fn vector(q: Q) -> V {
    from_fn(|i| 2. * ARCSEC * q[i + 1])
}

/// Simultaneous optical pairs in acquisition order. Use one batch per site.
#[derive(Default)]
pub struct Batch {
    sum: Q,
    mean: V,
    m2: V,
    count: u32,
}
impl Batch {
    pub fn add(&mut self, reference: Q, tracker: Q) -> Option<()> {
        if !rotation(reference) || !rotation(tracker) || self.count == 256 {
            return None;
        }
        let q = principal(product(inverse(reference), tracker));
        // Only the near-identity chart is supported.
        if q[0] < 0.999 {
            return None;
        }
        self.count += 1;
        for (s, x) in self.sum.iter_mut().zip(q) {
            *s += x
        }
        for (i, x) in vector(q).into_iter().enumerate() {
            let d = x - self.mean[i];
            self.mean[i] += d / self.count as f64;
            self.m2[i] += d * (x - self.mean[i]);
        }
        Some(())
    }
    pub fn fit<S: nav::Sqrt>(&self) -> Option<Q> {
        (self.count == 64).then(|| Quaternion(self.sum).normalize_with(S::sqrt).0.0)
    }
    pub fn verify<S: nav::Sqrt>(&self, fit: Q) -> Option<Optical> {
        if self.count != 256 || !rotation(fit) {
            return None;
        }
        Some(Optical {
            fit,
            count: self.count,
            residual: vector(principal(product(
                Quaternion(self.sum).normalize_with(S::sqrt).0.0,
                inverse(fit),
            ))),
            scatter: self.m2.map(|v| S::sqrt(v / 255.)),
        })
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Optical {
    pub fit: Q,
    pub count: u32,
    pub residual: V,
    pub scatter: V,
}
impl Optical {
    pub fn valid(&self) -> bool {
        self.count == 256
            && rotation(self.fit)
            && self.fit[0] >= 0.999
            && self.residual.iter().all(|x| x.is_finite())
            && self.scatter.iter().all(|x| x.is_finite() && *x > 0.)
    }
    pub fn admits(&self) -> bool {
        self.valid()
            && self.residual.iter().map(|x| x * x).sum::<f64>() <= RESIDUAL_ARCSEC * RESIDUAL_ARCSEC
            && self
                .scatter
                .iter()
                .zip(VARIANCE_ARCSEC2)
                .all(|(x, v)| x * x <= SCATTER_FACTOR * SCATTER_FACTOR * v)
    }
}

#[derive(Default)]
struct Blocks {
    sum: V,
    previous: V,
    squares: V,
}
/// Streaming nonoverlapping block means. One endpoint per second, rad/s.
#[derive(Default)]
pub struct Stationary {
    n: usize,
    previous: V,
    minimum: V,
    blocks: [Blocks; 3],
}
const WIDTH: [usize; 3] = [1, 128, 1024];
impl Stationary {
    pub fn add(&mut self, value: V) -> Option<()> {
        if self.n >= SAMPLES || !value.iter().all(|x| x.is_finite() && x.abs() < 0.05) {
            return None;
        }
        if self.n > 0 {
            for (i, x) in value.iter().enumerate() {
                let d = (x - self.previous[i]).abs() * 1e6;
                if d > 0. && (self.minimum[i] == 0. || d < self.minimum[i]) {
                    self.minimum[i] = d
                }
            }
        }
        self.previous = value;
        self.n += 1;
        for (b, m) in self.blocks.iter_mut().zip(WIDTH) {
            for (s, x) in b.sum.iter_mut().zip(value) {
                *s += x
            }
            if self.n.is_multiple_of(m) {
                for i in 0..3 {
                    let d = b.sum[i] - b.previous[i];
                    if self.n > m {
                        b.squares[i] += d * d
                    }
                }
                b.previous = b.sum;
                b.sum = [0.; 3];
            }
        }
        Some(())
    }
    pub fn finish<S: nav::Sqrt>(&self) -> Option<Noise> {
        (self.n == SAMPLES).then(|| Noise {
            count: self.n as u32,
            increment: self.minimum,
            deviation: from_fn(|i| {
                let m = WIDTH[i];
                self.blocks[i]
                    .squares
                    .map(|v| S::sqrt(v / (2 * (SAMPLES / m - 1)) as f64) * ARCSEC / m as f64)
            }),
        })
    }
}
#[derive(Clone, Copy, Debug, Default)]
pub struct Noise {
    pub count: u32,
    pub increment: V,
    pub deviation: [V; 3],
}
impl Noise {
    pub fn valid(&self) -> bool {
        self.count == SAMPLES as u32
            && self
                .increment
                .iter()
                .chain(self.deviation.iter().flatten())
                .all(|x| x.is_finite() && *x >= 0.)
    }
    pub fn admits(&self) -> bool {
        self.valid()
            && self.increment.iter().all(|x| *x > 0. && *x <= STEP_URAD_S)
            && self
                .deviation
                .iter()
                .zip(DEVIATION_DEG_H)
                .all(|(v, max)| v.iter().all(|x| *x > 0. && *x <= max))
    }
}
#[derive(Clone, Copy, Debug)]
pub struct Evidence {
    pub optical: Optical,
    pub gyros: [Noise; 2],
}
impl Evidence {
    pub fn valid(&self) -> bool {
        self.optical.valid() && self.gyros.iter().all(Noise::valid)
    }
    pub fn admits(&self) -> bool {
        self.optical.admits() && self.gyros.iter().all(Noise::admits)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    struct Math;
    impl nav::Sqrt for Math {
        fn sqrt(x: f64) -> f64 {
            x.sqrt()
        }
    }
    #[test]
    fn simultaneous_pairs_correct_on_right() {
        let pose = [0.8, 0.6, 0., 0.];
        let bias = Quaternion([1., 0., 0.001, 0.])
            .normalize_with(f64::sqrt)
            .0
            .0;
        let raw = product(pose, bias);
        let mut b = Batch::default();
        assert!(b.add([0.; 4], raw).is_none());
        assert!(b.fit::<Math>().is_none());
        for i in 0..64 {
            b.add(pose, if i % 2 == 0 { raw } else { raw.map(|x| -x) })
                .unwrap()
        }
        let correction = inverse(b.fit::<Math>().unwrap());
        assert!(
            product(raw, correction)
                .iter()
                .zip(pose)
                .all(|(a, b)| (a - b).abs() < 1e-14)
        );
        assert!(product(correction, raw)[3].abs() > 0.001);
        assert!(b.verify::<Math>(bias).is_none());
    }
    #[test]
    fn linear_ramp_has_known_allan_deviation() {
        let mut record = Stationary::default();
        assert!(record.finish::<Math>().is_none());
        for i in 0..SAMPLES {
            record.add([i as f64 * 1e-9; 3]).unwrap()
        }
        let noise = record.finish::<Math>().unwrap();
        for (v, m) in noise.deviation.iter().zip(WIDTH) {
            assert!((v[0] - m as f64 * 1e-9 * ARCSEC / 2f64.sqrt()).abs() < 1e-12)
        }
        assert!(!noise.admits());
    }
}
