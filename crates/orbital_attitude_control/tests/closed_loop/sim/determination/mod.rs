//! The simulator generates independent packets even during lost deliveries.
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

fn norm(x: Vector) -> f64 {
    x.iter().map(|x| x * x).sum::<f64>().sqrt()
}
fn diff(a: Vector, b: Vector) -> Vector {
    from_fn(|i| a[i] - b[i])
}
fn message<V>(t: u64, value: V) -> Message<V> {
    Message {
        sample: t,
        arrival: t,
        valid: true,
        value,
    }
}
fn normal(r: &mut Noise) -> Vector {
    from_fn(|_| {
        let u = (1. - r.draw(1.)) * 0.5;
        (-2. * u.ln()).sqrt() * (std::f64::consts::PI * r.draw(1.)).cos()
    })
}
struct Source {
    bias: Vector,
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
            bias: normal(&mut next()).map(|x| x * BIAS),
            mid: next(),
            end: next(),
            tracker: next(),
            sign: next(),
            feedback: next(),
            start: 150 + (next().next() % 81) as usize,
            extra: stream,
        }
    }
    fn packet(&mut self, k: usize, q: Quaternion, mid: Vector, end: Vector, scale: f64) -> Packet {
        let now = k as u64 * T;
        let gyro = |rate: Vector, noise: Vector| {
            from_fn(|i| rate[i] + self.bias[i] + scale * RATE * noise[i])
        };
        let mut half = message(now, gyro(mid, normal(&mut self.mid)));
        half.sample = now.saturating_sub(T / 2);
        let endpoint = gyro(end, normal(&mut self.end));
        let v = normal(&mut self.tracker).map(|x| x * ANGLE * scale);
        let t = norm(v);
        let mut obs = if t == 0. {
            q
        } else {
            product(q, rotation(v.map(|x| x / t), t))
        };
        if self.sign.next() & 1 == 1 {
            obs = obs.map(|x| -x);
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
    bias: Vector,
    mid: Noise,
    end: Noise,
}
impl Second {
    fn new(src: &mut Source) -> Self {
        let mut next = || Noise(src.extra.next());
        Self {
            bias: normal(&mut next()).map(|x| x * BIAS),
            mid: next(),
            end: next(),
        }
    }
    fn pair(&mut self, p: &Packet, mid: Vector, end: Vector, step: f64) -> Pair {
        let mut bias = self.bias;
        bias[0] += step;
        let sample = |m: Message<Vector>, rate: Vector, noise: Vector| Message {
            value: from_fn(|i| rate[i] + bias[i] + RATE * noise[i]),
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
