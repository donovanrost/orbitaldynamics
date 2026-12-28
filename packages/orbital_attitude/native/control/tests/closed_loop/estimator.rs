//! Host study only. Inputs have no simulator or guidance access.
#[path = "estimator/math.rs"]
mod math;
#[path = "estimator/monitor.rs"]
pub mod monitor;
use super::policy::{Message, T};
use math::{factor, Cov};
use orbital_attitude_control::{Estimate, Quaternion, Vector};
use std::array::from_fn;

pub const ANGLE: f64 = (20_f64 / 3600.).to_radians() / 1.7320508075688772;
pub const RATE: f64 = 2e-5 / 1.7320508075688772;
pub const BIAS: f64 = 1e-5;
const GATE: f64 = 21.107513466160444;

#[derive(Clone, Copy, Debug)]
pub struct State {
    pub q: Quaternion,
    pub bias: Vector,
    pub p: Cov,
}
impl Default for State {
    fn default() -> Self {
        let mut p = [[0.; 6]; 6];
        for i in 0..3 {
            p[i][i] = ANGLE * ANGLE;
            p[i + 3][i + 3] = BIAS * BIAS;
        }
        Self {
            q: [1., 0., 0., 0.],
            bias: [0.; 3],
            p,
        }
    }
}
impl State {
    fn rebuild(&mut self, q: Quaternion) {
        self.q = q;
        for i in 0..3 {
            for j in 0..6 {
                self.p[i][j] = 0.;
                self.p[j][i] = 0.;
            }
            self.p[i][i] = ANGLE * ANGLE;
        }
    }
    fn bound(&self) -> f64 {
        let upper = self.p[..3]
            .iter()
            .map(|row| row[..3].iter().map(|x| x.abs()).sum())
            .fold(0., f64::max);
        (3.77 * upper.sqrt()).to_degrees()
    }
}
#[derive(Clone, Copy, Debug)]
pub struct Packet {
    pub now: u64,
    pub mid: Option<Message<Vector>>,
    pub end: Option<Message<Vector>>,
    pub tracker: Option<Message<Quaternion>>,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Event {
    GyroBreak,
    Coast,
    Accepted,
    Gated,
    Restart,
    Old,
    Late,
    Malformed,
    Numerical,
    GyroFault,
}
#[derive(Clone, Copy, Debug)]
pub struct Output {
    pub message: Message<Estimate>,
    pub event: Event,
    pub nis: Option<f64>,
    pub bound_udeg: u64,
}
#[derive(Clone, Copy, Default)]
struct Slot {
    state: State,
    mid: Vector,
}
#[derive(Default, Clone)]
pub struct Filter {
    slots: [Slot; 3],
    last: Option<u64>,
    depth: usize,
    seen: Option<u64>,
    pub fused: Option<u64>,
    good: u8,
    rejects: u8,
}
fn index(t: u64) -> usize {
    ((t / T) % 3) as usize
}
fn reading(m: Option<Message<Vector>>, now: u64, age: u64) -> Option<Vector> {
    let m = m?;
    (m.valid
        && now.checked_sub(m.sample) == Some(age)
        && m.arrival == now
        && m.value.iter().all(|v| v.abs() <= 0.05))
    .then_some(m.value)
}
impl Filter {
    pub fn current(&self) -> &State {
        &self.slots[index(self.last.unwrap_or(0))].state
    }
    fn broken(&mut self, now: u64, event: Event) -> Output {
        let mut prior = *self.current();
        prior.rebuild([1., 0., 0., 0.]);
        *self = Self::default();
        if event == Event::GyroBreak {
            self.slots[0].state = prior;
        }
        Output {
            message: Message {
                sample: now,
                arrival: now,
                valid: false,
                value: Estimate {
                    attitude: prior.q,
                    body_rate: [0.; 3],
                },
            },
            event,
            nis: None,
            bound_udeg: 0,
        }
    }
    #[cold]
    fn gyro_fault(&mut self, now: u64) {
        self.broken(now, Event::GyroBreak);
        // One design envelope for either unit and any axis.
        for (i, row) in self.slots[0].state.p.iter_mut().enumerate().skip(3) {
            row[i] += 1e-6;
        }
    }
    #[inline(never)]
    pub fn tick(&mut self, input: Packet) -> Output {
        let Packet {
            now,
            mid,
            end,
            tracker,
        } = input;
        let end = reading(end, now, 0);
        let mid = reading(mid, now, T / 2);
        if !now.is_multiple_of(T)
            || end.is_none()
            || self
                .last
                .is_some_and(|t| now.checked_sub(t) != Some(T) || mid.is_none())
        {
            return self.broken(now, Event::GyroBreak);
        }
        let i = index(now);
        let mid = mid.unwrap_or_default();
        self.slots[i].mid = mid;
        if self.fused.is_some() {
            self.propagate((i + 2) % 3);
        } else {
            self.slots[i].state = *self.current();
        }
        if self.last.is_some() {
            self.depth = (self.depth + 1).min(2);
        }
        self.last = Some(now);
        let mut nis = None;
        let event = if let Some(m) = tracker {
            let Some(e) = self.fuse(now, m, &mut nis) else {
                return self.broken(now, Event::Numerical);
            };
            e
        } else {
            Event::Coast
        };
        if self.fused.is_none_or(|t| now - t > 12 * T) {
            self.good = 0;
        }
        let s = &self.slots[i].state;
        let bound = s.bound();
        if factor(s.p).is_none()
            || !bound.is_finite()
            || !s.q.iter().chain(&s.bias).all(|x| x.is_finite())
        {
            return self.broken(now, Event::Numerical);
        }
        let valid =
            self.good >= 2 && bound <= 0.015 && !matches!(event, Event::Malformed | Event::Late);
        let value = Estimate {
            attitude: s.q,
            body_rate: from_fn(|j| end.unwrap()[j] - s.bias[j]),
        };
        Output {
            message: Message {
                sample: now,
                arrival: now,
                valid,
                value,
            },
            event,
            nis,
            bound_udeg: (bound * 1e6).ceil() as u64,
        }
    }
    // Adjacent snapshots never alias. Write the prediction directly into
    // the next slot on both the forward path and delayed replay.
    fn propagate(&mut self, i: usize) {
        let j = (i + 1) % 3;
        let [prev, next] = self.slots.get_disjoint_mut([i, j]).unwrap();
        next.state = prev.state.predict(next.mid);
    }
    fn fuse(&mut self, now: u64, m: Message<Quaternion>, nis: &mut Option<f64>) -> Option<Event> {
        let t = m.sample;
        let mut q = m.value;
        let defect = (q.iter().map(|x| x * x).sum::<f64>() - 1.).abs();
        if !m.valid
            || !t.is_multiple_of(T)
            || t > m.arrival
            || m.arrival > now
            || !defect.is_finite()
            || defect > 2e-12
        {
            return Some(Event::Malformed);
        }
        if m.arrival - t > 2 * T || now - t > 2 * T {
            return Some(Event::Late);
        }
        let age = ((now - t) / T) as usize;
        if age > self.depth || self.seen.is_some_and(|old| t <= old) {
            return Some(Event::Old);
        }
        self.seen = Some(t);
        if q.iter().find(|&&v| v != 0.).is_some_and(|&v| v < 0.) {
            q = q.map(|v| -v);
        }
        let mut i = index(t);
        let s = &mut self.slots[i].state;
        let mut event = Event::Accepted;
        if self.fused.is_none() {
            s.rebuild(q);
        } else {
            let n = s.update(q)?;
            *nis = Some(n);
            if n > GATE {
                self.good = 0;
                self.rejects += 1;
                if self.rejects < 3 {
                    return Some(Event::Gated);
                }
                *s = State {
                    q,
                    ..State::default()
                };
                event = Event::Restart;
            }
        }
        self.fused = Some(t);
        self.good = (self.good + 1).min(2);
        self.rejects = 0;
        for _ in 0..age {
            self.propagate(i);
            i = (i + 1) % 3;
        }
        Some(event)
    }
}

#[cfg(test)]
#[test]
fn numerical_fault_invalidates_and_discards_the_prior() {
    let mut f = Filter::default();
    f.slots[0].state.p[3][3] = -1.;
    let out = f.tick(Packet {
        now: 0,
        mid: None,
        end: Some(Message {
            sample: 0,
            arrival: 0,
            valid: true,
            value: [0.; 3],
        }),
        tracker: None,
    });
    assert_eq!(out.event, Event::Numerical);
    assert!(!out.message.valid);
    assert_eq!(f.current().p, State::default().p);
}
