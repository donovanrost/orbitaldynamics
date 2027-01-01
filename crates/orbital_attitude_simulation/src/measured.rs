//! Host-only measurement delivery and physical actuation.
use super::*;
use control::{Control, Input};
use orbital_attitude_control::{
    decode_reference,
    estimator::{Event, Filter, Message, Output, Packet, Sqrt},
    validate_motion, Clips, Config, Estimate, Interval,
};
use orbital_foundation_rotation::Reference;
use plan::{nanos, seconds};
use simulation::Driver;
use step::{State, Step};

/// Endpoint truth for the sensor model only. The wheel slice is in vehicle order.
pub struct SensorSample<'a> {
    pub attitude: Q,
    pub body_rate_rad_s: V,
    pub wheel_momentum_nms: &'a [f64],
}

/// Deliveries at one tick. All timestamps are scenario nanoseconds.
pub struct Measurements<'a> {
    pub mid: Option<Message<V>>,
    pub end: Option<Message<V>>,
    pub tracker: Option<Message<Q>>,
    pub wheels: Option<Message<&'a [f64]>>,
}

/// Trusted measurement producer. Do not share state with decision code.
/// Use the endpoint callback to deliver queued or delayed readings.
pub trait Sensors {
    fn midpoint(&mut self, at_ns: u64, body_rate_rad_s: V) -> Result<(), Error>;
    fn endpoint(&mut self, now_ns: u64, truth: SensorSample<'_>)
        -> Result<Measurements<'_>, Error>;
}

/// Receives only dated gyro and tracker messages. The built-in filter needs
/// a whole-second grid including the endpoint.
pub trait Estimator {
    fn estimate(&mut self, packet: Packet) -> Output;
}
impl<S: Sqrt> Estimator for Filter<S> {
    fn estimate(&mut self, packet: Packet) -> Output {
        self.tick(packet)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Feedback {
    Missing,
    Invalid,
    Stale,
    Fresh,
    BadClock,
}

/// Gate for this tick. A discarded duplicate or older sample does not
/// invalidate a still-current reading.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Gate {
    pub estimate_valid: bool,
    pub wheels: Feedback,
    pub discarded: bool,
}
impl Gate {
    pub fn ready(self) -> bool {
        self.estimate_valid && self.wheels == Feedback::Fresh
    }
}

/// The complete information available to a measured controller. Timestamps
/// and intervals are integer nanoseconds relative to scenario start.
#[derive(Clone, Copy, Debug)]
pub struct Tick<'a> {
    pub now_ns: u64,
    pub elapsed_ns: u64,
    pub hold_ns: u64,
    pub estimate: Message<Estimate>,
    pub event: Event,
    pub wheels: Option<Message<&'a [f64]>>,
    pub wheel_age_ns: Option<u64>,
    pub reference: Option<&'a Reference>,
    pub gate: Gate,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Decision {
    Active,
    Suppressed,
    Terminal,
}

/// Write every raw wheel request, in N m. Suppression requires explicit
/// zeros. At zero hold return Terminal without issuing a command.
pub trait Controller {
    fn tick(&mut self, input: Tick<'_>, request_nm: &mut [f64]) -> Result<Decision, Error>;
}

/// Evaluator-only record at an output epoch. Clips refer to the held
/// physical torques, including at the terminal observation.
pub struct MeasuredNode<'a> {
    pub node: Node,
    pub diagnostics: Option<Diagnostics<'a>>,
    pub clips: &'a [Clips],
    pub decision: Decision,
    pub gate: Gate,
}

struct WheelCache {
    latest: Option<Message<()>>,
    values: Vec<f64>,
    max_age: u64,
}

impl WheelCache {
    fn update(
        &mut self,
        now: u64,
        delivery: Option<Message<&[f64]>>,
        wheels: &[Wheel<'_>],
    ) -> (Feedback, bool) {
        let mut discarded = false;
        if let Some(m) = delivery {
            if m.sample > m.arrival || m.arrival > now {
                return (Feedback::BadClock, true);
            }
            if self
                .latest
                .as_ref()
                .is_some_and(|old| old.sample >= m.sample)
            {
                discarded = true;
            } else {
                let valid = m.valid
                    && m.value.len() == wheels.len()
                    && m.value
                        .iter()
                        .zip(wheels)
                        .all(|(h, w)| h.abs() <= w.capacity_nms);
                if valid {
                    self.values.copy_from_slice(m.value);
                } else {
                    self.values.fill(0.);
                }
                self.latest = Some(Message {
                    sample: m.sample,
                    arrival: m.arrival,
                    valid,
                    value: (),
                });
            }
        }
        let status = match &self.latest {
            None => Feedback::Missing,
            Some(m) if !m.valid => Feedback::Invalid,
            Some(m) if now - m.sample > self.max_age => Feedback::Stale,
            Some(_) => Feedback::Fresh,
        };
        (status, discarded)
    }
}

struct Measured<S, E, C, R> {
    sensors: S,
    estimator: E,
    controller: C,
    references: Option<R>,
    settle_s: f64,
    duration: u64,
    period: u64,
    wheels: WheelCache,
    request: Vec<f64>,
    decision: Decision,
    gate: Gate,
}

impl<S: Sensors, E: Estimator, C: Controller, R: RowSource<10>> Driver for Measured<S, E, C, R> {
    fn times(&self, i: usize, _: usize, _: f64, _: f64) -> (f64, f64) {
        let start = i as u64 * self.period;
        (
            seconds(start.min(self.duration)),
            seconds((start + self.period).min(self.duration)),
        )
    }

    fn accepted(&mut self, i: usize, step: &Step) -> Result<(), Error> {
        let start = i as u64 * self.period;
        let mid = start + (self.duration - start).min(self.period) / 2;
        let at = seconds(mid);
        if step.start < at && at <= step.end {
            self.sensors.midpoint(mid, vec3(&step.sample(at).0[4..]))?;
        }
        Ok(())
    }

    fn tick(
        &mut self,
        config: &Config,
        control: &mut Control,
        i: usize,
        y: &State,
        _: Interval,
    ) -> Result<f64, Error> {
        let now = (i as u64 * self.period).min(self.duration);
        let elapsed_ns = now - i.saturating_sub(1) as u64 * self.period;
        let hold_ns = (self.duration - now).min(self.period);
        let interval = Interval {
            elapsed_s: seconds(elapsed_ns),
            hold_s: seconds(hold_ns),
        };
        let q = q4(y);
        let w = vec3(&y[4..]);
        control.advance(config, interval);
        let data = self.sensors.endpoint(
            now,
            SensorSample {
                attitude: q,
                body_rate_rad_s: w,
                wheel_momentum_nms: &control.plant.h,
            },
        )?;
        let out = self.estimator.estimate(Packet {
            now,
            mid: data.mid,
            end: data.end,
            tracker: data.tracker,
        });
        let estimate = out.message;
        let estimate_valid = estimate.valid
            && estimate.sample == now
            && estimate.arrival == now
            && validate_motion(&estimate.value.attitude, &estimate.value.body_rate).is_ok();
        let (wheels, discarded) =
            self.wheels
                .update(now, data.wheels, config.spec().vehicle.wheels);
        self.gate = Gate {
            estimate_valid,
            wheels,
            discarded,
        };
        let reference = self
            .references
            .map(|r| {
                r.row(i)
                    .map(decode_reference)
                    .ok_or(Error::InvalidInput("reference rows"))
            })
            .transpose()?;
        if let Some(r) = &reference {
            control.observe(q, w, r)?;
        }
        let tick = Tick {
            now_ns: now,
            elapsed_ns,
            hold_ns,
            estimate,
            event: out.event,
            wheels: self.wheels.latest.as_ref().map(|m| Message {
                sample: m.sample,
                arrival: m.arrival,
                valid: m.valid,
                value: &self.wheels.values[..],
            }),
            wheel_age_ns: self.wheels.latest.map(|m| now - m.sample),
            reference: reference.as_ref(),
            gate: self.gate,
        };
        self.request.fill(f64::NAN);
        self.decision = self.controller.tick(tick, &mut self.request)?;
        match (self.decision, hold_ns) {
            (Decision::Terminal, 0) => self.request.fill(0.),
            (Decision::Terminal, _) | (_, 0) => {
                return Err(Error::InvalidInput("terminal decision"))
            }
            (Decision::Active, _) if self.gate.ready() => (),
            (Decision::Suppressed, _) if self.request.iter().all(|v| *v == 0.) => (),
            _ => return Err(Error::InvalidInput("unsafe wheel request")),
        }
        control.sample(config, Input::Physical(&self.request, q, w), interval)?;
        Ok(if reference.is_some() {
            self.settle_s
        } else {
            f64::INFINITY
        })
    }
}

impl<T: TorqueModel, R: RowSource<10>, O: RowSource<11>> Plan<'_, T, R, O> {
    /// Run a measured arc with fresh components. Discard all provisional
    /// events on failure. Sensor midpoints round down to integer ns.
    pub fn simulate_measured(
        &self,
        sensors: impl Sensors,
        estimator: impl Estimator,
        controller: impl Controller,
        mut sink: impl FnMut(MeasuredNode<'_>) -> Result<(), Error>,
    ) -> Result<Outcome, Error> {
        let Mode::Measured {
            tick_ns,
            wheel_max_age_ns,
            references,
            settle_s,
        } = self.run.mode
        else {
            return Err(Error::InvalidInput("measured mode"));
        };
        let driver = Measured {
            sensors,
            estimator,
            controller,
            references,
            settle_s,
            duration: nanos(self.run.duration_s)?,
            period: tick_ns,
            wheels: WheelCache {
                latest: None,
                values: vec![0.; self.model.vehicle.wheels.len()],
                max_age: wheel_max_age_ns,
            },
            request: vec![0.; self.model.vehicle.wheels.len()],
            decision: Decision::Suppressed,
            gate: Gate {
                estimate_valid: false,
                wheels: Feedback::Missing,
                discarded: false,
            },
        };
        self.run_driver(driver, |node, diagnostics, driver, control| {
            sink(MeasuredNode {
                node,
                diagnostics,
                clips: &control.plant.clips,
                decision: driver.decision,
                gate: driver.gate,
            })
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn latest_feedback_expires_inclusively_and_new_faults_replace_it() {
        let wheels = [Wheel {
            axis_body: V([1., 0., 0.]),
            rated_nm: 1.,
            capacity_nms: 1.,
            rotor_kg_m2: 0.,
            curve: &[],
        }];
        let mut cache = WheelCache {
            latest: None,
            values: vec![0.],
            max_age: 2,
        };
        let mut update = |now, sample, valid, value| {
            cache.update(
                now,
                Some(Message {
                    sample,
                    arrival: now,
                    valid,
                    value,
                }),
                &wheels,
            )
        };
        assert_eq!(update(3, 1, true, &[1.]), (Feedback::Fresh, false));
        assert_eq!(update(4, 1, true, &[0.]), (Feedback::Stale, true));
        assert_eq!(update(4, 4, true, &[0.]), (Feedback::Fresh, false));
        assert_eq!(update(4, 5, true, &[0.]), (Feedback::BadClock, true));
        assert_eq!(update(5, 5, false, &[0.]), (Feedback::Invalid, false));
        assert_eq!(update(6, 4, true, &[0.]), (Feedback::Invalid, true));
        assert_eq!(update(6, 6, true, &[]), (Feedback::Invalid, false));
        assert_eq!(update(7, 7, true, &[f64::NAN]), (Feedback::Invalid, false));
        assert_eq!(update(8, 8, true, &[1.1]), (Feedback::Invalid, false));
        assert_eq!(update(9, 9, true, &[-1.]), (Feedback::Fresh, false));
    }
}
