//! Held midpoint commands. Keep arithmetic and tie rules synchronized with
//! Attitude.Articulation. The working buffer commits only with battery energy.
mod enclosure;
use super::{decode, dot, geometry, grid, motion, Handle, Model, Stop, Summary};
use enclosure::{Cone, Probe, Proof, Reason};
use orbital_trajectory::V;
use rustler::Binary;
use std::f64::consts::PI;
const REWIND_BAND: f64 = 0.01;
const RAD: f64 = PI / 180.;
type Triple = (f64, f64, f64);
type Joint = (Triple, f64, f64, f64, f64, Option<f64>);
type Pair = (f64, f64);
#[derive(Clone, Copy, Default, rustler::NifTuple)]
struct Totals {
    ideal: f64,
    actual: f64,
    travel: f64,
    lag: f64,
    singular: f64,
    commanded: f64,
    limited: f64,
    peak_rate: f64,
    peak_accel: f64,
}
type Panel = (Triple, f64, bool, Vec<Joint>, Vec<Pair>, Totals);
#[derive(Clone, Copy, Default)]
struct JointState {
    axis: V,
    lo: f64,
    hi: f64,
    speed: f64,
    accel: f64,
    value: Option<f64>,
    x: f64,
    v: f64,
}
#[derive(Clone, Copy)]
struct Array {
    normal: V,
    area: f64,
    track: bool,
    count: usize,
    joints: [JointState; 2],
    totals: Totals,
}
fn cross([x, y, z]: V, [a, b, c]: V) -> V {
    [y * c - z * b, z * a - x * c, x * b - y * a]
}
fn rotate(a: V, n: V, t: f64) -> V {
    let c = (t * RAD).cos();
    let s = std::hint::black_box(t * RAD).sin();
    let v = cross(a, n);
    let h = dot(a, n) * (1. - c);
    std::array::from_fn(|i| n[i] * c + v[i] * s + a[i] * h)
}
impl JointState {
    fn copy(&self, t: f64) -> Option<f64> {
        let l = ((self.lo - t) / 360.).ceil();
        let h = ((self.hi - t) / 360.).floor();
        if l > h {
            return None;
        }
        let turn = ((self.x - t) / 360.).round().max(l).min(h);
        Some((t + 360. * turn).max(self.lo).min(self.hi))
    }
    fn hinge(&self, n: V, s: V) -> (f64, f64, bool, bool) {
        let a = self.axis;
        let h = dot(n, a);
        let x = dot(s, std::array::from_fn(|i| n[i] - a[i] * h));
        let y = dot(s, cross(a, n));
        let r = (x * x + y * y).sqrt();
        let ideal = dot(s, a) * h + r;
        if r < 1e-12 {
            return (self.x, ideal, false, true);
        }
        let t = y.atan2(x) / RAD;
        if let Some(p) = self.copy(t) {
            return (p, ideal, false, false);
        }
        let goal = if ((t - self.lo) * RAD).cos() >= ((t - self.hi) * RAD).cos() {
            self.lo
        } else {
            self.hi
        };
        (goal, ideal, true, false)
    }
    fn execute(&mut self, goal: Option<f64>, dt: f64) -> (f64, f64, f64, f64) {
        let (x, v, a) = (self.x, self.v, self.accel);
        let stop = x + v * v.abs() / (2. * a);
        let target = goal.unwrap_or(stop).max(self.lo).min(self.hi);
        if goal.is_none() || target == stop {
            let end = v.abs() / a;
            let decel = if v < 0. { -a } else { a };
            let at = |t: f64| {
                if t < end {
                    (
                        target - 0.5 * decel * (end - t) * (end - t),
                        decel * (end - t),
                    )
                } else {
                    (target, 0.)
                }
            };
            (self.x, self.v) = at(dt);
            return (
                at(dt / 2.).0,
                target,
                v.abs(),
                if end > 0. { a } else { 0. },
            );
        }
        let sign = if target >= stop { 1. } else { -1. };
        let u = sign * v;
        let d = sign * (target - x);
        let peak = (a * d + v * v / 2.).max(0.).sqrt().min(self.speed);
        let t1 = ((peak - u) / a).max(0.);
        let coast = if peak == self.speed {
            ((d - (peak * peak - v * v / 2.) / a) / peak).max(0.)
        } else {
            0.
        };
        let t2 = t1 + coast;
        let t3 = t2 + peak / a;
        let w = sign * peak;
        let acc = sign * a;
        let at = |t: f64| {
            if t < t1 {
                (x + t * (v + 0.5 * acc * t), v + acc * t)
            } else if t < t2 {
                (target - w * (t2 - t + 0.5 * (t3 - t2)), w)
            } else if t < t3 {
                (target - 0.5 * acc * (t3 - t) * (t3 - t), acc * (t3 - t))
            } else {
                (target, 0.)
            }
        };
        (self.x, self.v) = at(dt);
        let speed = if dt < t1 {
            (v + acc * dt).abs()
        } else {
            w.abs()
        };
        (
            at(dt / 2.).0,
            target,
            v.abs().max(speed),
            if t1 > 0. || (dt > t2 && t3 > t2) {
                a
            } else {
                0.
            },
        )
    }
}
fn solve(n: V, s: V, [j, k]: [JointState; 2], count: usize) -> ([f64; 2], f64, bool, bool) {
    if count == 1 {
        let (mut x, c, l, g) = j.hinge(n, s);
        if l {
            let near = if (j.lo - j.x).abs() <= (j.hi - j.x).abs() {
                j.lo
            } else {
                j.hi
            };
            if dot(rotate(j.axis, n, x), s) - dot(rotate(j.axis, n, near), s) <= REWIND_BAND {
                x = near
            }
        }
        return ([x, 0.], c.min(1.), l, g);
    }
    let (a, b) = (j.axis, k.axis);
    let u = cross(b, a);
    let (x, y, z) = (dot(s, u), dot(s, b), dot(s, a));
    let r = (x * x + y * y).sqrt();
    if r < 1e-12 {
        let (t, _, l, _) = k.hinge(n, rotate(a, s, -j.x));
        return ([j.x, t], 1., l, true);
    }
    let az = y.atan2(x) / RAD;
    let el = z.atan2(r) / RAD;
    let bias = dot(n, a).atan2(dot(n, u)) / RAD;
    let mut best = (f64::INFINITY, 0., 0.);
    for (h, e) in [(az, bias - el), (az + 180., bias + el - 180.)] {
        if let (Some(t), Some(w)) = (j.copy(h), k.copy(e)) {
            let row = ((t - j.x).abs() + (w - k.x).abs(), t, w);
            if row < best {
                best = row
            }
        }
    }
    if best.0.is_finite() {
        return ([best.1, best.2], 1., false, false);
    }
    let points = [j.lo, j.hi].map(|t| [t, k.hinge(n, rotate(a, s, -t)).0]);
    let second = [k.lo, k.hi].map(|w| [j.hinge(rotate(b, n, w), s).0, w]);
    let edges = [points[0], points[1], second[0], second[1]].map(|[t, w]| {
        (
            dot(rotate(a, rotate(b, n, w), t), s),
            (t - j.x).abs() + (w - k.x).abs(),
            [t, w],
        )
    });
    let best = edges.iter().fold(f64::NEG_INFINITY, |x, e| x.max(e.0));
    let mut score = (f64::INFINITY, 0.);
    let mut answer = [0.; 2];
    for (c, distance, angles) in edges {
        if best - c <= REWIND_BAND && (distance, -c) < score {
            score = (distance, -c);
            answer = angles
        }
    }
    (answer, 1., true, false)
}
impl Array {
    fn step(&mut self, rotation: Option<motion::Rotation>, sun: V, dt: f64, flux: f64) -> f64 {
        let transform = |n| rotation.map_or(n, |rows| rows.map(|row| dot(row, n)));
        let mut normal = transform(self.normal);
        if self.count == 0 {
            return dot(normal, sun).clamp(0., 1.);
        }
        let mut js = self.joints;
        for j in &mut js[..self.count] {
            j.axis = transform(j.axis)
        }
        let (targets, ideal, mut limited, singular) = solve(normal, sun, js, self.count);
        let t = &mut self.totals;
        let zero = normal;
        let mut goals = [0.; 2];
        let mut commanded = !self.track;
        for i in (0..self.count).rev() {
            let j = &mut self.joints[i];
            let goal = if !self.track {
                j.value
            } else if singular && i == 0 {
                None
            } else {
                let requested = targets[i] + j.value.unwrap_or(0.);
                limited |= requested < j.lo || requested > j.hi;
                Some(requested)
            };
            commanded |= j.value.unwrap_or(0.) != 0.;
            let (x, setpoint, v, a) = j.execute(goal, dt);
            normal = rotate(js[i].axis, normal, x);
            goals[i] = setpoint;
            t.peak_rate = t.peak_rate.max(v);
            t.peak_accel = t.peak_accel.max(a);
        }
        let c = dot(normal, sun).clamp(0., 1.);
        let target = if limited || commanded || singular {
            let mut n = zero;
            for i in (0..self.count).rev() {
                n = rotate(js[i].axis, n, goals[i])
            }
            dot(n, sun)
        } else {
            ideal
        };
        let lag = target - c > 1e-6;
        limited &= ideal - target.max(0.) > 1e-6;
        t.ideal += flux * ideal.max(0.) * dt;
        t.actual += flux * c * dt;
        if limited && self.track {
            t.travel += dt
        }
        if lag {
            t.lag += dt
        }
        if singular && self.track {
            t.singular += dt
        }
        if commanded {
            t.commanded += dt
        }
        if lag || (limited && self.track) {
            t.limited += dt
        }
        c
    }
}
type Output = (Summary, Vec<(Vec<Pair>, Totals)>, Reason, Option<Proof>);
#[rustler::nif(schedule = "DirtyCpu")]
fn articulated(
    source: Handle,
    span: grid::Span,
    boundaries: Binary,
    m: Model,
    pose: (Vec<Panel>, Option<motion::Command>),
    loads: Pair,
    state: (f64, f64, f64),
    (skip, cone, audit): (usize, Option<Cone>, Option<Proof>),
) -> Option<Output> {
    let source = decode(source).ok()?;
    let (panels, cmd) = pose;
    if !(1..=32).contains(&panels.len()) || span.0 < source.first() || span.1 > source.last() {
        return None;
    }
    let mut arrays = Vec::with_capacity(panels.len());
    for (n, area, track, defs, positions, totals) in panels {
        let count = defs.len();
        if count > 2 || positions.len() != count {
            return None;
        }
        let mut joints = [JointState::default(); 2];
        for (i, ((axis, lo, hi, speed, accel, value), (x, v))) in
            defs.into_iter().zip(positions).enumerate()
        {
            if !(lo < hi && speed > 0. && accel > 0.) {
                return None;
            }
            joints[i] = JointState {
                axis: axis.into(),
                lo,
                hi,
                speed,
                accel,
                value,
                x,
                v,
            };
        }
        arrays.push(Array {
            normal: n.into(),
            area,
            track,
            count,
            joints,
            totals,
        });
    }
    let mut pending = arrays.clone();
    let times = grid::epochs(span, &boundaries)?;
    let mut acc = Summary::new(state, *times.get(skip)?);
    let mut reason = Reason::Exact;
    let mut enclosed = None;
    let probe = if let Some(cone) = cone {
        if cmd.is_some() || skip != 0 || audit.is_some() {
            return None;
        }
        match Probe::new(&arrays, cone, times.len()) {
            Ok(p) => {
                reason = Reason::Transient;
                Some(p)
            }
            Err(r) => {
                reason = r;
                None
            }
        }
    } else {
        None
    };
    if audit
        .as_ref()
        .is_some_and(|rows| rows.len() != arrays.len())
    {
        return None;
    }
    for &end in &times[skip + 1..] {
        let Some(t) = grid::midpoint(acc.last, end) else {
            acc.stop = Some(Stop::EpochResolution);
            break;
        };
        let dt = end - acc.last;
        let watts = (|| {
            let g = geometry(source.position(t)?, source.sun_position(t)?, m.radii)?;
            let fraction = g.visible();
            let flux = if let Some(d) = m.distance {
                let ratio = d / g.range;
                m.irradiance * ratio * ratio
            } else {
                m.irradiance
            };
            let rotation = match cmd {
                Some(c) => Some(motion::rotation(c, t)?),
                None => None,
            };
            let mut total = 0.;
            for (i, (prev, panel)) in arrays.iter().zip(&mut pending).enumerate() {
                *panel = *prev;
                let c = panel.step(rotation, g.ray, dt, flux * fraction);
                if audit
                    .as_ref()
                    .is_some_and(|rows| !enclosure::verify(panel, c, &rows[i]))
                {
                    return None;
                }
                total += fraction
                    * (flux * c)
                    * panel.area
                    * if m.input_limit.is_some() { 1. } else { m.bus };
            }
            let watts = m.input_limit.map_or(total, |l| total.min(l) * m.bus);
            (total.is_finite() && (0. ..=1e12).contains(&watts)).then_some(watts)
        })();
        let Some(watts) = watts else {
            acc.stop = Some(Stop::SolarInput);
            break;
        };
        if !acc.advance(&m, watts - loads.0 - loads.1, end) {
            acc.stop = Some(Stop::BatteryCheck);
            break;
        }
        std::mem::swap(&mut arrays, &mut pending);
        if let Some(p) = &probe {
            if end < span.1 && p.entered(&arrays) {
                // A mandatory contact edge can be one ulp from another.
                // Never certify across a gap the scalar sampler cannot resolve.
                if times[acc.count..]
                    .windows(2)
                    .all(|w| grid::midpoint(w[0], w[1]).is_some())
                {
                    enclosed = Some(p.proof.clone());
                    reason = Reason::Enclosed;
                    break;
                }
                reason = Reason::Unresolved;
                // Resume exactly; the first unresolvable edge stops the batch.
                break;
            }
        }
    }
    Some((
        acc,
        arrays
            .iter()
            .map(|p| {
                (
                    p.joints[..p.count].iter().map(|j| (j.x, j.v)).collect(),
                    p.totals,
                )
            })
            .collect(),
        reason,
        enclosed,
    ))
}
