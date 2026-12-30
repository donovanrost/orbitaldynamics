use super::{Failure, Model, Motor, Projection, V};
use orbital_attitude_agility::Policy;
use orbital_attitude_vehicle::{Allocation, Vehicle};

struct Drive {
    wheel: usize,
    norm: f64,
    available: f64,
    label: String,
}

/// Owned projections and flat motor limits for a fixed allocation, without
/// disturbance. Projection and margin indices always follow hardware order.
pub struct Tables {
    inertia: [V; 3],
    projections: Vec<Projection>,
    drives: Vec<Drive>,
    links: Vec<Vec<(usize, f64)>>,
}
impl Tables {
    /// Sort finite motor rows lexicographically using total order (−0 before +0).
    /// Identical rows share the tightest drive, breaking ties by wheel index.
    /// Each rotor still has its own torque margin.
    pub fn prepare(
        vehicle: Vehicle<'_>,
        allocation: Allocation<'_>,
        policy: Policy<'_>,
    ) -> Result<Self, Failure> {
        policy
            .validate(vehicle, allocation)
            .map_err(|_| Failure::InvalidModel)?;
        let n = vehicle.wheels.len();
        let projections: Vec<_> = vehicle
            .wheels
            .iter()
            .enumerate()
            .map(|(i, w)| Projection {
                row: allocation.rows_body[i],
                bias: policy.bias_nms[i],
                limit: w.capacity_nms * (1. - policy.momentum_headroom),
            })
            .collect();
        let available = |i: usize| vehicle.wheels[i].rated_nm * (1. - policy.torque_headroom);
        let mut order: Vec<_> = (0..n).collect();
        let cmp = |i: usize, j: usize| {
            let [a, b, c] = projections[i].row.0;
            let [x, y, z] = projections[j].row.0;
            a.total_cmp(&x)
                .then_with(|| b.total_cmp(&y))
                .then_with(|| c.total_cmp(&z))
        };
        order.sort_unstable_by(|&i, &j| {
            cmp(i, j)
                .then_with(|| available(i).total_cmp(&available(j)))
                .then(i.cmp(&j))
        });
        let mut drives = Vec::with_capacity(n);
        let mut links = vec![Vec::new(); n];
        for group in order.chunk_by(|&i, &j| cmp(i, j).is_eq()) {
            let wheel = group[0];
            let row = projections[wheel].row;
            for &i in group {
                links[i] = vec![(drives.len(), available(i))];
            }
            drives.push(Drive {
                wheel,
                norm: row.dot(row).sqrt(),
                available: available(wheel),
                label: format!("motor_torque:{}", wheel + 1),
            });
        }
        Ok(Self {
            inertia: vehicle.inertia_kg_m2.map(V),
            projections,
            drives,
            links,
        })
    }
    /// Resolve a motor binding to its zero-based limiting hardware index.
    pub fn motor_wheel(&self, index: usize) -> Option<usize> {
        self.drives.get(index).map(|m| m.wheel)
    }
    pub fn projections(&self) -> &[Projection] {
        &self.projections
    }
    /// Borrow labels once for a whole set of phase and detour evaluations.
    pub fn with_model<T>(&self, f: impl FnOnce(&Model<'_>) -> T) -> T {
        let motors: Vec<_> = self
            .drives
            .iter()
            .map(|d| Motor {
                row: self.projections[d.wheel].row,
                norm: d.norm,
                available: d.available,
                label: &d.label,
            })
            .collect();
        f(&Model {
            inertia: self.inertia,
            projections: &self.projections,
            minimax: None,
            motors: &motors,
            by_wheel: &self.links,
            radius: 0.,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use orbital_attitude_vehicle::Wheel;

    #[test]
    fn coaxial_limits_keep_individual_margins_and_signed_zero_keys() {
        let x = V([1., 0., 0.]);
        let y = V([0., 1., 0.]);
        let z = V([0., 0., 1.]);
        let mut wheels = [x, x, y, z].map(|axis_body| Wheel {
            axis_body,
            capacity_nms: 2.,
            rated_nm: 1.,
            rotor_kg_m2: 0.,
            curve: &[],
        });
        let mut rows = [x.scale(0.5), x.scale(0.5), y, z];
        let policy = Policy {
            bias_nms: &[0.125, -0.125, 0., 0.],
            momentum_headroom: 0.25,
            torque_headroom: 0.5,
        };
        for (rating, winner) in [(1., 0), (0.75, 1)] {
            wheels[1].rated_nm = rating;
            let vehicle = Vehicle {
                inertia_kg_m2: [x.0, y.0, z.0],
                wheels: &wheels,
            };
            let tables = Tables::prepare(vehicle, Allocation { rows_body: &rows }, policy).unwrap();
            assert_eq!(tables.motor_wheel(2), Some(winner));
            tables.with_model(|m| {
                assert_eq!(m.motors.len(), 3);
                assert_eq!(m.motors[2].label, format!("motor_torque:{}", winner + 1));
                assert_eq!(m.motors[2].available, rating * 0.5);
                assert_eq!(m.by_wheel[0], [(2, 0.5)]);
                assert_eq!(m.by_wheel[1], [(2, rating * 0.5)]);
                assert_eq!(m.projections[1].bias, -0.125);
                assert_eq!(m.projections[1].limit, 1.5);
            });
        }
        rows[1].0[1] = -0.;
        let vehicle = Vehicle {
            inertia_kg_m2: [x.0, y.0, z.0],
            wheels: &wheels,
        };
        let tables = Tables::prepare(vehicle, Allocation { rows_body: &rows }, policy).unwrap();
        assert_eq!(
            (tables.motor_wheel(2), tables.motor_wheel(3)),
            (Some(1), Some(0))
        );
    }
}
