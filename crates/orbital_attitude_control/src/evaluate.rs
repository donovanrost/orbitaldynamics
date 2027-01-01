use super::*;
use TickError as E;

/// Reusable scratch. Contents are unspecified after an error.
#[derive(Clone, Copy, Debug, Default)]
pub struct Staged {
    requested: f64,
    limited: f64,
    clips: Clips,
    trace: Option<Envelope>,
}

// The estimate was checked in prepare and is still immutably borrowed.
fn rotate(Quaternion([w, x, y, z]): Quaternion, v: Vector3) -> Vector3 {
    v + Vector3([x, y, z]).rotation_term(w, v)
}
fn finite(a: Vector3) -> bool {
    a.0.into_iter().all(f64::is_finite)
}

// Let evaluate consume the error and rotated rate without copying the pair.
#[inline]
fn tracking(inv: Quaternion, w: Vector3, r: &Reference) -> Result<(TrackingError, Vector3), E> {
    // At exactly pi the first nonzero vector component breaks the sign tie.
    let q = inv.product(r.attitude);
    let sign = if q.leading_negative() { -1. } else { 1. };
    let [scalar, x, y, z] = q.0;
    let wr = rotate(inv, r.rate_inertial_rad_s.vector());
    let delta_rate = w - wr;
    if !finite(delta_rate) {
        return Err(E::TrackingRate);
    }
    Ok((
        TrackingError {
            vector: Vector3([x, y, z]).scale(sign),
            abs_scalar: scalar.abs(),
            half_turn: scalar == 0.,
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
        let law = match self.demand {
            Demand::Track(r) => Law::Track(self.estimate, r),
            Demand::OpenLoop(u) => Law::OpenLoop(u),
        };
        self.sample.evaluate(law, self.stored, stage)
    }
}

enum Law<'a> {
    Track(&'a Estimate, &'a Reference),
    OpenLoop(&'a [f64]),
}

impl Preflight<'_> {
    /// Apply raw rotor torques (N m) to the supplied wheel momentum. Use
    /// true momentum for physical actuation, measured momentum for prediction.
    /// A zero hold validates the request but preserves all held outputs.
    #[inline]
    pub fn apply(self, request_nm: &[f64], stage: &mut [Staged]) -> Result<Observation, TickError> {
        let stored = self.check(Demand::OpenLoop(request_nm))?;
        self.evaluate(Law::OpenLoop(request_nm), stored, stage)
    }

    fn evaluate(
        self,
        law: Law<'_>,
        stored: Vector3,
        stage: &mut [Staged],
    ) -> Result<Observation, E> {
        let spec = self.config.spec();
        if stage.len() != spec.vehicle.wheels.len() {
            return Err(E::StageLength);
        }

        // Sums and products here and in the law have no saturating operations.
        // Any nonfinite component propagates to the corresponding result.
        if !finite(stored) {
            return Err(E::StoredMomentum);
        }
        let mut obs = Observation {
            tracking: None,
            stored_nms: stored,
            status: if self.interval.hold_s == 0. {
                Status::Terminal
            } else {
                Status::Commanded {
                    hold_s: self.interval.hold_s,
                }
            },
        };
        let dt = self.interval.hold_s;
        let mut command = Vector3::ZERO;
        if let Law::Track(estimate, r) = law {
            let inv = estimate.attitude.conjugate();
            let w = estimate.body_rate;
            let (error, wr) = tracking(inv, w, r)?;
            obs.tracking = Some(error);
            if dt == 0. {
                return Ok(obs);
            }
            let g = spec.gains.ok_or(E::TrackingUnsupported)?;
            let accel = rotate(inv, r.acceleration_inertial_rad_s2.vector()) - w.cross(wr);
            let pd = error.vector.scale(2. * g.omega_n * g.omega_n)
                - error.delta_rate.scale(2. * g.omega_n * g.zeta);
            let inertia = |v| Vector3(spec.vehicle.inertia_kg_m2.map(|row| Vector3(row).dot(v)));
            command = inertia(accel + pd) + w.cross(inertia(w) + stored);
            if !finite(command) {
                return Err(E::Command);
            }
        } else if dt == 0. {
            return Ok(obs);
        }

        let mut reaction = Vector3::ZERO;
        // prepare checked all demand, feedback and output lengths against wheels.
        for (i, (((wheel, row), slot), &h)) in spec
            .vehicle
            .wheels
            .iter()
            .zip(spec.allocation.rows_body)
            .zip(stage.iter_mut())
            .zip(self.feedback)
            .enumerate()
        {
            let requested = match law {
                Law::Track(..) => -row.dot(command),
                Law::OpenLoop(u) => {
                    let &torque = u.get(i).ok_or(E::DemandLength)?;
                    command = command - wheel.axis_body.scale(torque);
                    torque
                }
            };
            if !requested.is_finite() {
                return Err(E::Request(i));
            }
            *slot = limit(wheel, h, requested, dt, i)?;
            reaction = reaction - wheel.axis_body.scale(slot.limited);
        }
        if !finite(command) {
            return Err(E::OpenLoopCommand);
        }
        if !finite(reaction) {
            return Err(E::Reaction);
        }
        // Both laws return on zero hold above, before publishing any staged values.
        {
            let held = self.held;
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

// Keep the staged result in the wheel loop.
#[inline]
fn limit(wheel: &Wheel<'_>, h: f64, requested: f64, dt: f64, index: usize) -> Result<Staged, E> {
    let cap = wheel.capacity_nms;
    let (lo, hi) = (-cap - h, cap - h);
    // Unlike quotient overflow, an overflowing numerator can hide a
    // restrictive finite bound after division by a long hold.
    if !lo.is_finite() || !hi.is_finite() {
        return Err(E::MomentumRange(index));
    }
    let mut u = constrain(requested, -wheel.rated_nm, wheel.rated_nm);
    let rating = u != requested;
    let mut trace = None;
    let mut envelope = false;
    if let [_, _, ..] = wheel.curve {
        // Even a product overflowing before braking exceeds cap + |h|
        // (checked above), so positive infinity saturates correctly.
        let reach = (h * u.signum() + u.abs() * dt).min(cap);
        if reach > 0. {
            let speed = reach / wheel.rotor_kg_m2;
            if !speed.is_finite() {
                return Err(E::EnvelopeSpeed(index));
            }
            // Validated curves have at least two strictly increasing points.
            // Within a segment the ratio is <= 1. Beyond the last point,
            // coverage bounds speed by ~3 times last even with subnormal
            // rounding, and the gap is at least one representable step.
            let i = wheel.curve.partition_point(|&(x, _)| x < speed);
            let start = i.saturating_sub(1).min(wheel.curve.len() - 2);
            let &[(x, a), (y, b)] = wheel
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
