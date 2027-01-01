//! Fixed inertial target. The scripted faults test delivery and command
//! containment, not tracking quality or operational readiness.
use orbital_attitude_control::{
    self as control, Capacity, Config, Demand, Held, Interval, Spec, Staged,
    estimator::{Event, Filter, Message, Packet, Sqrt},
};
use orbital_attitude_simulation::*;
use orbital_foundation_estimate_tag::{Quality, Scenario, Source, TagV1};
use orbital_foundation_rotation::{Quaternion, Vector3};

const T: u64 = 1_000_000_000;
const END: u64 = 29;
type Rotors = [f64; 4];

// Use a precise synthetic tracker so the outage exercises the separate
// twelve-second freshness limit before the covariance bound is reached.
fn filter() -> Filter<Math> {
    Filter::new(control::estimator::Config::new([2e-6; 3], 1e-6, 0., 0).unwrap())
}

struct Math;
impl Sqrt for Math {
    fn sqrt(x: f64) -> f64 {
        x.sqrt()
    }
}

#[derive(Clone, Copy)]
struct Delivery {
    packet: Packet,
    wheels: Option<Message<Rotors>>,
}
impl Delivery {
    fn borrow(&self) -> Measurements<'_> {
        Measurements {
            mid: self.packet.mid,
            end: self.packet.end,
            tracker: self.packet.tracker,
            wheels: self.wheels.as_ref().map(|m| Message {
                sample: m.sample,
                arrival: m.arrival,
                valid: m.valid,
                value: &m.value[..],
            }),
        }
    }
}
fn reading<V>(sample: u64, arrival: u64, value: V) -> Message<V> {
    Message {
        sample,
        arrival,
        value,
        valid: true,
    }
}

struct Instruments<'a> {
    seed: u64,
    mid: Option<Message<Vector3>>,
    previous: Option<Message<Quaternion>>,
    log: &'a mut Vec<Delivery>,
}
impl Instruments<'_> {
    fn gyro(&mut self, rate: Vector3) -> Vector3 {
        // SplitMix64. Bounded noise and a fixed bias, in rad/s.
        Vector3(rate.0.map(|v| {
            self.seed = self.seed.wrapping_add(0x9e3779b97f4a7c15);
            let mut z = self.seed;
            z = (z ^ (z >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
            z = (z ^ (z >> 27)).wrapping_mul(0x94d049bb133111eb);
            let uniform = ((z ^ (z >> 31)) >> 11) as f64 / (1u64 << 53) as f64;
            v + 1e-6 + (uniform - 0.5) * 1e-6
        }))
    }
}
impl Sensors for Instruments<'_> {
    fn midpoint(&mut self, at: u64, rate: Vector3) -> Result<(), Error> {
        assert!(self.mid.is_none());
        self.mid = Some(reading(at, at + T / 2, self.gyro(rate)));
        Ok(())
    }
    fn endpoint(&mut self, now: u64, truth: SensorSample<'_>) -> Result<Measurements<'_>, Error> {
        let i = now / T;
        let mid = self.mid.take();
        assert_eq!(
            mid.map(|m| (m.sample, m.arrival)),
            now.checked_sub(T / 2).map(|t| (t, now))
        );
        let end = (i != 7).then(|| reading(now, now, self.gyro(truth.body_rate_rad_s)));
        let camera = truth
            .attitude
            .product(Quaternion([(1. - 1e-12_f64).sqrt(), 1e-6, 0., 0.]));
        let current = reading(now, now, camera);
        let tracker = match i {
            2 | 3 => self.previous.map(|m| Message { arrival: now, ..m }),
            4 => Some(Message {
                valid: false,
                ..current
            }),
            10..=22 => None,
            _ => Some(current),
        };
        self.previous = Some(current);
        let tach = std::array::from_fn(|j| truth.wheel_momentum_nms[j] + 1e-4);
        let wheels = match i {
            0 | 12..=14 => None,
            5 => Some(reading(now + 1, now, tach)),
            17 => Some(Message {
                valid: false,
                ..reading(now, now, tach)
            }),
            20 => self.log.last().unwrap().wheels,
            _ => Some(reading(now, now, tach)),
        };
        self.log.push(Delivery {
            packet: Packet {
                now,
                mid,
                end,
                tracker,
            },
            wheels,
        });
        Ok(self.log.last().unwrap().borrow())
    }
}

struct Replay<'a>(&'a [Delivery]);
impl Sensors for Replay<'_> {
    fn midpoint(&mut self, _: u64, _: Vector3) -> Result<(), Error> {
        Ok(())
    }
    fn endpoint(&mut self, now: u64, _: SensorSample<'_>) -> Result<Measurements<'_>, Error> {
        let row = &self.0[(now / T) as usize];
        assert_eq!(row.packet.now, now);
        Ok(row.borrow())
    }
}

#[derive(Debug, PartialEq)]
struct Record {
    tag: TagV1<Scenario>,
    estimate: [u64; 7],
    event: Event,
    gate: Gate,
    decision: Decision,
    request: [u64; 4],
    prediction: [u64; 3],
}
struct Tracking<'a> {
    config: &'a Config<'a>,
    log: &'a mut Vec<Record>,
    good: u8,
    started: bool,
}
impl Controller for Tracking<'_> {
    fn tick(&mut self, t: Tick<'_>, request: &mut [f64]) -> Result<Decision, Error> {
        let m = t.estimate;
        // This label covers only the current tick. The gate and recovery rule still apply.
        let tag = TagV1 {
            sample: Scenario(m.sample),
            valid_through: Scenario(m.sample),
            source: Source::RecordedEstimate,
            quality: if m.valid {
                Quality::Valid
            } else {
                Quality::Invalid
            },
        };
        let ready = t.gate.ready() && tag.covers(Scenario(t.now_ns));
        self.good = if ready { (self.good + 1).min(2) } else { 0 };
        let mut reaction = Vector3::ZERO;
        request.fill(0.);
        let decision = if t.hold_ns == 0 {
            Decision::Terminal
        } else if !ready || (self.started && self.good < 2) {
            Decision::Suppressed
        } else {
            self.started = true;
            let held = Held {
                command_nm: &mut Vector3([0.; 3]),
                predicted_reaction_nm: &mut reaction,
                requested_nm: request,
                limited_nm: &mut [0.; 4],
                clips: &mut [control::Clips::default(); 4],
                trace: None,
            };
            control::prepare(
                self.config,
                &m.value,
                Demand::Track(t.reference.unwrap()),
                t.wheels.unwrap().value,
                Interval {
                    elapsed_s: t.elapsed_ns as f64 / 1e9,
                    hold_s: t.hold_ns as f64 / 1e9,
                },
                held,
            )?
            .evaluate(&mut [Staged::default(); 4])?;
            Decision::Active
        };
        let [a, b, c, d] = m.value.attitude.0;
        let [x, y, z] = m.value.body_rate.0;
        self.log.push(Record {
            tag,
            estimate: [a, b, c, d, x, y, z].map(f64::to_bits),
            event: t.event,
            gate: t.gate,
            decision,
            request: std::array::from_fn(|i| request[i].to_bits()),
            prediction: reaction.0.map(f64::to_bits),
        });
        Ok(decision)
    }
}

pub fn run() -> Result<(), Error> {
    let axes = [[1., 1., 1.], [1., -1., -1.], [-1., 1., -1.], [-1., -1., 1.]]
        .map(|a| Vector3(a).scale(1. / 3_f64.sqrt()));
    let wheels = axes.map(|axis_body| Wheel {
        axis_body,
        capacity_nms: 1.,
        rated_nm: 0.04,
        rotor_kg_m2: 0.,
        curve: &[],
    });
    let model = Model {
        vehicle: Vehicle {
            inertia_kg_m2: [[2., 0., 0.], [0., 3., 0.], [0., 0., 4.]],
            wheels: &wheels,
        },
        allocation: Allocation {
            rows_body: &axes.map(|v| v.scale(0.75)),
        },
    };
    let config = Config::new(
        Spec {
            vehicle: model.vehicle,
            allocation: model.allocation,
            period_s: 1.,
            gains: Some(Gains {
                omega_n: 0.2,
                zeta: 1.,
            }),
        },
        Capacity {
            wheels: 4,
            curve_points: 0,
        },
    )
    .map_err(Error::Configuration)?;
    let rows = [[1., 0., 0., 0., 0., 0., 0., 0., 0., 0.]; END as usize + 1];
    let mut arc: Run = Run {
        initial: Initial {
            attitude: Quaternion([1., 0., 0., 0.]),
            body_rate_rad_s: Vector3([0.001, 0., 0.]),
            wheel_momentum_nms: &[0.; 4],
        },
        duration_s: END as f64,
        epoch_s: 0.,
        step_s: 1.,
        diagnostics: true,
        orbit: None,
        solver: Solver::default(),
        mode: Mode::Measured {
            tick_ns: T,
            wheel_max_age_ns: 2 * T,
            references: Some(&rows),
            settle_s: 0.,
        },
    };
    let mut deliveries = Vec::with_capacity(rows.len());
    let mut log = Vec::with_capacity(rows.len());
    let sensors = Instruments {
        seed: 42,
        mid: None,
        previous: None,
        log: &mut deliveries,
    };
    let controller = Tracking {
        config: &config,
        log: &mut log,
        good: 0,
        started: false,
    };
    let outcome =
        arc.prepare(&model, &NoLoad)?
            .simulate_measured(sensors, filter(), controller, |s| {
                if s.decision == Decision::Suppressed {
                    assert_eq!(s.diagnostics.unwrap().applied_wheel_nm, &[0.; 4]);
                }
                Ok(())
            })?;
    assert_eq!(log.len(), rows.len());
    for (i, r) in log.iter().enumerate() {
        let event = match i {
            2 => Event::Old,
            4 => Event::Malformed,
            7 => Event::GyroBreak,
            10..=22 => Event::Coast,
            _ => Event::Accepted,
        };
        assert_eq!(r.event, event, "event at {i}");
        assert_eq!(
            r.gate.estimate_valid,
            !matches!(i, 0 | 4 | 7 | 8 | 22 | 23),
            "estimate at {i}"
        );
        let expected = match i {
            1..=3 | 10..=13 | 16 | 19..=21 | 25..=28 => Decision::Active,
            29 => Decision::Terminal,
            _ => Decision::Suppressed,
        };
        assert_eq!(r.decision, expected, "decision at {i}");
    }
    assert_eq!(log[0].gate.wheels, Feedback::Missing);
    assert_eq!(log[5].gate.wheels, Feedback::BadClock);
    assert_eq!(log[14].gate.wheels, Feedback::Stale);
    assert_eq!(log[17].gate.wheels, Feedback::Invalid);
    assert!(log[20].gate.discarded);
    assert!(log[1].request.iter().any(|&v| f64::from_bits(v) != 0.));

    // The same packets drive a fresh filter and controller under different hidden motion.
    arc.initial.body_rate_rad_s = Vector3([0., 0.002, 0.]);
    arc.initial.wheel_momentum_nms = &[0.01; 4];
    arc.step_s = 3.;
    arc.diagnostics = false;
    let mut replay = Vec::with_capacity(rows.len());
    let controller = Tracking {
        config: &config,
        log: &mut replay,
        good: 0,
        started: false,
    };
    let other = arc.prepare(&model, &NoLoad)?.simulate_measured(
        Replay(&deliveries),
        filter(),
        controller,
        |_| Ok(()),
    )?;
    assert_ne!(other.attitude, outcome.attitude);
    assert_eq!(log, replay);
    Ok(())
}
