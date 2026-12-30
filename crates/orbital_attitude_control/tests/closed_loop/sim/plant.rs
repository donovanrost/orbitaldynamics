use super::*;
use orbital_attitude_wheel_plant as shared;
use orbital_foundation_rotation::{Quaternion, Vector3};
pub(super) use shared::Plant;
pub(super) fn product(a: Quaternion, b: Quaternion) -> Quaternion {
    a.product(b)
}
use std::array::from_fn;

pub(super) fn unit(q: Quaternion) -> Quaternion {
    q.normalize_with(f64::sqrt).0
}
pub(super) fn rotation(axis: Vector3, angle: f64) -> Quaternion {
    let (s, c) = (angle / 2.).sin_cos();
    let [x, y, z] = axis.0.map(|v| v * s);
    Quaternion([c, x, y, z])
}

struct Model<'a>(&'a Config<'a>);

impl shared::Geometry for Model<'_> {
    fn inertia(&self) -> [f64; 3] {
        from_fn(|i| self.0.spec().vehicle.inertia_kg_m2[i][i])
    }
    fn axis(&self, i: usize) -> Vector3 {
        self.0.spec().vehicle.wheels[i].axis_body
    }
    fn capacity(&self, i: usize) -> f64 {
        self.0.spec().vehicle.wheels[i].capacity_nms
    }
}

pub(super) trait Hold {
    fn hold(
        &mut self,
        cfg: &Config,
        u: Wheels,
        dt: f64,
        steps: usize,
        observe: impl FnMut(Wheels, Vector3, f64),
    );
}

impl Hold for Plant {
    fn hold(
        &mut self,
        cfg: &Config,
        u: Wheels,
        dt: f64,
        steps: usize,
        observe: impl FnMut(Wheels, Vector3, f64),
    ) {
        self.advance(&Model(cfg), u, dt, steps, f64::sqrt, observe);
    }
}

#[test]
fn axial_stop_and_coast() {
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    // Opposed transverse components cancel for this tetrahedral array.
    let signs: Wheels = from_fn(|i| wheels[i].axis_body.0[2].signum());
    let cfg = model.config(&wheels).unwrap();
    let mut p = Plant {
        q: Quaternion([1., 0., 0., 0.]),
        rate: Vector3::ZERO,
        h: signs.map(|s| s * 0.19),
    };
    let alpha = -4. * wheels[0].axis_body.0[2] * 0.02 / 10.;
    p.hold(&cfg, signs.map(|s| s * 0.02), 1., 4, |_, _, _| {});
    let theta = alpha * (0.5 * 0.5 * 0.5 + 0.5 * 0.5);
    assert!((2. * p.q.0[3].atan2(p.q.0[0]) - theta).abs() < 1e-12);
    assert!((p.rate.0[2] - alpha * 0.5).abs() < 1e-12);
    assert_eq!(p.h, signs.map(|s| s * 0.2));
    p.hold(&cfg, signs.map(|s| -s * 0.02), 0.5, 4, |_, _, _| {});
    assert!(p.rate.0.iter().all(|w| w.abs() < 1e-12));
    assert!((2. * p.q.0[3].atan2(p.q.0[0]) - alpha * 0.5).abs() < 1e-12);
}
