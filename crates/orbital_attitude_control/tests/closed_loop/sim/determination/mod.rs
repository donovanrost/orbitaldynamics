//! The simulator generates independent packets even during lost deliveries.
use orbital_foundation_rotation::{Quaternion, Vector3};
mod checks;
mod consistency;
mod timing;
mod trials;
use super::*;
use crate::estimator::*;
use monitor::{Monitor, Pair};
use orbital_attitude_control::estimator::{State, ANGLE, BIAS};
use stats::{seeds, COUNT};
use std::array::from_fn;

fn norm(x: Vector3) -> f64 {
    x.0.iter().map(|x| x * x).sum::<f64>().sqrt()
}
fn diff(a: Vector3, b: Vector3) -> Vector3 {
    Vector3(from_fn(|i| a.0[i] - b.0[i]))
}
fn message<V>(t: u64, value: V) -> Message<V> {
    Message {
        sample: t,
        arrival: t,
        valid: true,
        value,
    }
}
fn normal(r: &mut Noise) -> Vector3 {
    Vector3(from_fn(|_| {
        let u = (1. - r.draw(1.)) * 0.5;
        (-2. * u.ln()).sqrt() * (std::f64::consts::PI * r.draw(1.)).cos()
    }))
}
struct Source {
    bias: Vector3,
    mid: Noise,
    end: Noise,
    tracker: Noise,
    sign: Noise,
    feedback: Noise,
    start: usize,
    extra: Noise,
}
impl Source {
    fn new(seed: u64) -> Self {
        let mut stream = Noise(seed);
        let mut next = || Noise(stream.next());
        Self {
            bias: Vector3(normal(&mut next()).0.map(|x| x * BIAS)),
            mid: next(),
            end: next(),
            tracker: next(),
            sign: next(),
            feedback: next(),
            start: 150 + (next().next() % 81) as usize,
            extra: stream,
        }
    }
    fn packet(
        &mut self,
        k: usize,
        q: Quaternion,
        mid: Vector3,
        end: Vector3,
        scale: f64,
    ) -> Packet {
        let now = k as u64 * T;
        let gyro = |rate: Vector3, noise: Vector3| {
            Vector3(from_fn(|i| {
                rate.0[i] + self.bias.0[i] + scale * RATE * noise.0[i]
            }))
        };
        let mut half = message(now, gyro(mid, normal(&mut self.mid)));
        half.sample = now.saturating_sub(T / 2);
        let endpoint = gyro(end, normal(&mut self.end));
        let v = normal(&mut self.tracker).0.map(|x| x * ANGLE * scale);
        let t = norm(Vector3(v));
        let mut obs = if t == 0. {
            q
        } else {
            product(q, rotation(Vector3(v.map(|x| x / t)), t))
        };
        if self.sign.next() & 1 == 1 {
            obs = Quaternion(obs.0.map(|x| -x));
        }
        Packet {
            now,
            mid: (k > 0).then_some(half),
            end: Some(message(now, endpoint)),
            tracker: Some(message(now, obs)),
        }
    }
}
fn ranks(values: &mut [f64]) -> [f64; 3] {
    values.sort_by(f64::total_cmp);
    [50, 95, 100].map(|p| values[(values.len() * p).div_ceil(100) - 1])
}

struct Second {
    bias: Vector3,
    mid: Noise,
    end: Noise,
}
impl Second {
    fn new(src: &mut Source) -> Self {
        let mut next = || Noise(src.extra.next());
        Self {
            bias: Vector3(normal(&mut next()).0.map(|x| x * BIAS)),
            mid: next(),
            end: next(),
        }
    }
    fn pair(&mut self, p: &Packet, mid: Vector3, end: Vector3, step: f64) -> Pair {
        let mut bias = self.bias;
        bias.0[0] += step;
        let sample = |m: Message<Vector3>, rate: Vector3, noise: Vector3| Message {
            value: Vector3(from_fn(|i| rate.0[i] + bias.0[i] + RATE * noise.0[i])),
            ..m
        };
        let a = normal(&mut self.mid);
        let b = normal(&mut self.end);
        Pair {
            mid: p.mid.map(|m| sample(m, mid, a)),
            end: p.end.map(|m| sample(m, end, b)),
        }
    }
}
