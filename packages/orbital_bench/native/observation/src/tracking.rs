//! Speed envelope for the recorded identity hold, 5I plant and four axial wheels.
//! See observation.md for the gain, sensor and fault assumptions.
use super::{SECOND, Tick};
use orbital_foundation_rotation::{Reference, Vector3};

pub fn fixed(r: &Reference) -> bool {
    let [w, x, y, z] = r.attitude.0;
    w.abs() == 1.
        && [x, y, z] == [0.; 3]
        && r.rate_inertial_rad_s.vector() == Vector3::ZERO
        && r.acceleration_inertial_rad_s2.vector() == Vector3::ZERO
}

fn norm<S: nav::Sqrt>(v: [f64; 3]) -> f64 {
    let sum = v
        .into_iter()
        .fold(0., |s, x| (s + (x * x).next_up()).next_up());
    S::sqrt(sum).next_up()
}

fn microdegrees(x: f64) -> Option<u64> {
    if !x.is_finite() || x < 0. {
        return None;
    }
    // 57,295,780 > 180e6/pi. Truncate then add one unless already integral.
    let upper = (x * 57_295_780.).next_up();
    let n = upper as u64;
    n.checked_add(u64::from(upper != n as f64))
}

#[derive(Clone, Copy, Debug)]
pub struct Envelope {
    pub angle: u64,
    pub speed: u64,
}

impl Envelope {
    pub fn initial<S: nav::Sqrt>(t: &Tick) -> Option<Self> {
        Self::start::<S>(t, 10)
    }
    fn start<S: nav::Sqrt>(t: &Tick, r: u64) -> Option<Self> {
        if !fixed(&t.reference)
            || t.bound_udeg < 50
            || t.attitude.sample.0 != t.now
            || !t.estimate.attitude.0.into_iter().all(f64::is_finite)
            || !t.estimate.body_rate.0.into_iter().all(f64::is_finite)
        {
            return None;
        }
        let [w, x, y, z] = t.estimate.attitude.0;
        // The principal angle is at most pi, even at a half turn.
        let ratio = (2. * norm::<S>([x, y, z]) / w.abs()).next_up();
        let error = microdegrees(ratio.min(4.))?.min(180_000_000);
        Some(Self {
            angle: error.checked_add(t.bound_udeg)?,
            speed: microdegrees(norm::<S>(t.estimate.body_rate.0))?.checked_add(r)?,
        })
    }

    /// Enclose one held command. The gyroscopic plant term does no work.
    pub fn advance(&mut self) -> Option<u64> {
        self.hold(50, 10)
    }
    fn hold(&mut self, k: u64, r: u64) -> Option<u64> {
        let pose = self.angle.checked_add(k)?.div_ceil(100);
        let rate = self.speed.checked_add(r)?.checked_mul(26)?.div_ceil(100);
        let growth = pose + rate + 1;
        self.integrate(growth)
    }

    // Integrated diagonal gains are in [0,h]. The true-rate part of
    // damping contracts each component, even with independent wheel loss.
    fn damped(&mut self, k: u64, r: u64) -> Option<u64> {
        let pose = self.angle.checked_add(k)?.div_ceil(100);
        let rate = r.checked_mul(16)?.div_ceil(100);
        let cross = r.checked_mul(self.speed)?.div_ceil(57_295_779);
        let feedback = self
            .speed
            .checked_add(r)?
            .checked_mul(3)?
            .div_ceil(57_295_779);
        self.integrate(
            pose.checked_add(rate)?
                .checked_add(cross)?
                .checked_add(feedback)?
                .checked_add(1)?,
        )
    }

    fn integrate(&mut self, growth: u64) -> Option<u64> {
        self.angle = self
            .angle
            .checked_add(self.speed)?
            .checked_add(growth.div_ceil(2))?;
        self.speed = self.speed.checked_add(growth)?;
        Some(growth)
    }
}

use super::candidate::Forecast;

pub(super) fn small_command(u: [f64; 4]) -> bool {
    let sum = u.into_iter().fold(0., |s, x| (s + x.abs()).next_up());
    microdegrees((sum / 5.).next_up()).is_some_and(|a| a <= 10_000)
}

impl Forecast {
    pub fn knowledge(&self, j: usize) -> u64 {
        self.drift[j].max(15000 + self.trial.design.allowance())
    }
}

// Verify the lag assumption by induction using the tighter comparison
// for both selectors. This bounds speed growth, not torque. The separate
// absolute command bound follows from the pose and rate limits below.
pub(super) fn settled<S: nav::Sqrt>(t: &Tick, f: &Forecast) -> bool {
    let Some(mut b) = Envelope::start::<S>(t, f.rate) else {
        return false;
    };
    let w = b.speed;
    if w > 5000 || f.rate > w {
        return false;
    }
    for j in 0..10 {
        let k = f.knowledge(j);
        if k > 50_000 || b.damped(k, f.rate).is_none_or(|a| a > (10_000 - w) / 10) {
            return false;
        }
    }
    b.angle <= 50_000
}

#[inline(never)]
pub fn evidence<S: nav::Sqrt>(
    t: &Tick,
    hi: u64,
    duration: u64,
    forecast: Option<&super::candidate::Forecast>,
) -> Option<[u64; 3]> {
    let holds = hi
        .checked_add(duration)?
        .checked_sub(t.now)?
        .div_ceil(SECOND);
    if !(1..=11).contains(&holds) {
        return None;
    }
    if forecast.is_some() && (hi != t.now || duration != 10 * SECOND) {
        return None;
    }
    let r = forecast.map_or(10, |f| f.rate);
    let mut bound = Envelope::start::<S>(t, r)?;
    let error = bound.angle - t.bound_udeg;
    let speed = bound.speed;
    let mut growth = 0;
    for j in 0..holds {
        let k = forecast.map_or(50, |f| f.knowledge(j as usize));
        growth = if forecast.is_some_and(|f| f.trial.damping) {
            bound.damped(k, r)?
        } else {
            bound.hold(k, r)?
        };
    }
    Some([error, speed, growth])
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn independent_attenuation_and_overflow() {
        for gains in [[0.; 3], [1.; 3], [0., 0.5, 1.], [1., 0., 0.]] {
            let mut b = Envelope {
                angle: 2000,
                speed: 500,
            };
            let a = b.damped(16000, 400).unwrap();
            for h in [0.25, 0.5, 1.] {
                let v = [300., -400., 0.];
                let forcing = [180., 64., 0.];
                let norm = (0..3)
                    .map(|i| {
                        let x: f64 = (1. - 0.16 * h * gains[i]) * v[i] + h * gains[i] * forcing[i];
                        x * x
                    })
                    .sum::<f64>()
                    .sqrt();
                assert!(norm <= 500. + h * a as f64);
            }
        }
        let mut b = Envelope {
            angle: 0,
            speed: u64::MAX,
        };
        assert_eq!(b.damped(1, 2), None);
        assert!(!small_command([0.001; 4]));
        assert!(small_command([0.0001; 4]));
    }

    #[test]
    fn reject_invalid_magnitudes() {
        for value in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY, -1.] {
            assert_eq!(microdegrees(value), None);
        }
    }

    #[test]
    fn constant_maximum_axial_torque() {
        // 0.02 Nm / 5 kg m² about a principal axis, initially at rest.
        let mut b = Envelope {
            angle: 23_000_000,
            speed: 0,
        };
        for t in 1..=10 {
            let a = 0.004_f64.to_degrees() * 1e6;
            assert!(b.advance().unwrap() as f64 >= a);
            assert!(b.speed as f64 >= a * t as f64);
            assert!(b.angle as f64 >= 23e6 + a * (t * t) as f64 / 2.);
        }
    }
}
