use super::{
    config::{cross, dot},
    *,
};
use TickError as E;

/// Reusable scratch. Contents are unspecified after an error.
#[derive(Clone, Copy, Debug, Default)]
pub struct Staged {
    requested: f64,
    limited: f64,
    clips: Clips,
    trace: Option<Envelope>,
}

fn add(a: Vector, b: Vector) -> Vector {
    [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
}
fn sub(a: Vector, b: Vector) -> Vector {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}
fn mul(a: Vector, k: f64) -> Vector {
    a.map(|x| x * k)
}
fn rotate([w, x, y, z]: Quaternion, a: Vector) -> Vector {
    let u = [x, y, z];
    let c = cross(u, a);
    add(a, mul(add(mul(c, w), cross(u, c)), 2.))
}
fn finite(a: Vector) -> bool {
    a.into_iter().all(f64::is_finite)
}

fn tracking(inv: Quaternion, w: Vector, r: &Reference) -> Result<(TrackingError, Vector), E> {
    let [a, b, c, d] = inv;
    let [s, x, y, z] = r.attitude;
    // Products of validated unit quaternions are bounded. At exactly pi
    // the first nonzero vector component breaks the sign tie.
    let q = [
        a * s - b * x - c * y - d * z,
        a * x + b * s + c * z - d * y,
        a * y - b * z + c * s + d * x,
        a * z + b * y - c * x + d * s,
    ];
    let sign = q.into_iter().find(|&v| v != 0.).unwrap_or(1.).signum();
    let wr = rotate(inv, r.rate);
    let delta_rate = sub(w, wr);
    if !finite(delta_rate) {
        return Err(E::TrackingRate);
    }
    Ok((
        TrackingError {
            vector: mul([q[1], q[2], q[3]], sign),
            abs_scalar: q[0].abs(),
            half_turn: q[0] == 0.,
            negated: sign < 0.,
            delta_rate,
        },
        wr,
    ))
}

impl Prepared<'_> {
    /// Evaluate once. Only a successful positive hold replaces the held command.
    /// Even terminal calls require one scratch slot per configured wheel.
    pub fn evaluate(self, stage: &mut [Staged]) -> Result<Observation, E> {
        let spec = self.config.spec();
        if stage.len() != spec.wheels.len() {
            return Err(E::StageLength);
        }
        let stored = self.stored;
        // Sums and products here and in the law have no saturating operations.
        // Any nonfinite component propagates to the corresponding result.
        if !finite(stored) {
            return Err(E::StoredMomentum);
        }
        let mut obs = Observation {
            tracking: None,
            stored_nms: stored,
            status: self.status(),
        };
        let dt = self.interval.hold_s;
        let mut command = [0.; 3];
        if let Demand::Track(r) = self.demand {
            let [s, x, y, z] = self.estimate.attitude;
            let inv = [s, -x, -y, -z];
            let w = self.estimate.body_rate;
            let (error, wr) = tracking(inv, w, r)?;
            obs.tracking = Some(error);
            if dt == 0. {
                return Ok(obs);
            }
            let g = spec.gains.ok_or(E::TrackingUnsupported)?;
            let accel = sub(rotate(inv, r.acceleration), cross(w, wr));
            let pd = sub(
                mul(error.vector, 2. * g.omega_n * g.omega_n),
                mul(error.delta_rate, 2. * g.omega_n * g.zeta),
            );
            let inertia = |v| spec.inertia_kg_m2.map(|row| dot(row, v));
            command = add(inertia(add(accel, pd)), cross(w, add(inertia(w), stored)));
            if !finite(command) {
                return Err(E::Command);
            }
        } else if dt == 0. {
            return Ok(obs);
        }

        let mut reaction = [0.; 3];
        // prepare checked all demand, feedback and output lengths against wheels.
        for (i, ((wheel, slot), &h)) in spec
            .wheels
            .iter()
            .zip(stage.iter_mut())
            .zip(self.feedback)
            .enumerate()
        {
            let requested = match self.demand {
                Demand::Track(_) => -dot(wheel.allocation, command),
                Demand::OpenLoop(u) => {
                    let &torque = u.get(i).ok_or(E::DemandLength)?;
                    command = sub(command, mul(wheel.axis, torque));
                    torque
                }
            };
            if !requested.is_finite() {
                return Err(E::Request(i));
            }
            *slot = wheel.limit(h, requested, dt, i)?;
            reaction = sub(reaction, mul(wheel.axis, slot.limited));
        }
        if !finite(command) {
            return Err(E::OpenLoopCommand);
        }
        if !finite(reaction) {
            return Err(E::Reaction);
        }
        if let Some(held) = self.into_command_storage() {
            *held.command_nm = command;
            *held.predicted_reaction_nm = reaction;
            for (((request, limited), clips), s) in held
                .requested_nm
                .iter_mut()
                .zip(held.limited_nm)
                .zip(held.clips)
                .zip(stage.iter())
            {
                *request = s.requested;
                *limited = s.limited;
                *clips = s.clips;
            }
            if let Some(trace) = held.trace {
                for (entry, s) in trace.iter_mut().zip(stage) {
                    *entry = s.trace
                }
            }
        }
        Ok(obs)
    }
}

// Setup orders the rating bounds. The momentum numerators straddle
// zero and the divisor is strictly positive. Preserve the input on ties,
// including signed zero, without a dynamic clamp assertion.
fn constrain(x: f64, low: f64, high: f64) -> f64 {
    if x < low {
        low
    } else if x > high {
        high
    } else {
        x
    }
}

impl Wheel<'_> {
    fn limit(&self, h: f64, requested: f64, dt: f64, index: usize) -> Result<Staged, E> {
        let cap = self.capacity_nms;
        let (lo, hi) = (-cap - h, cap - h);
        // Unlike quotient overflow, an overflowing numerator can hide a
        // restrictive finite bound after division by a long hold.
        if !lo.is_finite() || !hi.is_finite() {
            return Err(E::MomentumRange(index));
        }
        let mut u = constrain(requested, -self.rated_nm, self.rated_nm);
        let rating = u != requested;
        let mut trace = None;
        let mut envelope = false;
        if let [_, _, ..] = self.curve {
            // Even a product overflowing before braking exceeds cap + |h|
            // (checked above), so positive infinity saturates correctly.
            let reach = (h * u.signum() + u.abs() * dt).min(cap);
            if reach > 0. {
                let speed = reach / self.rotor_kg_m2;
                if !speed.is_finite() {
                    return Err(E::EnvelopeSpeed(index));
                }
                // Validated curves have at least two strictly increasing points.
                // Within a segment the ratio is <= 1. Beyond the last point,
                // coverage bounds speed by ~3 times last even with subnormal
                // rounding, and the gap is at least one representable step.
                let i = self.curve.partition_point(|&(x, _)| x < speed);
                let start = i.saturating_sub(1).min(self.curve.len() - 2);
                let &[(x, a), (y, b)] = self
                    .curve
                    .get(start..)
                    .and_then(|tail| tail.first_chunk::<2>())
                    .ok_or(E::EnvelopeSpeed(index))?;
                let bound = a + (b - a) * ((speed - x) / (y - x)).clamp(0., 1.);
                trace = Some(Envelope {
                    reach_rad_s: speed,
                    bound_nm: bound,
                });
                if u.abs() > bound {
                    u = bound.copysign(u);
                    envelope = true;
                }
            }
        }
        // |h| <= cap and dt > 0 guarantee ordered bounds straddling zero.
        // Infinite quotients cannot constrain a finite rated torque.
        let limited = constrain(u, lo / dt, hi / dt);
        Ok(Staged {
            requested,
            limited,
            clips: Clips {
                rating,
                envelope,
                momentum: limited != u,
            },
            trace,
        })
    }
}
