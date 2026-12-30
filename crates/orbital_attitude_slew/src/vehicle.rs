use super::*;
use orbital_attitude_agility::{prepare_into, Buffers, Caps as WheelCaps, Policy, Prepared};
use orbital_attitude_envelope::{Model, Motor, Projection, Tables};

use orbital_attitude_vehicle::{
    check_allocation, check_wheels, Allocation, Error as HardwareError, Vehicle as Hardware,
};

/// Flat motors, rest endpoints, no disturbance or unloading.
#[derive(Clone, Copy, Debug)]
pub enum WheelPlan<'a> {
    /// Fixed pseudoinverse and initial axial momenta in hardware order.
    /// Each call binds the same body state to its departure attitude.
    Array {
        hardware: Hardware<'a>,
        allocation: Allocation<'a>,
        momentum_headroom: f64,
        torque_headroom: f64,
        initial_wheels_nms: &'a [f64],
    },
    /// Body +X, +Y, +Z in order. Direct components preserve signed zeros.
    BodyTriad {
        hardware: Hardware<'a>,
        momentum_headroom: f64,
        torque_headroom: f64,
        total_inertial_nms: V,
    },
}

/// Axial wheel momenta in N m s, in the supplied hardware order.
#[derive(Clone, Debug, PartialEq)]
pub enum Axial {
    Triad([f64; 3]),
    Array(Box<[f64]>),
}
impl Axial {
    pub fn as_slice(&self) -> &[f64] {
        match self {
            Self::Triad(h) => h,
            Self::Array(h) => h,
        }
    }
}

#[derive(Clone, Debug)]
pub struct Momentum {
    pub total_inertial_nms: V,
    pub initial_wheels_nms: Axial,
    pub final_wheels_nms: Axial,
}
pub struct Vehicle {
    pub(crate) caps: Caps,
    pub(crate) settle_s: f64,
    wheels: System,
}
// Keep the fixed triad inline. Boxing it would add a heap allocation
// to every construction of the original planner.
#[allow(clippy::large_enum_variant)]
enum System {
    Declared,
    Triad(Triad),
    Directional {
        caps: Vec<WheelCaps>,
        rows: Vec<V>,
        bias: Box<[f64]>,
    },
    Stored {
        tables: Tables,
        body: V,
        initial: Box<[f64]>,
    },
}
struct Triad {
    j: [V; 3],
    caps: [WheelCaps; 3],
    projections: [Projection; 3],
    motors: [Motor<'static>; 3],
    links: [Vec<(usize, f64)>; 3],
    total: V,
}
fn inertia([x, y, z]: [V; 3]) -> Result<[V; 3], Error> {
    let [a, u, v] = x.0;
    let [s, b, w] = y.0;
    let [t, r, c] = z.0;
    let scale = a.max(b).max(c);
    if ![x, y, z].iter().flat_map(|v| v.0).all(|x| x.is_finite())
        || scale <= 0.
        || (u - s).abs().max((v - t).abs()).max((w - r).abs()) > 1e-12 * scale
    {
        return Err(Error::Inertia);
    }
    let (d, e, f) = ((u + s) / 2., (v + t) / 2., (w + r) / 2.);
    let j = [V([a, d, e]), V([d, b, f]), V([e, f, c])];
    let [x, y, z] = j.map(|v| v.scale(1. / scale));
    let [a, d, e] = x.0;
    let [_, b, f] = y.0;
    let c = z.0[2];
    if !(a > 0. && a * b > d * d && x.dot(y.cross(z)) > 0.) {
        return Err(Error::Inertia);
    }
    let half = (a + b + c) / 2.;
    let (p, q, r) = (half - a, half - b, half - c);
    let det = V([p, -d, -e]).dot(V([-d, q, -f]).cross(V([-e, -f, r])));
    if [p, q, r, p * q - d * d, p * r - e * e, q * r - f * f, det]
        .iter()
        .any(|&v| v < -1e-12)
    {
        return Err(Error::Inertia);
    }
    Ok(j)
}

fn flat(wheels: &[orbital_attitude_vehicle::Wheel<'_>]) -> Result<(), Error> {
    if let Some(i) = wheels.iter().position(|w| !w.curve.is_empty()) {
        return Err(Error::UnsupportedCurve(i));
    }
    Ok(())
}
impl System {
    fn triad(
        hardware: Hardware<'_>,
        momentum_headroom: f64,
        torque_headroom: f64,
        total_inertial_nms: V,
    ) -> Result<Self, Error> {
        let j = inertia(hardware.inertia_kg_m2.map(V))?;
        let wheels: &[_; 3] = hardware.wheels.try_into().map_err(|_| Error::WheelCount)?;
        let capacity_nms = V(wheels.map(|w| w.capacity_nms));
        let motor_nm = V(wheels.map(|w| w.rated_nm));
        if !(0. ..1.).contains(&momentum_headroom)
            || !(0. ..1.).contains(&torque_headroom)
            || !norm(total_inertial_nms).is_finite()
        {
            return Err(Error::InvalidLimits);
        }
        let h = capacity_nms.scale(1. - momentum_headroom);
        let motor = motor_nm.scale(1. - torque_headroom);
        let deg = 180. / PI;
        let caps = std::array::from_fn(|i| WheelCaps {
            plus: deg * h.0[i],
            minus: deg * h.0[i],
            motor: deg * motor_nm.0[i] * (1. - torque_headroom),
        });
        if caps
            .iter()
            .any(|c| !c.plus.is_finite() || c.plus <= 0. || !c.motor.is_finite() || c.motor <= 0.)
        {
            return Err(Error::InvalidLimits);
        }
        if let Some(i) = wheels
            .iter()
            .zip([X, Y, Z])
            .position(|(w, axis)| w.axis_body != axis)
        {
            return Err(Error::Hardware(HardwareError::Axis(i)));
        }
        check_wheels(wheels, usize::MAX).map_err(Error::Hardware)?;
        flat(wheels)?;
        let projections = std::array::from_fn(|i| Projection {
            row: [X, Y, Z][i],
            bias: 0.,
            limit: h.0[i],
        });
        let motors = std::array::from_fn(|i| Motor {
            row: [X, Y, Z][i],
            norm: 1.,
            available: motor.0[i],
            label: ["motor_torque:1", "motor_torque:2", "motor_torque:3"][i],
        });
        // Zero total momentum uses only the directional caps.
        let links = if total_inertial_nms == V::ZERO {
            Default::default()
        } else {
            std::array::from_fn(|i| vec![(i, motor.0[i])])
        };
        Ok(Self::Triad(Triad {
            j,
            caps,
            projections,
            motors,
            links,
            total: total_inertial_nms,
        }))
    }

    fn array(
        mut hardware: Hardware<'_>,
        allocation: Allocation<'_>,
        momentum_headroom: f64,
        torque_headroom: f64,
        initial: &[f64],
    ) -> Result<Self, Error> {
        let wheels = hardware.wheels;
        let n = wheels.len();
        hardware.inertia_kg_m2 = inertia(hardware.inertia_kg_m2.map(V))?.map(|r| r.0);
        check_wheels(wheels, usize::MAX).map_err(Error::Hardware)?;
        if n < 3 {
            return Err(Error::WheelCount);
        }
        flat(wheels)?;
        check_allocation(wheels, allocation).map_err(Error::Hardware)?;
        if !(0. ..1.).contains(&momentum_headroom) || !(0. ..1.).contains(&torque_headroom) {
            return Err(Error::InvalidLimits);
        }
        if initial.len() != n {
            return Err(Error::WheelCount);
        }
        let mut body = V::ZERO;
        for (w, &h) in wheels.iter().zip(initial) {
            if !h.is_finite() {
                return Err(Error::Arithmetic);
            }
            if h.abs() > w.capacity_nms {
                return Err(Error::Capacity);
            }
            body = body + w.axis_body.scale(h);
        }
        if !norm(body).is_finite() {
            return Err(Error::Arithmetic);
        }
        // A square full-rank basis has no null component. For redundant
        // arrays retain the ground subtraction and addition order.
        let mut bias = vec![0.; n];
        if n > 3 {
            let delta = V::ZERO - body;
            for ((b, &h), row) in bias.iter_mut().zip(initial).zip(allocation.rows_body) {
                *b = h + row.dot(delta);
            }
        }
        for (i, &b) in bias.iter().enumerate() {
            let row = allocation.rows_body[i];
            let h = project(n, row, b, body);
            reconstruct(initial[i], h, b, row, body)?;
        }
        // Timing requires positive null margins even when stored momentum
        // would currently compensate an out-of-range bias.
        for (i, (w, &b)) in wheels.iter().zip(&bias).enumerate() {
            let limit = w.capacity_nms * (1. - momentum_headroom);
            if b.abs() >= limit {
                return Err(Error::NullBias(i));
            }
        }
        let policy = Policy {
            bias_nms: &bias,
            momentum_headroom,
            torque_headroom,
        };
        if body == V::ZERO {
            let mut caps = vec![
                WheelCaps {
                    plus: 0.,
                    minus: 0.,
                    motor: 0.
                };
                n
            ];
            let mut rows = vec![V::ZERO; n];
            prepare_into(
                hardware,
                allocation,
                policy,
                Buffers {
                    caps: &mut caps,
                    rows: &mut rows,
                },
            )
            .map_err(|_| Error::InvalidLimits)?;
            Ok(Self::Directional {
                caps,
                rows,
                bias: bias.into_boxed_slice(),
            })
        } else {
            let tables =
                Tables::prepare(hardware, allocation, policy).map_err(|_| Error::InvalidLimits)?;
            Ok(Self::Stored {
                tables,
                body,
                initial: initial.into(),
            })
        }
    }
}

fn project(n: usize, row: V, bias: f64, v: V) -> f64 {
    if v == V::ZERO {
        bias
    } else if n == 3 {
        row.dot(v)
    } else {
        bias + row.dot(v - V::ZERO)
    }
}

// Two normalized cross-product rotations (normalization, two crosses
// and scaled additions apiece), two three-term dots and the two bias
// additions. Allow 128 unit roundoffs at the scale of the operands,
// including amplification by the allocation row near the rank cutoff.
fn reconstruct(initial: f64, h: f64, bias: f64, row: V, body: V) -> Result<(), Error> {
    let tolerance = 64. * f64::EPSILON * (initial.abs() + bias.abs() + norm(row) * norm(body));
    if !h.is_finite() || !tolerance.is_finite() || (initial - h).abs() > tolerance {
        return Err(Error::Arithmetic);
    }
    Ok(())
}

impl Vehicle {
    pub fn new(caps: Caps, settle_s: f64, wheels: Option<WheelPlan<'_>>) -> Result<Self, Error> {
        if !caps.valid() || !settle_s.is_finite() || settle_s < 0. {
            return Err(Error::InvalidLimits);
        }
        let wheels = match wheels {
            None => System::Declared,
            Some(WheelPlan::BodyTriad {
                hardware,
                momentum_headroom,
                torque_headroom,
                total_inertial_nms,
            }) => System::triad(
                hardware,
                momentum_headroom,
                torque_headroom,
                total_inertial_nms,
            )?,
            Some(WheelPlan::Array {
                hardware,
                allocation,
                momentum_headroom,
                torque_headroom,
                initial_wheels_nms,
            }) => System::array(
                hardware,
                allocation,
                momentum_headroom,
                torque_headroom,
                initial_wheels_nms,
            )?,
        };
        Ok(Self {
            caps,
            settle_s,
            wheels,
        })
    }

    /// Resolve a stored motor binding to the zero-based limiting wheel.
    pub fn motor_wheel(&self, index: usize) -> Option<usize> {
        match &self.wheels {
            System::Triad(_) if index < 3 => Some(index),
            System::Stored { tables, .. } => tables.motor_wheel(index),
            _ => None,
        }
    }

    // Bind at departure once. Direct sizing and every candidate share
    // these same borrowed tables and the same inertial momentum.
    pub(crate) fn bind<T>(
        &self,
        a: Endpoint,
        b: Endpoint,
        f: impl FnOnce(Wheels, Option<Momentum>) -> Result<T, Error>,
    ) -> Result<T, Error> {
        if !matches!(self.wheels, System::Declared)
            && (a.rate_inertial_deg_s != V::ZERO || b.rate_inertial_deg_s != V::ZERO)
        {
            return Err(Error::EndpointRateWithWheels);
        }
        let directional = |caps, rows| {
            Prepared::new(caps, rows, &[], &[])
                .map(Wheels::Directional)
                .map_err(|_| Error::InvalidLimits)
        };
        match &self.wheels {
            System::Declared => f(Wheels::Declared, None),
            System::Triad(w) => {
                let check = |q: Q| {
                    let h = rotate(q.conjugate(), w.total);
                    if (0..3).any(|i| h.0[i].abs() > w.projections[i].limit + 1e-12) {
                        return Err(Error::Capacity);
                    }
                    Ok(Axial::Triad(h.0))
                };
                let m = Some(Momentum {
                    total_inertial_nms: w.total,
                    initial_wheels_nms: check(a.attitude)?,
                    final_wheels_nms: check(b.attitude)?,
                });
                if w.total == V::ZERO {
                    return f(directional(&w.caps, &w.j)?, m);
                }
                let model = Model {
                    inertia: w.j,
                    projections: &w.projections,
                    minimax: None,
                    motors: &w.motors,
                    by_wheel: &w.links,
                    radius: 0.,
                };
                f(Wheels::Stored(&model, w.total), m)
            }
            System::Directional { caps, rows, bias } => f(
                directional(caps, rows)?,
                Some(Momentum {
                    total_inertial_nms: V::ZERO,
                    initial_wheels_nms: Axial::Array(bias.clone()),
                    final_wheels_nms: Axial::Array(bias.clone()),
                }),
            ),
            System::Stored {
                body,
                tables,
                initial,
            } => {
                let total = rotate(a.attitude, *body);
                if !norm(total).is_finite() || total == V::ZERO {
                    return Err(Error::Arithmetic);
                }
                let check = |q: Q, start: bool| {
                    let v = rotate(q.conjugate(), total);
                    let mut values = Vec::with_capacity(initial.len());
                    for (i, p) in tables.projections().iter().enumerate() {
                        let h = project(initial.len(), p.row, p.bias, v);
                        if !h.is_finite() {
                            return Err(Error::Arithmetic);
                        }
                        if start {
                            reconstruct(initial[i], h, p.bias, p.row, *body)?;
                            if initial[i].abs() > p.limit + 1e-12 {
                                return Err(Error::Capacity);
                            }
                        }
                        if h.abs() > p.limit + 1e-12 {
                            return Err(Error::Capacity);
                        }
                        values.push(h);
                    }
                    Ok(Axial::Array(values.into_boxed_slice()))
                };
                let m = Some(Momentum {
                    total_inertial_nms: total,
                    initial_wheels_nms: check(a.attitude, true)?,
                    final_wheels_nms: check(b.attitude, false)?,
                });
                tables.with_model(|model| f(Wheels::Stored(model, total), m))
            }
        }
    }
}

pub fn direct(
    vehicle: &Vehicle,
    a: Endpoint,
    b: Endpoint,
    hold: Hold,
) -> Result<Transition, Error> {
    vehicle.bind(a, b, |w, m| direct_bound(vehicle, a, b, hold, &w, m))
}

pub(crate) fn direct_bound(
    vehicle: &Vehicle,
    a: Endpoint,
    b: Endpoint,
    hold: Hold,
    wheels: &Wheels,
    momentum: Option<Momentum>,
) -> Result<Transition, Error> {
    let mut bound = Bound {
        brake: vehicle.caps.accel,
        ramp: vehicle.caps.accel,
        slew: vehicle.caps,
        settle_s: vehicle.settle_s,
    };
    let mut evidence = Evidence::Declared;
    if momentum.is_some() {
        let (q, r, _, _) = geometry(a, b, bound)?;
        (bound.slew, evidence) =
            search::size(&[Arc::new(q, r)], vehicle.caps, wheels)?.remove(0)?;
    }
    if norm(a.rate_inertial_deg_s).max(norm(b.rate_inertial_deg_s)) > vehicle.caps.rate {
        return Err(Error::EndpointRate);
    }
    let mut t = emit(a, b, b.epoch_s - a.epoch_s, hold, bound)?;
    if t.phases.is_empty() {
        return Err(Error::InsufficientTime {
            required_s: t.required_s,
        });
    }
    // Reject clocks too coarse to represent the commanded rotation.
    if t.phases.iter().any(|p| {
        p.acceleration != V::ZERO
            && (p.end_s <= p.start_s || a.epoch_s + p.end_s <= a.epoch_s + p.start_s)
    }) {
        return Err(Error::Arithmetic);
    }
    t.direct_evidence = evidence;
    t.momentum = momentum;
    Ok(t)
}
