//! Measurement-only checks for the one-second, principal-axis host study.
use super::*;
use crate::policy::Wheels;
use orbital_attitude_control::Config;
use orbital_foundation_rotation::Vector3;

pub use orbital_attitude_control::estimator::monitor::{Evidence, Pair, PairMonitor, LIMIT};
fn reading(m: Option<Message<Vector3>>, now: u64, age: u64) -> Option<Vector3> {
    let m = m?;
    (m.valid
        && now.checked_sub(m.sample) == Some(age)
        && m.arrival == now
        && m.value.0.iter().all(|v| v.abs() <= 0.05))
    .then_some(m.value)
}
#[derive(Default)]
struct History {
    last: Option<u64>,
    rate: Vector3,
    momentum: Vector3,
}
struct Model {
    axes: [Vector3; 4],
    inertia: Vector3,
    weight: Vector3,
}

#[derive(Default)]
pub struct Monitor {
    model: Option<Model>,
    pair: PairMonitor,
    history: History,
    waiting: bool,
}

impl Monitor {
    pub fn wheels(cfg: &Config, scale: Vector3) -> Self {
        let spec = cfg.spec();
        let axes: [Vector3; 4] = from_fn(|i| spec.vehicle.wheels[i].axis_body);
        let inertia = from_fn(|i| scale.0[i] * spec.vehicle.inertia_kg_m2[i][i]);
        let weight = from_fn(|i| {
            for j in 0..i {
                assert!(axes.iter().map(|a| a.0[i] * a.0[j]).sum::<f64>().abs() < 1e-14);
            }
            let projection = axes.iter().map(|a| a.0[i] * a.0[i]).sum::<f64>();
            (2. * RATE * RATE + (2e-8 / 3.) * projection / inertia[i].powi(2)).recip()
        });
        Self {
            model: Some(Model {
                axes,
                inertia: Vector3(inertia),
                weight: Vector3(weight),
            }),
            ..Self::default()
        }
    }

    pub fn reset(&mut self) {
        self.pair.reset();
        self.waiting = false;
        self.history = History::default();
    }

    fn observe(&mut self, p: &Packet, feedback: &Option<Message<Wheels>>) -> Option<Evidence> {
        let now = p.now;
        let h = &mut self.history;
        if !now.is_multiple_of(T) {
            return None;
        }
        if h.last.is_some_and(|t| now.checked_sub(t) != Some(T)) {
            *h = History::default();
        }
        let end = reading(p.end, now, 0)?;
        if now > 0 {
            reading(p.mid, now, T / 2)?;
        }
        let mut result = Evidence::default();
        if let Some(model) = &self.model {
            let m = feedback.as_ref()?;
            if !m.valid
                || m.arrival != now
                || m.sample != now
                || !m.value.iter().all(|x| x.is_finite())
            {
                return None;
            }
            let mut a = [0.; 3];
            for (axis, value) in model.axes.iter().zip(m.value) {
                for i in 0..3 {
                    a[i] += axis.0[i] * value;
                }
            }
            if h.last.is_some() {
                let w: Vector3 = Vector3(from_fn(|i| (end.0[i] + h.rate.0[i]) * 0.5));
                let total: Vector3 = Vector3(from_fn(|i| {
                    model.inertia.0[i] * w.0[i] + (a[i] + h.momentum.0[i]) * 0.5
                }));
                let mut squared = 0.;
                for i in 0..3 {
                    let (j, k) = ((i + 1) % 3, (i + 2) % 3);
                    let g = w.0[j] * total.0[k] - w.0[k] * total.0[j];
                    let r =
                        end.0[i] - h.rate.0[i] + (a[i] - h.momentum.0[i] + g) / model.inertia.0[i];
                    squared += r * r * model.weight.0[i];
                }
                result.sum = squared;
                result.count = 1;
                result.alarm = squared > LIMIT;
            }
            h.rate = end;
            h.momentum = Vector3(a);
        }
        h.last = Some(now);
        Some(result)
    }

    pub fn tick(
        &mut self,
        f: &mut Filter,
        p: Packet,
        second: Pair,
        feedback: Option<Message<Wheels>>,
    ) -> (Output, Evidence) {
        if self.model.is_none() {
            return self.pair.tick(f, p, second);
        }
        let mut evidence = Evidence::default();
        if !self.waiting {
            if let Some(e) = self.observe(&p, &feedback) {
                evidence = e;
            } else {
                self.history = History::default();
            }
            if evidence.alarm {
                self.history = History::default();
                self.waiting = true;
                f.gyro_fault(p.now);
            }
        }
        if !self.waiting {
            return (f.tick(p), evidence);
        }
        // The alarm cleared the snapshot ring. Its depth now excludes
        // pre-alarm fixes while allowing replay from the alarm tick.
        let mut out = f.tick(p);
        if out.event == Event::Accepted {
            self.observe(&p, &feedback);
            self.waiting = false;
        }
        if evidence.alarm {
            out.event = Event::GyroFault;
            debug_assert!(!out.message.valid);
        }
        (out, evidence)
    }
}
