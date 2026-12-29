//! Fixed-storage one-second host MEKF. Body-to-inertial Hamilton rotations,
//! body rates in rad/s and unsigned scenario nanoseconds.
mod math;
pub mod monitor;
use crate::{Estimate, Quaternion, Vector3};
use core::array::from_fn;
use math::{factor, Cov};
const T: u64 = 1_000_000_000;
pub trait Sqrt {
    fn sqrt(x: f64) -> f64;
}
#[derive(Clone, Copy, Debug)]
pub struct Message<V> {
    pub sample: u64,
    pub arrival: u64,
    pub valid: bool,
    pub value: V,
}

/// Independent per-reading standard deviations, one-second bias increment
/// and additional allowed gyro sample age in nanoseconds.
#[derive(Clone, Copy, Debug)]
pub struct Config {
    angle: [f64; 3],
    rate: f64,
    walk: f64,
    latency: u64,
}
impl Config {
    pub fn new(angle: [f64; 3], rate: f64, walk: f64, latency: u64) -> Option<Self> {
        (angle
            .into_iter()
            .chain([rate])
            .all(|x| x > 0. && x.is_finite())
            && walk >= 0.
            && walk.is_finite()
            && latency < T / 2)
            .then_some(Self {
                angle,
                rate,
                walk,
                latency,
            })
    }
}
impl Default for Config {
    fn default() -> Self {
        Self {
            angle: [ANGLE; 3],
            rate: RATE,
            walk: 0.,
            latency: 0,
        }
    }
}
pub const ANGLE: f64 = (20_f64 / 3600.).to_radians() / 1.7320508075688772;
pub const RATE: f64 = 2e-5 / 1.7320508075688772;
pub const BIAS: f64 = 1e-5;
const GATE: f64 = 21.107513466160444;

#[derive(Clone, Copy, Debug)]
pub struct State {
    pub q: Quaternion,
    pub bias: Vector3,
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
            q: Quaternion([1., 0., 0., 0.]),
            bias: Vector3::ZERO,
            p,
        }
    }
}
impl State {
    fn rebuild(&mut self, q: Quaternion, cfg: Config) {
        self.q = q;
        for i in 0..3 {
            for j in 0..6 {
                self.p[i][j] = 0.;
                self.p[j][i] = 0.;
            }
            self.p[i][i] = cfg.angle[i] * cfg.angle[i];
        }
    }
    fn bound<S: Sqrt>(&self) -> f64 {
        let upper = self.p[..3]
            .iter()
            .map(|row| row[..3].iter().map(|x| x.abs()).sum())
            .fold(0., f64::max);
        (3.77 * S::sqrt(upper)).to_degrees()
    }
}
#[derive(Clone, Copy, Debug)]
pub struct Packet {
    pub now: u64,
    pub mid: Option<Message<Vector3>>,
    pub end: Option<Message<Vector3>>,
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
    mid: Vector3,
}
#[derive(Clone)]
pub struct Filter<S> {
    cfg: Config,
    math: core::marker::PhantomData<S>,
    slots: [Slot; 3],
    last: Option<u64>,
    depth: usize,
    seen: Option<u64>,
    fused: Option<u64>,
    good: u8,
    rejects: u8,
}
fn index(t: u64) -> usize {
    ((t / T) % 3) as usize
}
fn reading(m: Option<Message<Vector3>>, now: u64, age: u64, latency: u64) -> Option<Vector3> {
    let m = m?;
    (m.valid
        && now.checked_sub(m.sample)?.checked_sub(age)? <= latency
        && m.arrival == now
        && m.value.0.iter().all(|v| v.abs() <= 0.05))
    .then_some(m.value)
}
impl<S: Sqrt> Default for Filter<S> {
    fn default() -> Self {
        Self::new(Config::default())
    }
}
impl<S: Sqrt> Filter<S> {
    pub fn new(cfg: Config) -> Self {
        let mut slots = [Slot::default(); 3];
        slots[0].state.rebuild(Quaternion([1., 0., 0., 0.]), cfg);
        Self {
            cfg,
            math: core::marker::PhantomData,
            slots,
            last: None,
            depth: 0,
            seen: None,
            fused: None,
            good: 0,
            rejects: 0,
        }
    }
    pub fn fused(&self) -> Option<u64> {
        self.fused
    }

    pub fn current(&self) -> &State {
        &self.slots[index(self.last.unwrap_or(0))].state
    }
    fn broken(&mut self, now: u64, event: Event) -> Output {
        let mut prior = *self.current();
        prior.rebuild(Quaternion([1., 0., 0., 0.]), self.cfg);
        *self = Self::new(self.cfg);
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
                    body_rate: Vector3::ZERO,
                },
            },
            event,
            nis: None,
            bound_udeg: 0,
        }
    }
    #[cold]
    pub fn gyro_fault(&mut self, now: u64) {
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
        let end = reading(end, now, 0, self.cfg.latency);
        let mid = reading(mid, now, T / 2, self.cfg.latency);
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
            if self.propagate((i + 2) % 3).is_none() {
                return self.broken(now, Event::Numerical);
            }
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
        let bound = s.bound::<S>();
        if factor::<S, 6>(s.p).is_none()
            || !bound.is_finite()
            || !s.q.0.iter().chain(&s.bias.0).all(|x| x.is_finite())
        {
            return self.broken(now, Event::Numerical);
        }
        let valid =
            self.good >= 2 && bound <= 0.015 && !matches!(event, Event::Malformed | Event::Late);
        let value = Estimate {
            attitude: s.q,
            body_rate: end.unwrap() - s.bias,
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
            bound_udeg: {
                let x = bound * 1e6;
                let n = x as u64;
                n.saturating_add(u64::from(x > n as f64))
            },
        }
    }
    // Adjacent snapshots never alias. Write the prediction directly into
    // the next slot on both the forward path and delayed replay.
    fn propagate(&mut self, i: usize) -> Option<()> {
        let j = (i + 1) % 3;
        let [prev, next] = self.slots.get_disjoint_mut([i, j]).unwrap();
        next.state = prev.state.predict::<S>(next.mid, self.cfg)?;
        Some(())
    }
    fn fuse(&mut self, now: u64, m: Message<Quaternion>, nis: &mut Option<f64>) -> Option<Event> {
        let t = m.sample;
        let mut q = m.value;
        if !m.valid
            || !t.is_multiple_of(T)
            || t > m.arrival
            || m.arrival > now
            || crate::UnitQuaternion::checked(q).is_none()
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
        if q.leading_negative() {
            q = Quaternion(q.0.map(|v| -v));
        }
        let mut i = index(t);
        let s = &mut self.slots[i].state;
        let mut event = Event::Accepted;
        if self.fused.is_none() {
            s.rebuild(q, self.cfg);
        } else {
            let n = s.update::<S>(q, self.cfg)?;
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
                s.rebuild(q, self.cfg);
                event = Event::Restart;
            }
        }
        self.fused = Some(t);
        self.good = (self.good + 1).min(2);
        self.rejects = 0;
        for _ in 0..age {
            self.propagate(i)?;
            i = (i + 1) % 3;
        }
        Some(event)
    }
}

#[cfg(test)]
#[test]
fn numerical_fault_invalidates_and_discards_the_prior() {
    struct Host;
    impl Sqrt for Host {
        fn sqrt(x: f64) -> f64 {
            x.sqrt()
        }
    }
    let mut f = Filter::<Host>::default();
    f.slots[0].state.p[3][3] = -1.;
    let out = f.tick(Packet {
        now: 0,
        mid: None,
        end: Some(Message {
            sample: 0,
            arrival: 0,
            valid: true,
            value: Vector3::ZERO,
        }),
        tracker: None,
    });
    assert_eq!(out.event, Event::Numerical);
    assert!(!out.message.valid);
    assert_eq!(f.current().p, State::default().p);
}

#[test]
fn design_and_rotation_guards() {
    for bad in [0., -1., f64::NAN, f64::INFINITY] {
        assert!(Config::new([bad; 3], RATE, 0., 0).is_none());
        assert!(Config::new([ANGLE; 3], bad, 0., 0).is_none());
    }
    assert!(Config::new([ANGLE; 3], RATE, -1., 0).is_none());
    assert!(Config::new([ANGLE; 3], RATE, 0., T / 2).is_none());
    struct Host;
    impl Sqrt for Host {
        fn sqrt(x: f64) -> f64 {
            x.sqrt()
        }
    }
    let mut f = Filter::<Host> {
        fused: Some(0),
        last: Some(0),
        ..Default::default()
    };
    f.slots[0].state.bias = Vector3([0.26, 0., 0.]);
    let end = Message {
        sample: T,
        arrival: T,
        valid: true,
        value: Vector3::ZERO,
    };
    let out = f.tick(Packet {
        now: T,
        mid: Some(Message {
            sample: T / 2,
            ..end
        }),
        end: Some(end),
        tracker: None,
    });
    assert_eq!(out.event, Event::Numerical);
    assert!(!out.message.valid);
    assert_eq!(f.fused(), None);
}

#[cfg(test)]
#[test]
fn measurement_sign_and_innovation_tie() {
    struct Host;
    impl Sqrt for Host {
        fn sqrt(x: f64) -> f64 {
            x.sqrt()
        }
    }
    // Large measurement variance keeps the half turn below the gate and the
    // injected correction small. With prior i, conj(i) * 1 = -i, even at d=0.
    let cfg = Config::new([1.; 3], RATE, 0., 0).unwrap();
    let prior = State {
        q: Quaternion([0., 1., 0., 0.]),
        ..State::default()
    };
    for sign in [-1., 1.] {
        let q = [sign, -0., 0., 0.];
        let mut direct = prior;
        assert!(direct.update::<Host>(Quaternion(q), cfg).unwrap() < GATE);
        assert!(direct.q.0[0] * sign > 0.);
        let mut f = Filter::<Host>::new(cfg);
        f.fused = Some(0);
        f.slots[index(T)].state = prior;
        let measurement = Message {
            value: Quaternion(q),
            valid: true,
            sample: T,
            arrival: T,
        };
        assert_eq!(f.fuse(T, measurement, &mut None), Some(Event::Accepted));
        assert!(f.slots[index(T)].state.q.0[0] > 0.);
    }
}
