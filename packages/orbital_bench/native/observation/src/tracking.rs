//! Speed envelope for the recorded identity hold, 5I plant and four axial wheels.
//! See observation.md for the gain, sensor and fault assumptions.
use super::{SECOND, Tick};

pub fn fixed(r: &control::Reference) -> bool {
    let [w, x, y, z] = r.attitude;
    w.abs() == 1. && [x, y, z] == [0.; 3] && r.rate == [0.; 3] && r.acceleration == [0.; 3]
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
            || !t.estimate.attitude.into_iter().all(f64::is_finite)
            || !t.estimate.body_rate.into_iter().all(f64::is_finite)
        {
            return None;
        }
        let [w, x, y, z] = t.estimate.attitude;
        // The principal angle is at most pi, even at a half turn.
        let ratio = (2. * norm::<S>([x, y, z]) / w.abs()).next_up();
        let error = microdegrees(ratio.min(4.))?.min(180_000_000);
        Some(Self {
            angle: error.checked_add(t.bound_udeg)?,
            speed: microdegrees(norm::<S>(t.estimate.body_rate))?.checked_add(r)?,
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
        self.angle = self
            .angle
            .checked_add(self.speed)?
            .checked_add(growth.div_ceil(2))?;
        self.speed = self.speed.checked_add(growth)?;
        Some(growth)
    }
}

pub(super) fn evidence<S: nav::Sqrt>(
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
        let k = forecast.map_or(50, |f| {
            f.drift[j as usize].max(15000 + super::candidate::ALLOWANCE)
        });
        growth = bound.hold(k, r)?;
    }
    Some([error, speed, growth])
}

#[cfg(test)]
mod tests {
    use super::*;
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
