use super::*;
use orbital_attitude_agility::{Caps as WheelCaps, Prepared};
use orbital_attitude_envelope::{Model, Motor, Projection};

use orbital_attitude_vehicle::{check_wheels, Error as HardwareError, Vehicle as Hardware};

/// Flat motors, rest endpoints, no disturbance or unloading.
#[derive(Clone, Copy, Debug)]
pub enum WheelPlan<'a> {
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
    triad: Option<Array>,
}
struct Array {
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
    check_wheels(wheels, usize::MAX).map_err(Error::Hardware)?;
    if let Some(i) = wheels.iter().position(|w| !w.curve.is_empty()) {
        return Err(Error::UnsupportedCurve(i));
    }
    Ok(())
}

impl Vehicle {
    pub fn new(caps: Caps, settle_s: f64, wheels: Option<WheelPlan<'_>>) -> Result<Self, Error> {
        if !caps.valid() || !settle_s.is_finite() || settle_s < 0. {
            return Err(Error::InvalidLimits);
        }
        let triad = wheels
            .map(
                |WheelPlan::BodyTriad {
                     hardware,
                     momentum_headroom,
                     torque_headroom,
                     total_inertial_nms,
                 }| {
                    let j = inertia(hardware.inertia_kg_m2.map(V))?;
                    let wheels: &[_; 3] =
                        hardware.wheels.try_into().map_err(|_| Error::WheelCount)?;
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
                    if caps.iter().any(|c| {
                        !c.plus.is_finite() || c.plus <= 0. || !c.motor.is_finite() || c.motor <= 0.
                    }) {
                        return Err(Error::InvalidLimits);
                    }
                    if let Some(i) = wheels
                        .iter()
                        .zip([X, Y, Z])
                        .position(|(w, axis)| w.axis_body != axis)
                    {
                        return Err(Error::Hardware(HardwareError::Axis(i)));
                    }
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
                    let links = std::array::from_fn(|i| vec![(i, motor.0[i])]);
                    Ok(Array {
                        j,
                        caps,
                        projections,
                        motors,
                        links,
                        total: total_inertial_nms,
                    })
                },
            )
            .transpose()?;
        Ok(Self {
            caps,
            settle_s,
            triad,
        })
    }
    pub(crate) fn with_wheels<T>(
        &self,
        f: impl FnOnce(Wheels) -> Result<T, Error>,
    ) -> Result<T, Error> {
        let Some(w) = &self.triad else {
            return f(Wheels::Declared);
        };
        if w.total == V::ZERO {
            return f(Wheels::Directional(
                Prepared::new(&w.caps, &w.j, &[], &[]).map_err(|_| Error::InvalidLimits)?,
            ));
        }
        let model = Model {
            inertia: w.j,
            projections: &w.projections,
            minimax: None,
            motors: &w.motors,
            by_wheel: &w.links,
            radius: 0.,
        };
        f(Wheels::Stored(&model, w.total))
    }
}

pub fn direct(
    vehicle: &Vehicle,
    a: Endpoint,
    b: Endpoint,
    hold: Hold,
) -> Result<Transition, Error> {
    let mut bound = Bound {
        brake: vehicle.caps.accel,
        ramp: vehicle.caps.accel,
        slew: vehicle.caps,
        settle_s: vehicle.settle_s,
    };
    let mut momentum = None;
    let mut evidence = Evidence::Declared;
    if let Some(w) = &vehicle.triad {
        if a.rate_inertial_deg_s != V::ZERO || b.rate_inertial_deg_s != V::ZERO {
            return Err(Error::EndpointRateWithWheels);
        }
        let check = |q: Q| {
            let h = rotate(q.conjugate(), w.total);
            if (0..3).any(|i| h.0[i].abs() > w.projections[i].limit + 1e-12) {
                return Err(Error::Capacity);
            }
            Ok(Axial::Triad(h.0))
        };
        momentum = Some(Momentum {
            total_inertial_nms: w.total,
            initial_wheels_nms: check(a.attitude)?,
            final_wheels_nms: check(b.attitude)?,
        });
        let (q, r, _, _) = geometry(a, b, bound)?;
        (bound.slew, evidence) = vehicle.with_wheels(|model| {
            search::size(&[Arc::new(q, r)], vehicle.caps, &model)?.remove(0)
        })?;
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
