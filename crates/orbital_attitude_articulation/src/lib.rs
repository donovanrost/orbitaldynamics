//! Sampled solar-array guidance. Angles are degrees, durations seconds.
//! Supply unit axes from the bus outward in the zero-angle frame. For two
//! axes the inner axis must be perpendicular to the outer axis and normal.
//! The caller supplies reachable states, unit rays and positive time steps.
pub mod enclosure;
use orbital_foundation_rotation::Vector3;
use std::f64::consts::PI;
type V = [f64; 3];
const REWIND_BAND: f64 = 0.01;
const RAD: f64 = PI / 180.;
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Travel {
    pub min_deg: f64,
    pub max_deg: f64,
}
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Joint {
    pub axis: V,
    pub travel: Travel,
    pub max_rate_deg_s: f64,
    pub max_accel_deg_s2: f64,
}
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct JointState {
    pub angle_deg: f64,
    pub rate_deg_s: f64,
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Mode {
    /// Optional offset in degrees per joint. Missing offsets mean positive zero.
    Track,
    /// Optional setpoint in degrees per joint. Missing setpoints brake to rest.
    Commanded,
}
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Axis {
    pub joint: Joint,
    pub state: JointState,
    pub setting_deg: Option<f64>,
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Drive {
    normal: V,
    mode: Mode,
    count: usize,
    joints: [Axis; 2],
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum InvalidDrive {
    JointCount,
    Limits,
}

impl core::fmt::Display for InvalidDrive {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::JointCount => f.write_str("invalid joint count"),
            Self::Limits => f.write_str("invalid joint limits"),
        }
    }
}

impl core::error::Error for InvalidDrive {}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pose {
    /// Bus outward. Unused slots are zero.
    pub targets_deg: [f64; 2],
    pub ideal_cosine: f64,
    pub travel_limited: bool,
    pub singular: bool,
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Move {
    pub midpoint_deg: f64,
    pub setpoint_deg: f64,
    pub end: JointState,
    pub braking_point_deg: f64,
    pub peak_rate_deg_s: f64,
    pub peak_accel_deg_s2: f64,
}
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Step {
    pub cosine: f64,
    pub ideal_cosine: f64,
    pub target_cosine: f64,
    pub travel: bool,
    pub lag: bool,
    pub singular: bool,
    pub commanded: bool,
    pub peak_rate_deg_s: f64,
    pub peak_accel_deg_s2: f64,
}
fn dot(a: V, b: V) -> f64 {
    Vector3(a).dot(Vector3(b))
}
fn cross(a: V, b: V) -> V {
    Vector3(a).cross(Vector3(b)).0
}
// Separate trig calls preserve the degree Rodrigues arithmetic of the scalar replay.
fn rotate(a: V, n: V, t: f64) -> V {
    let c = (t * RAD).cos();
    let s = std::hint::black_box(t * RAD).sin();
    let v = cross(a, n);
    let h = dot(a, n) * (1. - c);
    std::array::from_fn(|i| n[i] * c + v[i] * s + a[i] * h)
}
impl Axis {
    pub fn braking_point_deg(&self) -> f64 {
        let v = self.state.rate_deg_s;
        self.state.angle_deg + v * v.abs() / (2. * self.joint.max_accel_deg_s2)
    }
    /// Predict a held command without changing the incoming state.
    pub fn execute(mut self, goal_deg: Option<f64>, duration_s: f64) -> Move {
        let braking_point_deg = self.braking_point_deg();
        let (midpoint_deg, setpoint_deg, peak_rate_deg_s, peak_accel_deg_s2) =
            self.integrate(goal_deg, duration_s);
        Move {
            midpoint_deg,
            setpoint_deg,
            end: self.state,
            braking_point_deg,
            peak_rate_deg_s,
            peak_accel_deg_s2,
        }
    }

    fn winding(&self, t: f64) -> Option<f64> {
        let l = ((self.joint.travel.min_deg - t) / 360.).ceil();
        let h = ((self.joint.travel.max_deg - t) / 360.).floor();
        if l > h {
            return None;
        }
        let turn = ((self.state.angle_deg - t) / 360.).round().max(l).min(h);
        Some(
            (t + 360. * turn)
                .max(self.joint.travel.min_deg)
                .min(self.joint.travel.max_deg),
        )
    }
    fn hinge(&self, n: V, s: V) -> (f64, f64, bool, bool) {
        let a = self.joint.axis;
        let h = dot(n, a);
        let x = dot(s, std::array::from_fn(|i| n[i] - a[i] * h));
        let y = dot(s, cross(a, n));
        let r = (x * x + y * y).sqrt();
        let ideal = dot(s, a) * h + r;
        if r < 1e-12 {
            return (self.state.angle_deg, ideal, false, true);
        }
        let t = y.atan2(x) / RAD;
        if let Some(p) = self.winding(t) {
            return (p, ideal, false, false);
        }
        let goal = if ((t - self.joint.travel.min_deg) * RAD).cos()
            >= ((t - self.joint.travel.max_deg) * RAD).cos()
        {
            self.joint.travel.min_deg
        } else {
            self.joint.travel.max_deg
        };
        (goal, ideal, true, false)
    }
    fn integrate(&mut self, goal: Option<f64>, dt: f64) -> (f64, f64, f64, f64) {
        let (x, v, a) = (
            self.state.angle_deg,
            self.state.rate_deg_s,
            self.joint.max_accel_deg_s2,
        );
        let stop = self.braking_point_deg();
        let target = goal
            .unwrap_or(stop)
            .max(self.joint.travel.min_deg)
            .min(self.joint.travel.max_deg);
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
            (self.state.angle_deg, self.state.rate_deg_s) = at(dt);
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
        let peak = (a * d + v * v / 2.)
            .max(0.)
            .sqrt()
            .min(self.joint.max_rate_deg_s);
        let t1 = ((peak - u) / a).max(0.);
        let coast = if peak == self.joint.max_rate_deg_s {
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
        (self.state.angle_deg, self.state.rate_deg_s) = at(dt);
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
fn solve(n: V, s: V, [j, k]: [Axis; 2], count: usize) -> ([f64; 2], f64, bool, bool) {
    if count == 1 {
        let (mut x, c, l, g) = j.hinge(n, s);
        if l {
            let near = if (j.joint.travel.min_deg - j.state.angle_deg).abs()
                <= (j.joint.travel.max_deg - j.state.angle_deg).abs()
            {
                j.joint.travel.min_deg
            } else {
                j.joint.travel.max_deg
            };
            if dot(rotate(j.joint.axis, n, x), s) - dot(rotate(j.joint.axis, n, near), s)
                <= REWIND_BAND
            {
                x = near
            }
        }
        return ([x, 0.], c.min(1.), l, g);
    }
    let (a, b) = (j.joint.axis, k.joint.axis);
    let u = cross(b, a);
    let (x, y, z) = (dot(s, u), dot(s, b), dot(s, a));
    let r = (x * x + y * y).sqrt();
    if r < 1e-12 {
        let (t, _, l, _) = k.hinge(n, rotate(a, s, -j.state.angle_deg));
        return ([j.state.angle_deg, t], 1., l, true);
    }
    let az = y.atan2(x) / RAD;
    let el = z.atan2(r) / RAD;
    let bias = dot(n, a).atan2(dot(n, u)) / RAD;
    let mut best = (f64::INFINITY, 0., 0.);
    for (h, e) in [(az, bias - el), (az + 180., bias + el - 180.)] {
        if let (Some(t), Some(w)) = (j.winding(h), k.winding(e)) {
            let row = (
                (t - j.state.angle_deg).abs() + (w - k.state.angle_deg).abs(),
                t,
                w,
            );
            if row < best {
                best = row
            }
        }
    }
    if best.0.is_finite() {
        return ([best.1, best.2], 1., false, false);
    }
    let points = [j.joint.travel.min_deg, j.joint.travel.max_deg]
        .map(|t| [t, k.hinge(n, rotate(a, s, -t)).0]);
    let second = [k.joint.travel.min_deg, k.joint.travel.max_deg]
        .map(|w| [j.hinge(rotate(b, n, w), s).0, w]);
    let edges = [points[0], points[1], second[0], second[1]].map(|[t, w]| {
        (
            dot(rotate(a, rotate(b, n, w), t), s),
            (t - j.state.angle_deg).abs() + (w - k.state.angle_deg).abs(),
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
impl Drive {
    pub fn new(normal: V, mode: Mode, axes: &[Axis]) -> Result<Self, InvalidDrive> {
        let count = axes.len();
        if count > 2 {
            return Err(InvalidDrive::JointCount);
        }
        let mut joints = [Axis::default(); 2];
        for (slot, axis) in joints.iter_mut().zip(axes) {
            let j = axis.joint;
            if !(j.travel.min_deg < j.travel.max_deg
                && j.max_rate_deg_s > 0.
                && j.max_accel_deg_s2 > 0.)
            {
                return Err(InvalidDrive::Limits);
            }
            *slot = *axis;
        }
        Ok(Self {
            normal,
            mode,
            count,
            joints,
        })
    }
    #[inline]
    pub fn axes(&self) -> &[Axis] {
        &self.joints[..self.count]
    }
    fn tracks(&self) -> bool {
        self.mode == Mode::Track
    }
    /// Optimal uncommanded pose in the mount frame, before offsets and braking.
    pub fn pose(&self, sun: V) -> Pose {
        let (targets_deg, ideal_cosine, travel_limited, singular) = if self.count == 0 {
            ([0.; 2], dot(self.normal, sun).clamp(0., 1.), false, false)
        } else {
            solve(self.normal, sun, self.joints, self.count)
        };
        Pose {
            targets_deg,
            ideal_cosine,
            travel_limited,
            singular,
        }
    }
    /// Advance a tentative copy. Rotation rows map the zero-angle frame to the
    /// ray frame. Commit the returned drive only if the interval is accepted.
    #[inline]
    pub fn advance(mut self, rotation: Option<[V; 3]>, sun: V, dt: f64) -> (Self, Step) {
        let step = self.advance_in_place(rotation, sun, dt);
        (self, step)
    }
    /// Advance caller-owned scratch directly when replay already keeps
    /// separate committed and pending drives.
    #[inline]
    pub fn advance_in_place(&mut self, rotation: Option<[V; 3]>, sun: V, dt: f64) -> Step {
        let track = self.tracks();
        let transform = |n| rotation.map_or(n, |rows| rows.map(|row| dot(row, n)));
        let mut normal = transform(self.normal);
        if self.count == 0 {
            let cosine = dot(normal, sun).clamp(0., 1.);
            return Step {
                cosine,
                ideal_cosine: cosine,
                target_cosine: cosine,
                ..Step::default()
            };
        }
        let mut js = self.joints;
        for j in &mut js[..self.count] {
            j.joint.axis = transform(j.joint.axis)
        }
        let (targets, ideal, mut limited, singular) = solve(normal, sun, js, self.count);
        let mut t = Step::default();
        let zero = normal;
        let mut goals = [0.; 2];
        let mut commanded = !track;
        for i in (0..self.count).rev() {
            let j = &mut self.joints[i];
            let goal = if !track {
                j.setting_deg
            } else if singular && i == 0 {
                None
            } else {
                let requested = targets[i] + j.setting_deg.unwrap_or(0.);
                limited |= requested < j.joint.travel.min_deg || requested > j.joint.travel.max_deg;
                Some(requested)
            };
            commanded |= j.setting_deg.unwrap_or(0.) != 0.;
            let (x, setpoint, v, a) = j.integrate(goal, dt);
            normal = rotate(js[i].joint.axis, normal, x);
            goals[i] = setpoint;
            t.peak_rate_deg_s = t.peak_rate_deg_s.max(v);
            t.peak_accel_deg_s2 = t.peak_accel_deg_s2.max(a);
        }
        let c = dot(normal, sun).clamp(0., 1.);
        let target = if limited || commanded || singular {
            let mut n = zero;
            for i in (0..self.count).rev() {
                n = rotate(js[i].joint.axis, n, goals[i])
            }
            dot(n, sun)
        } else {
            ideal
        };
        let lag = target - c > 1e-6;
        limited &= ideal - target.max(0.) > 1e-6;

        Step {
            cosine: c,
            ideal_cosine: ideal,
            target_cosine: target,
            travel: limited && track,
            lag,
            singular: singular && track,
            commanded,
            ..t
        }
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<enclosure::Decline>();
    check::<InvalidDrive>();
};

#[cfg(test)]
mod tests {
    use super::*;
    const X: V = [1., 0., 0.];
    const Y: V = [0., 1., 0.];
    const Z: V = [0., 0., 1.];
    fn axis(axis: V) -> Axis {
        Axis {
            joint: Joint {
                axis,
                travel: Travel {
                    min_deg: -540.,
                    max_deg: 540.,
                },
                max_rate_deg_s: 2.,
                max_accel_deg_s2: 1.,
            },
            ..Default::default()
        }
    }
    #[test]
    fn triangular_coasting_and_reversing_moves() {
        let mut j = axis(Z);
        // Unit acceleration over one second, then symmetric braking.
        let a = j.execute(Some(1.), 2.);
        assert_eq!(
            (
                a.midpoint_deg,
                a.end.angle_deg,
                a.end.rate_deg_s,
                a.peak_rate_deg_s
            ),
            (0.5, 1., 0., 1.)
        );
        // Two seconds to speed, three seconds at speed, two to stop.
        let b = j.execute(Some(10.), 7.);
        assert_eq!(
            (
                b.midpoint_deg,
                b.end.angle_deg,
                b.end.rate_deg_s,
                b.peak_rate_deg_s
            ),
            (5., 10., 0., 2.)
        );
        j.state.rate_deg_s = 2.;
        let brake = j.execute(Some(2.), 2.);
        assert_eq!(brake, j.execute(None, 2.));
        assert_eq!(
            (
                brake.midpoint_deg,
                brake.end.angle_deg,
                brake.end.rate_deg_s
            ),
            (1.5, 2., 0.)
        );
        let reverse = j.execute(Some(-2.), 4.);
        assert_eq!((reverse.midpoint_deg, reverse.end.rate_deg_s), (2., -2.));
        assert_eq!(j.execute(Some(20.), 1.).end.angle_deg, 2.);
        assert_eq!(j.execute(Some(600.), 500.).end.angle_deg, 540.);
    }
    #[test]
    fn projected_sun_and_two_axis_branch_order() {
        let d = Drive::new(X, Mode::Track, &[axis(Z)]).unwrap();
        let ray = [0., 0.8, 0.6];
        let pose = d.pose(ray);
        assert_eq!(pose.targets_deg, [90., 0.]);
        assert_eq!(pose.ideal_cosine, 0.8);
        assert!((d.advance(None, ray, 100.).1.cosine - 0.8).abs() < 1e-12);
        let mut d = Drive::new(X, Mode::Track, &[axis(Z), axis(Y)]).unwrap();
        let p = d.pose(ray);
        assert_eq!(p.targets_deg[0], 90.);
        assert!((p.targets_deg[1] + 36.86989764584402).abs() < 1e-12);
        assert!(d.pose(Z).singular);
        d.joints[0].state.angle_deg = 90.;
        d.joints[1].state.angle_deg = -90.;
        assert_eq!(d.pose(X).targets_deg, [0., 0.]);
        d.joints[0].state.angle_deg = 359.;
        assert_eq!(d.pose(X).targets_deg, [360., 0.]);
    }
    #[test]
    fn nonfinite_initial_rate_does_not_hide_the_other_peak() {
        let mut outer = axis(Z);
        outer.state.rate_deg_s = f64::NAN;
        let inner = Axis {
            setting_deg: Some(20.),
            ..axis(Y)
        };
        let d = Drive::new(X, Mode::Commanded, &[outer, inner]).unwrap();
        assert_eq!(d.advance(None, X, 5.).1.peak_rate_deg_s, 2.);
    }
}
