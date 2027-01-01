use super::*;
use control::estimator::{Event, Output, Packet};

#[derive(Debug, Clone, Copy)]
pub struct Delivery {
    pub now: u64,
    pub tracker: Option<Message<Q>>,
    pub gyro: Option<Message<V>>,
    pub wheels: Option<Message<[f64; 4]>>,
}
fn reading<A>(now: u64, value: A) -> Option<Message<A>> {
    Some(Message {
        sample: now,
        arrival: now,
        valid: true,
        value,
    })
}
impl Delivery {
    pub fn new(now: u64, q: Q, w: V, h: [f64; 4]) -> Self {
        Self {
            now,
            tracker: reading(now, q),
            gyro: reading(now, w),
            wheels: reading(now, h),
        }
    }
    fn inject(&mut self, case: &str) {
        let k = self.now / T;
        match (case, k) {
            ("stale", 360) => self.tracker.as_mut().unwrap().sample -= T,
            ("future", 7) => self.tracker.as_mut().unwrap().sample += 1,
            ("arrival", 7) => self.tracker.as_mut().unwrap().arrival += 1,
            ("outage", 363..=365) => self.tracker = None,
            ("faults", 0 | 4 | 5 | 8 | 9) => self.wheels = None,
            ("faults", 7) => self.wheels.as_mut().unwrap().sample -= 1,
            ("faults", 11 | 370) => self.tracker = None,
            ("faults", 14) => self.wheels.as_mut().unwrap().valid = false,
            ("faults", 16) => self.wheels.as_mut().unwrap().sample += 1,
            ("faults", 19) => self.wheels.as_mut().unwrap().sample -= T,
            ("faults", 21) => self.gyro = None,
            ("faults", 23) => {
                self.tracker.as_mut().unwrap().valid = false;
                self.wheels.as_mut().unwrap().value[2] = 0.21;
            }
            ("faults", 24) => self.wheels.as_mut().unwrap().arrival += 1,
            _ => (),
        }
    }
}
pub fn small(angle: f64) -> Q {
    let half = angle * 0.5;
    let x = half * half;
    Q([
        1. + x * (-0.5 + x * (1. / 24. + x * (-1. / 720. + x / 40320.))),
        0.,
        0.,
        half * (1. + x * (-1. / 6. + x * (1. / 120. + x * (-1. / 5040. + x / 362880.)))),
    ])
}
pub struct Instruments<'a> {
    pub replay: Option<&'a [Delivery]>,
    pub case: &'a str,
    pub log: &'a mut Vec<Delivery>,
    pub seed: u64,
    pub mid: Option<u64>,
}
impl Instruments<'_> {
    fn draw(&mut self) -> f64 {
        self.seed = self.seed.wrapping_mul(6364136223846793005).wrapping_add(1);
        ((self.seed >> 32) as f64 + 0.5) / 4294967296. - 0.5
    }
    fn observe(&mut self, t: u64, s: sim::SensorSample) -> Delivery {
        if t == 0 {
            // Seven PV rows, six components and two uniforms per normal.
            for _ in 0..84 {
                self.draw();
            }
        }
        let q = s
            .attitude
            .product(small((self.draw() * 60e-6 + 10e-6).to_radians()));
        let z = s.body_rate_rad_s.0[2] + self.draw() * 2e-7;
        let h = s.wheel_momentum_nms;
        Delivery::new(t, q, V([0., 0., z]), [0., 0., h[2] + 1e-7, h[3] - 1e-7])
    }
}
impl sim::Sensors for Instruments<'_> {
    fn midpoint(&mut self, at: u64, _: V) -> Result<(), Error> {
        assert!(self.mid.replace(at).is_none());
        Ok(())
    }
    fn endpoint(
        &mut self,
        now: u64,
        truth: sim::SensorSample,
    ) -> Result<sim::Measurements<'_>, Error> {
        assert_eq!(
            self.mid.take(),
            self.log.last().map(|p| p.now + (now - p.now) / 2)
        );
        let mut packet = match self.replay {
            Some(rows) => rows[self.log.len()],
            None => self.observe(now, truth),
        };
        if packet.now != now {
            return Err(TIME);
        }
        packet.inject(self.case);
        self.log.push(packet);
        let p = self.log.last().unwrap();
        Ok(sim::Measurements {
            mid: None,
            end: p.gyro,
            tracker: p.tracker,
            wheels: p.wheels.as_ref().map(|m| Message {
                sample: m.sample,
                arrival: m.arrival,
                valid: m.valid,
                value: m.value.as_slice(),
            }),
        })
    }
}
pub struct StandIn;
impl sim::Estimator for StandIn {
    fn estimate(&mut self, p: Packet) -> Output {
        let q = p.tracker.unwrap_or(Message {
            sample: p.now,
            arrival: p.now,
            valid: false,
            value: Q([1., 0., 0., 0.]),
        });
        let valid = q.valid
            && p.end
                .is_some_and(|g| g.valid && g.sample == p.now && g.arrival == p.now);
        Output {
            message: Message {
                sample: q.sample,
                arrival: q.arrival,
                valid,
                value: control::Estimate {
                    attitude: q.value,
                    body_rate: p.end.map_or(V::ZERO, |g| g.value),
                },
            },
            event: if valid {
                Event::Accepted
            } else {
                Event::Malformed
            },
            nis: None,
            bound_udeg: 50,
        }
    }
}
impl Delivery {
    pub fn bits(&self) -> [u64; 11] {
        let [a, b, c, d] = self.tracker.unwrap().value.0;
        let [x, y, z] = self.gyro.unwrap().value.0;
        let [i, j, k, l] = self.wheels.unwrap().value;
        [a, b, c, d, x, y, z, i, j, k, l].map(f64::to_bits)
    }
}
