//! Fixed pseudoinverse preparation. The low-level fan API remains independent.
use super::{Caps, Error, Prepared, Vector3};
use orbital_attitude_vehicle::{check_allocation, check_wheels, physical, Allocation, Vehicle};

/// Constant axial null bias in N m s and fractions reserved for other demands.
/// The caller derives the bias for the supplied allocation and initial state.
#[derive(Clone, Copy, Debug)]
pub struct Policy<'a> {
    pub bias_nms: &'a [f64],
    pub momentum_headroom: f64,
    pub torque_headroom: f64,
}
impl Policy<'_> {
    /// Shared timing admission for fixed flat motors, with no disturbance.
    /// Leave a strictly positive margin on each side even at zero total momentum.
    pub fn validate(self, vehicle: Vehicle<'_>, allocation: Allocation<'_>) -> Result<(), Error> {
        let wheels = vehicle.wheels;
        if wheels.len() != self.bias_nms.len() {
            return Err(Error::LengthMismatch);
        }
        if wheels.len() < 3
            || !physical(vehicle.inertia_kg_m2)
            || check_wheels(wheels, 0).is_err()
            || check_allocation(wheels, allocation).is_err()
            || !(0. ..1.).contains(&self.momentum_headroom)
            || !(0. ..1.).contains(&self.torque_headroom)
            || wheels.iter().zip(self.bias_nms).any(|(w, b)| {
                !b.is_finite()
                    || b.abs() >= w.capacity_nms * (1. - self.momentum_headroom)
                    || w.rated_nm * (1. - self.torque_headroom) <= 0.
            })
        {
            return Err(Error::InvalidModel);
        }
        Ok(())
    }
}

/// One slot per rotor in each slice. Contents are unspecified on failure.
pub struct Buffers<'a> {
    pub caps: &'a mut [Caps],
    pub rows: &'a mut [Vector3],
}

/// Prepare a single directional leaf in caller storage. No input borrows
/// survive the call. Each transformed row is J times the allocation row.
pub fn prepare_into<'a>(
    vehicle: Vehicle<'_>,
    allocation: Allocation<'_>,
    policy: Policy<'_>,
    buffers: Buffers<'a>,
) -> Result<Prepared<'a>, Error> {
    let n = vehicle.wheels.len();
    if buffers.caps.len() != n || buffers.rows.len() != n {
        return Err(Error::LengthMismatch);
    }
    policy.validate(vehicle, allocation)?;
    let d = 180. / core::f64::consts::PI;
    for (i, w) in vehicle.wheels.iter().enumerate() {
        let limit = w.capacity_nms * (1. - policy.momentum_headroom);
        let b = policy.bias_nms[i];
        buffers.caps[i] = Caps {
            plus: d * (limit + b),
            minus: d * (limit - b),
            motor: d * w.rated_nm * (1. - policy.torque_headroom),
        };
        buffers.rows[i] = Vector3(
            vehicle
                .inertia_kg_m2
                .map(|r| Vector3(r).dot(allocation.rows_body[i])),
        );
    }
    Prepared::new(buffers.caps, buffers.rows, &[], &[])
}

#[cfg(test)]
mod tests {
    use super::*;
    use orbital_attitude_vehicle::Wheel;
    #[test]
    fn caller_storage_sets_the_bound_and_bias_sets_the_direction() {
        const N: usize = 66;
        let x = Vector3([1., 0., 0.]);
        let mut axes = [x; N];
        axes[64] = Vector3([0., 1., 0.]);
        axes[65] = Vector3([0., 0., 1.]);
        let wheels = axes.map(|axis_body| Wheel {
            axis_body,
            capacity_nms: 2.,
            rated_nm: 1.,
            rotor_kg_m2: 0.,
            curve: &[],
        });
        let hardware = Vehicle {
            inertia_kg_m2: [[2., 0.125, 0.], [0.125, 3., 0.], [0., 0., 4.]],
            wheels: &wheels,
        };
        axes[..64].fill(x.scale(1. / 64.));
        let allocation = Allocation { rows_body: &axes };
        let mut bias = [0.; N];
        bias[0] = 0.25;
        bias[1] = -0.25;
        let policy = Policy {
            bias_nms: &bias,
            momentum_headroom: 0.25,
            torque_headroom: 0.5,
        };
        let mut rows = [Vector3::ZERO; N];
        let mut caps = [Caps {
            plus: 0.,
            minus: 0.,
            motor: 0.,
        }; N];
        assert!(matches!(
            prepare_into(
                hardware,
                allocation,
                policy,
                Buffers {
                    caps: &mut caps[..64],
                    rows: &mut rows
                }
            ),
            Err(Error::LengthMismatch)
        ));
        let prepared = prepare_into(
            hardware,
            allocation,
            policy,
            Buffers {
                caps: &mut caps,
                rows: &mut rows,
            },
        )
        .unwrap();
        let d = 180. / core::f64::consts::PI;
        assert_eq!(prepared.rows[0], Vector3([2. / 64., 0.125 / 64., 0.]));
        assert_eq!(prepared.caps[0].plus, d * 1.75);
        assert_eq!(prepared.caps[0].minus, d * 1.25);
        assert_eq!(prepared.caps[0].motor, d * 0.5);
        for th in [-0.1, 1., f64::NAN] {
            assert_eq!(
                Policy {
                    torque_headroom: th,
                    ..policy
                }
                .validate(hardware, allocation),
                Err(Error::InvalidModel)
            );
        }
    }
}
