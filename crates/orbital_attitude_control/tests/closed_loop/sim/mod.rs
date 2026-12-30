use orbital_foundation_rotation::{Quaternion, RadPerSec, RadPerSec2, Reference, Vector3};
mod bench;
mod capacity;
mod determination;
mod plant;
mod score;
mod stats;
mod study;
use super::{direct, policy::*, Row};
use orbital_attitude_control::*;
use plant::*;
pub use score::Score;

#[derive(Clone, Copy, Debug)]
pub struct Scenario {
    pub policy: Policy,
    pub window: u64,
    pub outage: (usize, usize),
    pub estimate_delay: u64,
    pub rate_noise: f64,
    pub offset: Vector3,
    pub motion: Motion,
    pub seed: u64,
    pub noisy: bool,
    pub latency: u64,
    pub gain: f64,
    pub rating: f64,
    pub angle: f64,
    pub ticks: usize,
    pub partial: bool,
    pub inject: fn(usize, &mut Input),
}
impl Default for Scenario {
    fn default() -> Self {
        Self {
            policy: Policy::Reuse,
            window: 2 * T,
            outage: (0, 0),
            estimate_delay: 0,
            rate_noise: 2e-5,
            offset: Vector3::ZERO,
            motion: Motion::Constant(1e-3),
            seed: 0x510e527fade682d1,
            noisy: false,
            latency: 0,
            gain: 1.,
            rating: f64::INFINITY,
            angle: 2.,
            ticks: 300,
            partial: false,
            inject: |_, _| {},
        }
    }
}

// SplitMix64, https://prng.di.unimi.it/splitmix64.c
struct Noise(u64);
impl Noise {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9e3779b97f4a7c15);
        let mut x = self.0;
        x = (x ^ (x >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
        x = (x ^ (x >> 27)).wrapping_mul(0x94d049bb133111eb);
        x ^ (x >> 31)
    }
    fn draw(&mut self, bound: f64) -> f64 {
        let x = self.next();
        ((x >> 11) as f64 / (1u64 << 52) as f64 - 1.) * bound
    }
}

type Sample = (Message<Estimate>, Message<Wheels>);
struct Sensors {
    attitude: Noise,
    feedback: Noise,
    queue: [Option<Sample>; 3],
}
impl Sensors {
    fn new(seed: u64) -> Self {
        Self {
            attitude: Noise(seed),
            feedback: Noise(!seed),
            queue: [None; 3],
        }
    }
    fn deliver(&mut self, s: Scenario, p: &Plant, k: usize, mut input: Input) -> Input {
        let now = input.now;
        let mut value = Estimate {
            attitude: p.q,
            body_rate: p.rate,
        };
        let mut h = p.h;
        if s.noisy {
            let mut half = || self.attitude.draw((10_f64 / 3600.).to_radians());
            value.attitude = product(p.q, unit(Quaternion([1., half(), half(), half()])));
            value.body_rate = Vector3(p.rate.0.map(|w| w + self.attitude.draw(s.rate_noise)));
            h = h.map(|v| v + self.feedback.draw(1e-4));
        }
        if s.offset != Vector3::ZERO {
            for (rate, bias) in value.body_rate.0.iter_mut().zip(s.offset.0) {
                *rate += bias;
            }
        }
        let arrival = now + s.latency;
        let sample = (
            Message {
                sample: now,
                arrival: arrival + s.estimate_delay,
                valid: true,
                value,
            },
            Message {
                sample: now,
                arrival,
                valid: true,
                value: h,
            },
        );
        let delay = (s.latency + s.estimate_delay).div_ceil(T) as usize;
        assert!(delay < 3);
        self.queue[(k + delay) % 3] = Some(sample);
        if let Some((e, f)) = self.queue[k % 3].take() {
            input.estimate = Some(e);
            input.feedback = Some(f);
        }
        if s.estimate_delay != 0 {
            assert_eq!(s.latency, 0);
            input.feedback = Some(sample.1);
        }
        let (start, gap) = s.outage;
        if (start..start + gap).contains(&k) {
            input.estimate = None;
        }
        (s.inject)(k, &mut input);
        input
    }
}

const AXIS: Vector3 = Vector3([2. / 3., -1. / 3., 2. / 3.]);
#[derive(Clone, Copy, Debug)]
pub enum Motion {
    Constant(f64),
    Harmonic,
}
impl Motion {
    fn at(self, now: u64) -> Reference {
        let t = seconds(now);
        let (angle, rate, acceleration) = match self {
            Self::Constant(w) => (t * w, w, 0.),
            Self::Harmonic => {
                let f = std::f64::consts::TAU / 100.;
                let (sin, cos) = (f * t).sin_cos();
                (
                    1e-3 * t + 2e-4 * (1. - cos) / f,
                    1e-3 + 2e-4 * sin,
                    2e-4 * f * cos,
                )
            }
        };
        Reference {
            attitude: rotation(AXIS, angle),
            rate_inertial_rad_s: RadPerSec::new(Vector3(AXIS.0.map(|v| v * rate))),
            acceleration_inertial_rad_s2: RadPerSec2::new(if acceleration == 0. {
                Vector3::ZERO
            } else {
                Vector3(AXIS.0.map(|v| v * acceleration))
            }),
        }
    }
}
fn start(s: Scenario) -> Plant {
    Plant {
        q: rotation(Vector3([1. / 3., 2. / 3., -2. / 3.]), s.angle.to_radians()),
        rate: Vector3::ZERO,
        h: [0.01, -0.02, 0.03, -0.04],
    }
}

pub fn run<const DIRECT: bool, const CHECK: bool>(
    cfg: &Config,
    s: Scenario,
    steps: usize,
) -> (Score, Vec<Row>) {
    simulate::<DIRECT, CHECK>(cfg, s, steps, start(s), |_, _| {}, |_| None)
}

fn simulate<const DIRECT: bool, const CHECK: bool>(
    cfg: &Config,
    s: Scenario,
    steps: usize,
    mut p: Plant,
    mut sense: impl FnMut(&Plant, &mut Input),
    adapt: impl Fn(&Input) -> Option<Input>,
) -> (Score, Vec<Row>) {
    let mut score = Score::new(cfg, p);
    let mut sensors = Sensors::new(s.seed);
    let mut caller = Caller::default();
    let mut cmd = Command::default();
    let mut stage = [Staged::default(); N];
    let mut tape = Vec::new();
    let mut now = 0;
    let mut elapsed = 0;
    for k in 0..=s.ticks {
        let hold = if k == s.ticks {
            0
        } else if k + 1 == s.ticks && s.partial {
            T / 2
        } else {
            T
        };
        let r = s.motion.at(now);
        let mut input = Input {
            now,
            hold,
            estimate: None,
            feedback: None,
            reference: Some(Message {
                sample: now,
                arrival: now,
                valid: true,
                value: r,
            }),
        };
        let decision = if DIRECT {
            let e = Estimate {
                attitude: p.q,
                body_rate: p.rate,
            };
            direct(
                cfg,
                &e,
                &p.h,
                &r,
                Interval {
                    elapsed_s: seconds(elapsed),
                    hold_s: seconds(hold),
                },
                &mut cmd,
                &mut stage,
            )
        } else {
            input = sensors.deliver(s, &p, k, input);
            sense(&p, &mut input);
            caller
                .tick_with(
                    cfg,
                    adapt(&input).as_ref().unwrap_or(&input),
                    &mut cmd,
                    &mut stage,
                    s.policy,
                    s.window,
                )
                .unwrap()
        };
        if CHECK {
            let row = Row {
                input,
                decision,
                command: cmd,
            };
            score.tick(cfg, p, r, k, s, row);
            tape.push(row);
        }
        if hold == 0 {
            break;
        }
        let achieved = cmd.limited.map(|u| (u * s.gain).clamp(-s.rating, s.rating));
        let mut impulse = [0.; N];
        let before = p.h;
        p.hold(cfg, achieved, seconds(hold), steps, |u, reaction, dt| {
            if CHECK {
                score.segment(cfg, u, reaction, cmd, dt, &mut impulse);
            }
        });
        if CHECK {
            for i in 0..N {
                if achieved[i] != 0. && p.h[i].abs() == cfg.spec().vehicle.wheels[i].capacity_nms {
                    score.stops[i] += 1;
                }
                assert!((p.h[i] - before[i] - impulse[i]).abs() <= 1e-15);
            }
        }
        elapsed = hold;
        now += hold;
    }
    score.endpoint = (p.q, p.rate, p.h);
    (score, tape)
}
