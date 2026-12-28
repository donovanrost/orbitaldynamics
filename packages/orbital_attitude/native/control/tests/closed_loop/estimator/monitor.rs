//! Measurement-only checks for the one-second, principal-axis host study.
use super::*;
use crate::policy::Wheels;
use orbital_attitude_control::Config;

pub const LIMIT: f64 = 40.13;

#[derive(Clone, Copy, Default)]
pub struct Pair {
    pub mid: Option<Message<Vector>>,
    pub end: Option<Message<Vector>>,
}

#[derive(Default)]
pub struct Evidence {
    pub sum: f64,
    pub count: usize,
    pub alarm: bool,
}
impl Evidence {
    fn test(&mut self, squared: f64) {
        self.sum += squared;
        self.count += 1;
        self.alarm |= squared > LIMIT;
    }
}

#[derive(Default)]
struct History {
    last: Option<u64>,
    rate: Vector,
    momentum: Vector,
    pairs: usize,
    mean: Vector,
}
struct Model {
    axes: [Vector; 4],
    inertia: Vector,
    weight: Vector,
}

#[derive(Default)]
pub struct Monitor {
    model: Option<Model>,
    history: History,
    waiting: bool,
}

impl Monitor {
    pub fn wheels(cfg: &Config, scale: Vector) -> Self {
        let spec = cfg.spec();
        let axes: [Vector; 4] = from_fn(|i| spec.wheels[i].axis);
        let inertia = from_fn(|i| scale[i] * spec.inertia_kg_m2[i][i]);
        let weight = from_fn(|i| {
            for j in 0..i {
                assert!(axes.iter().map(|a| a[i] * a[j]).sum::<f64>().abs() < 1e-14);
            }
            let projection = axes.iter().map(|a| a[i] * a[i]).sum::<f64>();
            (2. * RATE * RATE + (2e-8 / 3.) * projection / inertia[i].powi(2)).recip()
        });
        Self {
            model: Some(Model {
                axes,
                inertia,
                weight,
            }),
            ..Self::default()
        }
    }

    pub fn reset(&mut self) {
        self.waiting = false;
        self.history = History::default();
    }

    fn observe(
        &mut self,
        p: &Packet,
        second: &Pair,
        feedback: &Option<Message<Wheels>>,
    ) -> Option<Evidence> {
        let now = p.now;
        let h = &mut self.history;
        if !now.is_multiple_of(T) {
            return None;
        }
        if h.last.is_some_and(|t| now.checked_sub(t) != Some(T)) {
            *h = History::default();
        }
        let end = reading(p.end, now, 0)?;
        let mid = if now > 0 {
            Some(reading(p.mid, now, T / 2)?)
        } else {
            None
        };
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
                    a[i] += axis[i] * value;
                }
            }
            if h.last.is_some() {
                let w: Vector = from_fn(|i| (end[i] + h.rate[i]) * 0.5);
                let total: Vector =
                    from_fn(|i| model.inertia[i] * w[i] + (a[i] + h.momentum[i]) * 0.5);
                let mut squared = 0.;
                for i in 0..3 {
                    let (j, k) = ((i + 1) % 3, (i + 2) % 3);
                    let g = w[j] * total[k] - w[k] * total[j];
                    let r = end[i] - h.rate[i] + (a[i] - h.momentum[i] + g) / model.inertia[i];
                    squared += r * r * model.weight[i];
                }
                result.test(squared);
            }
            h.rate = end;
            h.momentum = a;
        } else {
            let other = reading(second.end, now, 0)?;
            if let Some(mid) = mid {
                h.compare(
                    mid,
                    reading(second.mid, now, T / 2)?,
                    &mut result,
                    !self.waiting,
                );
            }
            h.compare(end, other, &mut result, !self.waiting);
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
        let mut evidence = Evidence::default();
        if !self.waiting {
            if let Some(e) = self.observe(&p, &second, &feedback) {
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
            self.observe(&p, &second, &feedback);
            self.waiting = false;
        }
        if evidence.alarm {
            out.event = Event::GyroFault;
            debug_assert!(!out.message.valid);
        }
        (out, evidence)
    }
}

impl History {
    #[inline]
    fn compare(&mut self, primary: Vector, other: Vector, result: &mut Evidence, test: bool) {
        let innovation: Vector = from_fn(|i| primary[i] - other[i] - self.mean[i]);
        self.pairs += 1;
        let gain = 1. / self.pairs as f64;
        if test && self.pairs > 1 {
            let squared = innovation.iter().map(|x| x * x).sum::<f64>();
            result.test(squared * (1. - gain) / (2. * RATE * RATE));
        }
        self.mean = from_fn(|i| self.mean[i] + gain * innovation[i]);
    }
}
