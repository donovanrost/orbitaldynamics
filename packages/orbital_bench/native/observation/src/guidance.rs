//! Private host study. All times are scenario ns from noon J2000 GPS.
//! The caller binds clearance to the approved table and recorded stream.
use orbital_foundation_rotation::{Quaternion, RadPerSec, RadPerSec2, Reference, Vector3};
type Q = [f64; 4];
type V = [f64; 3];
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

impl core::fmt::Display for Invalid {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Window => f.write_str("invalid guidance window"),
            Self::Uncovered => f.write_str("guidance window not covered"),
            Self::Quality => f.write_str("insufficient guidance quality"),
            Self::Source => f.write_str("invalid guidance source"),
            Self::Expired => f.write_str("guidance expired"),
            Self::Epoch => f.write_str("invalid guidance epoch"),
            Self::Derivative => f.write_str("invalid guidance derivative"),
            Self::NonFinite => f.write_str("non-finite guidance value"),
            Self::Geometry => f.write_str("invalid guidance geometry"),
            Self::Range => f.write_str("guidance value out of range"),
        }
    }
}

impl core::error::Error for Invalid {}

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
        let (s, c) = sin_cos((self.speed + 0.5 * self.accel * dt) * dt * 0.5);
        let [x, y, z] = scale(self.axis, s);
        Reference {
            attitude: Quaternion(product([c, x, y, z], self.pose)),
            rate_inertial_rad_s: RadPerSec::new(Vector3(scale(
                self.axis,
                self.speed + self.accel * dt,
            ))),
            acceleration_inertial_rad_s2: RadPerSec2::new(Vector3(scale(self.axis, self.accel))),
        }
    }
}

pub struct Table<S> {
    math: core::marker::PhantomData<S>,
    header: Header,
    phases: [Phase; 7],
    count: usize,
}

pub(crate) fn unit(q: Q) -> bool {
    (q.iter().map(|x| x * x).sum::<f64>() - 1.).abs() <= 1e-12
}
fn stationary(attitude: Q) -> Reference {
    Reference {
        attitude: Quaternion(attitude),
        rate_inertial_rad_s: RadPerSec::ZERO,
        acceleration_inertial_rad_s2: RadPerSec2::ZERO,
    }
}

impl<S: nav::Sqrt> Table<S> {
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
            let pose = cmd.initial.attitude;
            let w = cmd.initial.rate_inertial_rad_s.vector();
            let a = cmd.initial.acceleration_inertial_rad_s2.vector();
            let (speed, accel) = (norm::<S>(w.0), norm::<S>(a.0));
            if !unit(pose.0) || !(speed <= h.speed + 1e-14 && accel <= h.accel + 1e-14) {
                return Err("initial");
            }
            let axis = if accel > 0. {
                scale(a.0, 1. / accel)
            } else if speed > 0. {
                scale(w.0, 1. / speed)
            } else {
                [0.; 3]
            };
            let signed = dot(w.0, axis);
            if (stop - cursor) * h.speed > 2. * core::f64::consts::PI
                || norm::<S>(add(w.0, scale(axis, -signed))) > 1e-14
                || (signed + accel * (stop - cursor)).abs() > h.speed + 1e-14
            {
                return Err("phase");
            }
            let prev = previous.attitude;
            let error = product(pose.0, prev.conjugate().0);
            if norm::<S>([error[1], error[2], error[3]]) > 5e-11
                || norm::<S>(add(
                    w.0,
                    scale(previous.rate_inertial_rad_s.vector().0, -1.),
                )) > 1e-12
            {
                return Err("join");
            }
            phases[i] = Phase {
                start: cursor,
                end: stop,
                pose: pose.0,
                axis,
                speed: signed,
                accel,
            };
            previous = phases[i].at(stop);
            cursor = stop;
        }
        if to == end && norm::<S>(previous.rate_inertial_rad_s.vector().0) > 1e-12 {
            return Err("moving terminal");
        }
        Ok(Self {
            math: core::marker::PhantomData,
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
                        .attitude
                        .0,
                )),
                Segment::Nadir => nadir::<S>(time, orbit, h.mount),
                Segment::Outside => Err(Invalid::Window),
            }
        };
        Sample { time, segment, row }
    }
}

pub fn nadir<S: nav::Sqrt>(
    time: Scenario,
    orbit: Option<&Orbit>,
    mount: Q,
) -> Result<Reference, Invalid> {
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
    let radius = norm::<S>(o.r);
    let speed = norm::<S>(o.v);
    let h = cross(o.r, o.v);
    let momentum = norm::<S>(h);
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
    let attitude = product(axes::<S>(t, scale(n, -1.), scale(r, -1.)), mount);
    let rate = add(scale(r, p), scale(n, q));
    let acceleration = add(scale(r, dp), scale(n, dq));
    if !unit(attitude) || !rate.iter().chain(&acceleration).all(|x| x.is_finite()) {
        return Err(Invalid::Range);
    }
    Ok(Reference {
        attitude: Quaternion(attitude),
        rate_inertial_rad_s: RadPerSec::new(Vector3(rate)),
        acceleration_inertial_rad_s2: RadPerSec2::new(Vector3(acceleration)),
    })
}

// Orbit, tape and guidance tables use arrays at their boundaries.
pub(crate) fn add(a: V, b: V) -> V {
    (Vector3(a) + Vector3(b)).0
}
pub(crate) fn scale(a: V, k: f64) -> V {
    Vector3(a).scale(k).0
}
pub(crate) fn dot(a: V, b: V) -> f64 {
    Vector3(a).dot(Vector3(b))
}
pub(crate) fn norm<S: nav::Sqrt>(a: V) -> f64 {
    S::sqrt(dot(a, a))
}
pub(crate) fn cross(a: V, b: V) -> V {
    Vector3(a).cross(Vector3(b)).0
}
pub(crate) fn product(a: Q, b: Q) -> Q {
    Quaternion(a).product(Quaternion(b)).0
}

// Select the largest quaternion component before dividing by it.
fn axes<S: nav::Sqrt>([a, d, g]: V, [b, e, h]: V, [c, f, i]: V) -> Q {
    let q = if a + e + i > 0. {
        [1. + a + e + i, h - f, c - g, d - b]
    } else if a > e && a > i {
        [h - f, 1. + a - e - i, b + d, c + g]
    } else if e > i {
        [c - g, b + d, 1. - a + e - i, f + h]
    } else {
        [d - b, c + g, f + h, 1. - a - e + i]
    };
    let k = 1. / S::sqrt(q.iter().map(|x| x * x).sum::<f64>());
    q.map(|x| x * k)
}

// Phase half-angles are bounded by pi. Reduce to ±pi/4 before the
// degree 17/16 Taylor polynomials. Use separate operations on every host.
pub(crate) fn sin_cos(x: f64) -> (f64, f64) {
    use core::f64::consts::FRAC_PI_2;
    let n = (x / FRAC_PI_2 + 0.5f64.copysign(x)) as i32;
    let y = x - f64::from(n) * FRAC_PI_2;
    let z = y * y;
    let s = y
        * (1.0
            + z * (-0.16666666666666666
                + z * (0.008333333333333333
                    + z * (-0.0001984126984126984
                        + z * (2.7557319223985893e-06
                            + z * (-2.505210838544172e-08
                                + z * (1.6059043836821613e-10
                                    + z * (-7.647163731819816e-13
                                        + z * 2.8114572543455206e-15))))))));
    let c = 1.0
        + z * (-0.5
            + z * (0.041666666666666664
                + z * (-0.001388888888888889
                    + z * (2.48015873015873e-05
                        + z * (-2.755731922398589e-07
                            + z * (2.08767569878681e-09
                                + z * (-1.1470745597729725e-11 + z * 4.779477332387385e-14)))))));
    match n.rem_euclid(4) {
        0 => (s, c),
        1 => (c, -s),
        2 => (-s, -c),
        _ => (-c, s),
    }
}

#[test]
fn reduced_series() {
    for i in -16384..=16384 {
        let x = core::f64::consts::PI * f64::from(i) / 16384.;
        let (s, c) = sin_cos(x);
        let (a, b) = x.sin_cos();
        assert!((s - a).abs().max((c - b).abs()) <= 2e-15);
    }
}
