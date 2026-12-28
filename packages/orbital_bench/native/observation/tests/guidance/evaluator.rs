//! Private host study. All times are scenario ns from noon J2000 GPS.
//! The caller binds clearance to the approved table and recorded stream.
use control::{Quaternion as Q, Reference, Vector as V};
use tag::{Quality, Scenario, Source, TagV1};

#[derive(Clone, Copy)]
pub struct Orbit {
    pub tag: TagV1<Scenario>,
    pub r: V,
    pub v: V,
    pub a: Option<V>,
    pub j: Option<V>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Invalid {
    Window,
    Uncovered,
    Quality,
    Source,
    Expired,
    Epoch,
    Derivative,
    NonFinite,
    Geometry,
    Range,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Segment {
    Outside,
    Hold,
    Motion(u8),
    Stopped,
    Nadir,
}

#[derive(Debug, Clone, Copy)]
pub struct Sample {
    pub time: Scenario,
    pub segment: Segment,
    pub row: Result<Reference, Invalid>,
}

#[derive(Clone, Copy)]
pub struct Header {
    pub version: u8,
    pub frame: u8,
    pub times: [u64; 4],
    pub clearance: [u64; 2],
    pub mount: Q,
    pub hold: Q,
    pub speed: f64,
    pub accel: f64,
}

#[derive(Clone, Copy)]
pub struct Command {
    pub start: f64,
    pub end: f64,
    pub initial: Reference,
}

#[derive(Clone, Copy, Default)]
struct Phase {
    start: f64,
    end: f64,
    pose: Q,
    axis: V,
    speed: f64,
    accel: f64,
}

impl Phase {
    fn at(&self, t: f64) -> Reference {
        let dt = t - self.start;
        let (s, c) = ((self.speed + 0.5 * self.accel * dt) * dt * 0.5).sin_cos();
        let [x, y, z] = scale(self.axis, s);
        Reference {
            attitude: product([c, x, y, z], self.pose),
            rate: scale(self.axis, self.speed + self.accel * dt),
            acceleration: scale(self.axis, self.accel),
        }
    }
}

pub struct Table {
    header: Header,
    phases: [Phase; 7],
    count: usize,
}

fn unit(q: Q) -> bool {
    (q.iter().map(|x| x * x).sum::<f64>() - 1.).abs() <= 1e-12
}
fn stationary(attitude: Q) -> Reference {
    Reference {
        attitude,
        rate: [0.; 3],
        acceleration: [0.; 3],
    }
}

impl Table {
    pub fn load(h: Header, commands: &[Command]) -> Result<Self, &'static str> {
        let [start, from, to, end] = h.times;
        let [lo, hi] = h.clearance;
        if h.version != 1
            || h.frame != 1
            || !(start <= from && from < to && to <= end && start <= lo && lo <= hi && hi <= end)
            || !unit(h.mount)
            || !unit(h.hold)
            || !(h.speed > 0.
                && h.speed <= 1f64.to_radians() + 1e-14
                && h.accel > 0.
                && h.accel <= 0.1f64.to_radians() + 1e-14)
            || !(1..=7).contains(&commands.len())
        {
            return Err("header");
        }
        let mut phases = [Phase::default(); 7];
        let mut cursor = 0.;
        let mut previous = stationary(h.hold);
        for (i, cmd) in commands.iter().enumerate() {
            let mut stop = cmd.end;
            if i + 1 == commands.len() {
                let duration = (to - from) as f64 / 1e9;
                if !stop.is_finite() || (stop - duration).abs() > 1e-12 {
                    return Err("duration");
                }
                stop = duration;
            }
            if cmd.start != cursor || !stop.is_finite() || stop <= cursor {
                return Err("tiling");
            }
            let Reference {
                attitude: pose,
                rate: w,
                acceleration: a,
            } = cmd.initial;
            let (speed, accel) = (norm(w), norm(a));
            if !unit(pose) || !(speed <= h.speed + 1e-14 && accel <= h.accel + 1e-14) {
                return Err("initial");
            }
            let axis = if accel > 0. {
                scale(a, 1. / accel)
            } else if speed > 0. {
                scale(w, 1. / speed)
            } else {
                [0.; 3]
            };
            let signed = dot(w, axis);
            if norm(add(w, scale(axis, -signed))) > 1e-14
                || (signed + accel * (stop - cursor)).abs() > h.speed + 1e-14
            {
                return Err("phase");
            }
            let prev = previous.attitude;
            let error = product(pose, [prev[0], -prev[1], -prev[2], -prev[3]]);
            if norm([error[1], error[2], error[3]]) > 5e-11
                || norm(add(w, scale(previous.rate, -1.))) > 1e-12
            {
                return Err("join");
            }
            phases[i] = Phase {
                start: cursor,
                end: stop,
                pose,
                axis,
                speed: signed,
                accel,
            };
            previous = phases[i].at(stop);
            cursor = stop;
        }
        if to == end && norm(previous.rate) > 1e-12 {
            return Err("moving terminal");
        }
        Ok(Self {
            header: h,
            phases,
            count: commands.len(),
        })
    }

    pub fn phase(&self, index: usize, t: f64) -> Option<Reference> {
        let p = self.phases[..self.count].get(index)?;
        (p.start <= t && t <= p.end).then(|| p.at(t))
    }

    #[inline(never)]
    pub fn sample(&self, time: Scenario, orbit: Option<&Orbit>) -> Sample {
        let t = time.0;
        let h = &self.header;
        let [start, from, to, end] = h.times;
        let [lo, hi] = h.clearance;
        let segment = if t < start || t > end {
            Segment::Outside
        } else if t < from {
            Segment::Hold
        } else if t >= to && to < end {
            Segment::Nadir
        } else if t == to {
            Segment::Stopped
        } else {
            let dt = (t - from) as f64 / 1e9;
            let i = self.phases[..self.count - 1].partition_point(|p| p.end <= dt);
            Segment::Motion(i as u8)
        };
        let row = if segment == Segment::Outside {
            Err(Invalid::Window)
        } else if t < lo || t > hi {
            Err(Invalid::Uncovered)
        } else {
            match segment {
                Segment::Hold => Ok(stationary(h.hold)),
                Segment::Motion(i) => self
                    .phase(i as usize, (t - from) as f64 / 1e9)
                    .ok_or(Invalid::Range),
                // Motion.at_epoch selects the empty terminal ramp for a rest endpoint.
                Segment::Stopped => Ok(stationary(
                    self.phases[self.count - 1]
                        .at((to - from) as f64 / 1e9)
                        .attitude,
                )),
                Segment::Nadir => nadir(time, orbit, h.mount),
                Segment::Outside => Err(Invalid::Window),
            }
        };
        Sample { time, segment, row }
    }
}

pub(super) fn nadir(time: Scenario, orbit: Option<&Orbit>, mount: Q) -> Result<Reference, Invalid> {
    let o = orbit.ok_or(Invalid::Quality)?;
    if o.tag.quality != Quality::Valid {
        return Err(Invalid::Quality);
    }
    if o.tag.source != Source::RecordedEstimate {
        return Err(Invalid::Source);
    }
    if o.tag.valid_through < time {
        return Err(Invalid::Expired);
    }
    if o.tag.sample != time {
        return Err(Invalid::Epoch);
    }
    let (a, j) = o.a.zip(o.j).ok_or(Invalid::Derivative)?;
    if ![o.r, o.v, a, j].iter().flatten().all(|x| x.is_finite()) {
        return Err(Invalid::NonFinite);
    }
    let radius = norm(o.r);
    let speed = norm(o.v);
    let h = cross(o.r, o.v);
    let momentum = norm(h);
    if !radius.is_finite() || !speed.is_finite() || !momentum.is_finite() {
        return Err(Invalid::Range);
    }
    if radius < 1e-12 || speed < 1e-12 || momentum == 0. {
        return Err(Invalid::Geometry);
    }
    let r = scale(o.r, 1. / radius);
    let n = scale(h, 1. / momentum);
    let t = cross(n, r);
    let u = dot(o.v, r);
    let b = dot(o.v, t);
    if b < 1e-8 * speed {
        return Err(Invalid::Geometry);
    }
    // R' = q T, N' = -p T. The transverse terms in (p R + q N)' cancel.
    let p = dot(a, n) / b;
    let q = b / radius;
    let at = dot(a, t);
    let db = at - q * u;
    let dp = (dot(j, n) - p * at - p * db) / b;
    let dq = (at - 2. * q * u) / radius;
    let attitude = product(axes(t, scale(n, -1.), scale(r, -1.)), mount);
    let rate = add(scale(r, p), scale(n, q));
    let acceleration = add(scale(r, dp), scale(n, dq));
    if !unit(attitude) || !rate.iter().chain(&acceleration).all(|x| x.is_finite()) {
        return Err(Invalid::Range);
    }
    Ok(Reference {
        attitude,
        rate,
        acceleration,
    })
}

fn add(a: V, b: V) -> V {
    [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
}
fn scale(a: V, k: f64) -> V {
    a.map(|x| x * k)
}
fn dot(a: V, b: V) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
fn norm(a: V) -> f64 {
    dot(a, a).sqrt()
}
fn cross([x, y, z]: V, [a, b, c]: V) -> V {
    [y * c - z * b, z * a - x * c, x * b - y * a]
}
fn product([a, b, c, d]: Q, [w, x, y, z]: Q) -> Q {
    [
        a * w - b * x - c * y - d * z,
        a * x + b * w + c * z - d * y,
        a * y - b * z + c * w + d * x,
        a * z + b * y - c * x + d * w,
    ]
}

// Select the largest quaternion component before dividing by it.
fn axes([a, d, g]: V, [b, e, h]: V, [c, f, i]: V) -> Q {
    let q = if a + e + i > 0. {
        [1. + a + e + i, h - f, c - g, d - b]
    } else if a > e && a > i {
        [h - f, 1. + a - e - i, b + d, c + g]
    } else if e > i {
        [c - g, b + d, 1. - a + e - i, f + h]
    } else {
        [d - b, c + g, f + h, 1. - a - e + i]
    };
    let k = 1. / q.iter().map(|x| x * x).sum::<f64>().sqrt();
    q.map(|x| x * k)
}
