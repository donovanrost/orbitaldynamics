use super::*;
use orbital_foundation_rotation::{RadPerSec, RadPerSec2, Reference};

/// Spatial angular velocity in inertial axes (deg/s).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
#[repr(transparent)]
pub struct DegPerSec(V);

impl DegPerSec {
    pub const ZERO: Self = Self(V::ZERO);

    pub const fn new(value: V) -> Self {
        Self(value)
    }

    pub const fn vector(self) -> V {
        self.0
    }
}

/// Spatial angular acceleration in inertial axes (deg/s²).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
#[repr(transparent)]
pub struct DegPerSec2(V);

impl DegPerSec2 {
    pub const ZERO: Self = Self(V::ZERO);

    pub const fn new(value: V) -> Self {
        Self(value)
    }

    pub const fn vector(self) -> V {
        self.0
    }
}

/// Checked body-to-inertial attitude and spatial derivatives in degrees.
/// Use [Transition::reference_at] for a control reference in radians.
///
/// ```
/// # use orbital_foundation_rotation::Reference;
/// # fn check(mut r: Reference, d: orbital_attitude_slew::DegreeSample) {
/// r.rate_inertial_rad_s = orbital_foundation_rotation::RadPerSec::ZERO;
/// # }
/// ```
/// ```compile_fail
/// # use orbital_foundation_rotation::Reference;
/// # fn check(mut r: Reference, d: orbital_attitude_slew::DegreeSample) {
/// r.rate_inertial_rad_s = d.rate_inertial_deg_s;
/// # }
/// ```
/// ```
/// # use orbital_foundation_rotation::Reference;
/// # fn check(mut r: Reference, d: orbital_attitude_slew::DegreeSample) {
/// r.acceleration_inertial_rad_s2 = orbital_foundation_rotation::RadPerSec2::ZERO;
/// # }
/// ```
/// ```compile_fail
/// # use orbital_foundation_rotation::Reference;
/// # fn check(mut r: Reference, d: orbital_attitude_slew::DegreeSample) {
/// r.acceleration_inertial_rad_s2 = d.acceleration_inertial_deg_s2;
/// # }
/// ```
/// ```
/// # use orbital_foundation_rotation::Reference;
/// # fn check(mut r: Reference, d: orbital_attitude_slew::DegreeSample) {
/// let _: Reference = r;
/// # }
/// ```
/// ```compile_fail
/// # use orbital_foundation_rotation::Reference;
/// # fn check(mut r: Reference, d: orbital_attitude_slew::DegreeSample) {
/// let _: Reference = d;
/// # }
/// ```
/// ```
/// # use orbital_foundation_rotation::Reference;
/// # fn check(mut r: Reference, d: orbital_attitude_slew::DegreeSample) {
/// let _ = orbital_attitude_control::Demand::Track(&r);
/// # }
/// ```
/// ```compile_fail
/// # use orbital_foundation_rotation::Reference;
/// # fn check(mut r: Reference, d: orbital_attitude_slew::DegreeSample) {
/// let _ = orbital_attitude_control::Demand::Track(&d);
/// # }
/// ```
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct DegreeSample {
    pub attitude: Q,
    pub rate_inertial_deg_s: DegPerSec,
    pub acceleration_inertial_deg_s2: DegPerSec2,
}

#[derive(Clone, Copy, Debug)]
pub struct Endpoint {
    pub epoch_s: f64,
    pub attitude: Q,
    pub rate_inertial_deg_s: V,
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Hold {
    BeforeSlew,
    Terminal,
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Kind {
    Brake,
    Hold,
    Accelerate,
    Cruise,
    Decelerate,
    Settle,
    Ramp,
}
#[derive(Clone, Copy, Debug)]
pub struct Phase {
    pub kind: Kind,
    pub start_s: f64,
    pub end_s: f64,
    pub q: Q,
    pub rate: V,
    pub acceleration: V,
    pub correction_deg: f64,
    pub leg: Option<usize>,
}
#[derive(Clone, Debug)]
pub struct Transition {
    pub origin_s: f64,
    pub available_s: f64,
    pub required_s: f64,
    pub angle_deg: f64,
    pub peak_deg_s: f64,
    pub brake_s: f64,
    pub ramp_s: f64,
    pub slew_s: f64,
    pub residual_deg: f64,
    pub residual_deg_s: f64,
    pub phases: Vec<Phase>,
    pub momentum: Option<Momentum>,
    /// Sizing for the direct eigenaxis, retained even after repair.
    /// See Route.legs for the actual detour bindings.
    pub direct_evidence: Evidence,
    pub direct_caps: Caps,
}
impl Transition {
    /// Right-sided epoch lookup, clamped outside the command clock. Rates
    /// and acceleration are inertial, in degrees/s and degrees/s².
    pub fn at_epoch(&self, t: f64) -> Result<DegreeSample, Error> {
        if !t.is_finite() {
            return Err(Error::Arithmetic);
        }
        let p = self
            .phases
            .iter()
            .find(|p| p.end_s > p.start_s && t < self.origin_s + p.end_s)
            .or_else(|| self.phases.last())
            .ok_or(Error::Arithmetic)?;
        let dt = if t <= self.origin_s + p.start_s {
            0.
        } else if t >= self.origin_s + p.end_s {
            p.end_s - p.start_s
        } else {
            (t - self.origin_s - p.start_s).clamp(0., p.end_s - p.start_s)
        };
        let (q, w) = advance(normalized(p.q.quaternion()), p.rate, p.acceleration, dt)?;
        Ok(DegreeSample {
            attitude: q,
            rate_inertial_deg_s: DegPerSec::new(w),
            acceleration_inertial_deg_s2: DegPerSec2::new(p.acceleration),
        })
    }

    /// Sample once using [Self::at_epoch] and convert both inertial derivatives
    /// to radians for tracking. Preserve the sampled quaternion's sign.
    pub fn reference_at(&self, t: f64) -> Result<Reference, Error> {
        let sample = self.at_epoch(t)?;
        Ok(Reference {
            attitude: sample.attitude.quaternion(),
            rate_inertial_rad_s: RadPerSec::new(sample.rate_inertial_deg_s.vector().scale(RAD)),
            acceleration_inertial_rad_s2: RadPerSec2::new(
                sample.acceleration_inertial_deg_s2.vector().scale(RAD),
            ),
        })
    }

    pub fn pointing_at(&self, t: f64, body_axis: V) -> Result<V, Error> {
        Ok(rotate(self.at_epoch(t)?.attitude, unit(body_axis)?))
    }
}

// Let the sampler consume the attitude and rate without a temporary result.
#[inline]
fn advance(q: Q, w: V, a: V, t: f64) -> Result<(Q, V), Error> {
    let r = w.scale(t) + a.scale(t * t / 2.);
    if !norm(r).is_finite() {
        return Err(Error::Arithmetic);
    }
    Ok((product(increment(r), q), w + a.scale(t)))
}
pub(crate) fn times(n: f64, c: Caps) -> Result<(f64, f64, f64), Error> {
    let peak = c.rate.min((n * c.accel).sqrt());
    let tc = if peak == 0. {
        0.
    } else {
        0f64.max((n - peak * peak / c.accel) / peak)
    };
    let ta = peak / c.accel;
    if !c.valid()
        || !n.is_finite()
        || !(2. * ta + tc).is_finite()
        || (n > 0. && (peak == 0. || ta == 0.))
    {
        return Err(Error::Arithmetic);
    }
    Ok((peak, ta, tc))
}
/// Bound accelerations for brake and ramp, followed by the slew caps.
#[derive(Clone, Copy, Debug)]
pub struct Bound {
    pub brake: f64,
    pub ramp: f64,
    pub slew: Caps,
    pub settle_s: f64,
}

pub(crate) fn geometry(a: Endpoint, b: Endpoint, limits: Bound) -> Result<(Q, V, f64, f64), Error> {
    let w = a.rate_inertial_deg_s;
    let u = b.rate_inertial_deg_s;
    let brake = norm(w) / limits.brake;
    let ramp = norm(u) / limits.ramp;
    let left = w.scale(brake / 2.);
    let right = u.scale(-ramp / 2.);
    if !norm(left).is_finite() || !norm(right).is_finite() {
        return Err(Error::Arithmetic);
    }
    let stopped = product(increment(left), a.attitude);
    let before = product(increment(right), b.attitude);
    Ok((stopped, delta(stopped, before), brake, ramp))
}
/// Emit after endpoint and wheel limit binding. An overrun returns timing
/// with no phases so the ground caller can assemble its refusal evidence.
pub fn emit(
    a: Endpoint,
    b: Endpoint,
    gap: f64,
    hold: Hold,
    limits: Bound,
) -> Result<Transition, Error> {
    use Kind::*;
    let w0 = a.rate_inertial_deg_s;
    let w1 = b.rate_inertial_deg_s;
    let (s0, s1) = (norm(w0), norm(w1));
    if !gap.is_finite()
        || !limits.settle_s.is_finite()
        || limits.settle_s < 0.
        || !limits.brake.is_finite()
        || !limits.ramp.is_finite()
        || limits.brake <= 0.
        || limits.ramp <= 0.
    {
        return Err(Error::Arithmetic);
    }
    if hold == super::Hold::Terminal && s1 != 0. {
        return Err(Error::TerminalRate);
    }
    let (_, r, brake, ramp) = geometry(a, b, limits)?;
    let n = norm(r);
    let (peak, ta, tc) = times(n, limits.slew)?;
    let duration = brake + 2. * ta + tc + limits.settle_s + ramp;
    if !duration.is_finite() {
        return Err(Error::Arithmetic);
    }
    let mut out = Transition {
        origin_s: a.epoch_s,
        available_s: gap,
        required_s: duration,
        angle_deg: n,
        peak_deg_s: peak.max(s0.max(s1)),
        brake_s: brake,
        ramp_s: ramp,
        slew_s: 2. * ta + tc,
        residual_deg: 0.,
        residual_deg_s: 0.,
        phases: Vec::with_capacity(7),
        momentum: None,
        direct_evidence: Evidence::Declared,
        direct_caps: limits.slew,
    };
    if gap < duration {
        return Ok(out);
    }
    let z = V::ZERO;
    let k = if n > 0. { r.scale(1. / n) } else { z };
    let mut commands = [
        (
            Brake,
            brake,
            if s0 > 0. {
                w0.scale(-limits.brake / s0)
            } else {
                z
            },
        ),
        (Hold, gap - duration, z),
        (Accelerate, ta, k.scale(limits.slew.accel)),
        (Cruise, tc, z),
        (Decelerate, ta, k.scale(-limits.slew.accel)),
        (Settle, limits.settle_s, z),
        (
            Ramp,
            ramp,
            if s1 > 0. {
                w1.scale(limits.ramp / s1)
            } else {
                z
            },
        ),
    ];
    if hold == super::Hold::Terminal {
        commands[1..].rotate_left(1)
    }
    let (mut t, mut q, mut w) = (0., a.attitude, w0);
    for (kind, d, acceleration) in commands {
        if !(t + d).is_finite() {
            return Err(Error::Arithmetic);
        }
        let mut correction_deg = 0.;
        if kind == Hold && hold == super::Hold::Terminal && norm(w) == 0. {
            let e = norm(delta(q, b.attitude));
            if e > 0. && e <= 1e-12 {
                q = b.attitude;
                correction_deg = e
            }
        }
        out.phases.push(Phase {
            kind,
            start_s: t,
            end_s: t + d,
            q,
            rate: w,
            acceleration,
            correction_deg,
            leg: None,
        });
        (q, w) = advance(q, w, acceleration, d)?;
        if matches!(kind, Brake | Decelerate) {
            w = z
        }
        t += d;
    }
    out.residual_deg = norm(delta(q, b.attitude));
    out.residual_deg_s = norm(w - w1);
    Ok(out)
}
