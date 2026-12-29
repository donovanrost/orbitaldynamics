//! Equal-time comparison on the fixed hold. See attitude_crosscheck.md.
//! Only the relative rotation is observable. Never correct from the camera.
use crate::guidance::product;
use crate::{
    SECOND,
    verification::{inverse, principal, rotation, vector},
};
use control::estimator::Message;
use orbital_foundation_rotation::Quaternion;
type V = [f64; 3];
pub type Reading = Message<Quaternion>;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Class {
    Precision,
    Narrow,
}

impl Class {
    pub fn datum(self) -> f64 {
        match self {
            Self::Precision => 0.25,
            Self::Narrow => 0.5,
        }
    }
    pub fn noise(self) -> V {
        match self {
            Self::Precision => [1.; 3],
            Self::Narrow => [6., 1., 1.],
        }
    }
    fn variance(self) -> V {
        let [x, y, z] = self.noise();
        [x * x + 1.44, y * y + 1.44, z * z + 0.64]
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
#[repr(u8)]
pub enum Status {
    #[default]
    Warmup,
    Checked,
    Coast,
    Malformed,
    Missing,
    Scatter,
    Bound,
    Jump,
    Rolling,
    Bench,
}
impl Status {
    pub fn failed(self) -> bool {
        !matches!(self, Self::Warmup | Self::Checked | Self::Coast)
    }
}

#[derive(Default)]
pub struct Check {
    mean: V,
    m2: V,
    ring: [V; 4],
    next: u16,
    length: u8,
    gaps: u8,
    pub(crate) status: Status,
    since: u16,
}

pub const DELIVERY_NS: u64 = 300_000_000;

/// Structural validation is independent of the sensor's quality flag.
pub fn well_formed(m: &Reading, now: u64) -> bool {
    now.checked_sub(SECOND) == Some(m.sample)
        && m.arrival == m.sample + DELIVERY_NS
        && rotation(m.value.0)
}

fn difference(a: &Reading, b: &Reading) -> Option<V> {
    let v = vector(principal(product(inverse(a.value.0), b.value.0)));
    v.iter().all(|x| x.abs() <= 1024.).then_some(v)
}

impl Check {
    pub(crate) fn refuse_bench(&mut self) {
        self.status = Status::Bench;
        self.since = 45;
    }
    pub fn since(&self) -> u16 {
        self.since
    }

    /// Call once per tick from the first batch delivery (45 s).
    #[inline(never)]
    pub fn observe<S: nav::Sqrt>(
        &mut self,
        class: Class,
        now: u64,
        tracker: Option<&Reading>,
        camera: Option<&Reading>,
    ) -> Status {
        if self.status.failed() {
            return self.status;
        }
        let expected = 45 + self.next as u64;
        let result = if now != expected * SECOND
            || expected > 370
            || tracker.is_some_and(|m| !well_formed(m, now))
            || camera.is_some_and(|m| !well_formed(m, now))
        {
            Status::Malformed
        } else if let (Some(a), Some(b)) = (tracker.filter(|m| m.valid), camera.filter(|m| m.valid))
        {
            self.gaps = 0;
            match difference(a, b) {
                None => Status::Malformed,
                Some(v) if self.next < 256 => self.batch::<S>(class, v),
                Some(v) => self.monitor(class, v),
            }
        } else if self.next < 256 || self.gaps == 2 {
            Status::Missing
        } else {
            self.gaps += 1;
            self.length = 0;
            Status::Coast
        };
        self.next += 1;
        if self.status != result {
            self.since = expected as u16;
        }
        self.status = result;
        result
    }

    fn batch<S: nav::Sqrt>(&mut self, class: Class, v: V) -> Status {
        let n = f64::from(self.next + 1);
        for (i, x) in v.into_iter().enumerate() {
            let delta = x - self.mean[i];
            self.mean[i] += delta / n;
            self.m2[i] += delta * (x - self.mean[i]);
        }
        if self.next < 255 {
            return Status::Warmup;
        }
        let mut squared = 0.;
        for (i, s2) in class.variance().into_iter().enumerate() {
            if self.m2[i] > 255. * 1.25 * 1.25 * s2 {
                return Status::Scatter;
            }
            let b = self.mean[i].abs() + 3.77 * S::sqrt(s2) / 16. + class.datum() + 0.01;
            squared += b * b;
        }
        if squared <= 36. {
            Status::Checked
        } else {
            Status::Bound
        }
    }

    fn monitor(&mut self, class: Class, v: V) -> Status {
        let residual: V = core::array::from_fn(|i| v[i] - self.mean[i]);
        self.ring[self.length as usize % 4] = residual;
        self.length += 1;
        for (i, s2) in class.variance().into_iter().enumerate() {
            let x = residual[i];
            if x * x > 25. * s2 * (257. / 256.) {
                return Status::Jump;
            }
            if self.length >= 4 {
                let sum = self.ring.iter().map(|v| v[i]).sum::<f64>();
                if sum * sum > 16. * 25. * s2 * (65. / 256.) {
                    return Status::Rolling;
                }
            }
        }
        Status::Checked
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    struct Root;
    impl nav::Sqrt for Root {
        fn sqrt(x: f64) -> f64 {
            x.sqrt()
        }
    }
    fn reading(k: u64, arcsec: f64) -> Reading {
        let x = (arcsec / 7200.).to_radians();
        Reading {
            sample: (k - 1) * SECOND,
            arrival: k * SECOND - 700_000_000,
            valid: true,
            value: Quaternion([(1. - x * x).sqrt(), x, 0., 0.]),
        }
    }
    fn tick(c: &mut Check, k: u64, x: Option<f64>) -> Status {
        c.observe::<Root>(
            Class::Precision,
            k * SECOND,
            Some(&reading(k, 0.)),
            x.map(|v| reading(k, v)).as_ref(),
        )
    }
    fn admitted() -> Check {
        let mut c = Check::default();
        for k in 45..300 {
            assert_eq!(tick(&mut c, k, Some(0.)), Status::Warmup);
        }
        assert_eq!(tick(&mut c, 300, Some(0.)), Status::Checked);
        c
    }
    #[test]
    fn relative_only() {
        let mut a = reading(45, 2.);
        let mut b = reading(45, -1.);
        let v = difference(&a, &b).unwrap();
        let q = [0., 0., 1., 0.];
        a.value = Quaternion(product(q, a.value.0));
        b.value = Quaternion(product(q, b.value.0).map(|x| -x));
        assert_eq!(difference(&a, &b), Some(v));
    }
    #[test]
    fn consecutive_and_latched() {
        let mut c = admitted();
        for k in 301..304 {
            assert_eq!(tick(&mut c, k, Some(5.)), Status::Checked);
        }
        assert_eq!(tick(&mut c, 304, None), Status::Coast);
        for k in 305..308 {
            assert_eq!(tick(&mut c, k, Some(5.)), Status::Checked);
        }
        assert_eq!(tick(&mut c, 308, Some(5.)), Status::Rolling);
        assert_eq!(tick(&mut c, 309, Some(0.)), Status::Rolling);
        assert_eq!(c.since(), 308);
        let mut c = admitted();
        assert_eq!(tick(&mut c, 301, Some(8.)), Status::Jump);
        let mut c = admitted();
        for k in 301..303 {
            assert_eq!(tick(&mut c, k, None), Status::Coast);
        }
        assert_eq!(tick(&mut c, 303, None), Status::Missing);
    }
    #[test]
    fn invalid_quality_counts_as_absence() {
        let flagged = |k| Reading {
            valid: false,
            ..reading(k, 0.)
        };
        let observe = |c: &mut Check, k: u64, tracker: &Reading, camera: &Reading| {
            c.observe::<Root>(Class::Precision, k * SECOND, Some(tracker), Some(camera))
        };
        assert_eq!(
            observe(&mut Check::default(), 45, &reading(45, 0.), &flagged(45)),
            Status::Missing
        );
        let mut c = admitted();
        assert_eq!(
            observe(&mut c, 301, &flagged(301), &reading(301, 0.)),
            Status::Coast
        );
        assert_eq!(
            observe(&mut c, 302, &reading(302, 0.), &flagged(302)),
            Status::Coast
        );
        assert_eq!(tick(&mut c, 303, None), Status::Missing);
        assert_eq!(
            observe(&mut admitted(), 301, &reading(301, 0.), &flagged(300)),
            Status::Malformed
        );
    }

    #[test]
    fn bad_evidence() {
        assert_eq!(tick(&mut Check::default(), 45, None), Status::Missing);
        for x in [f64::NAN, 1100.] {
            assert_eq!(tick(&mut admitted(), 301, Some(x)), Status::Malformed);
        }
        let a = reading(301, 0.);
        for b in [
            reading(300, 0.),
            Reading {
                arrival: a.arrival + 1,
                ..a
            },
            Reading {
                value: Quaternion([0.; 4]),
                ..a
            },
        ] {
            assert_eq!(
                admitted().observe::<Root>(Class::Precision, 301 * SECOND, None, Some(&b)),
                Status::Malformed
            );
        }
        for (sign, want) in [(1., Status::Bound), (-1., Status::Scatter)] {
            let mut c = Check::default();
            for k in 45..=300 {
                tick(&mut c, k, Some(if k % 2 == 0 { 8. } else { 8. * sign }));
            }
            assert_eq!(c.status, want);
        }
    }
}
