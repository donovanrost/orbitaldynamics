use super::*;
use orbital_attitude_wheel_plant as shared;
pub(super) use shared::{product, Plant};
use std::array::from_fn;

pub(super) fn unit(q: Quaternion) -> Quaternion {
    shared::unit(q, f64::sqrt)
}
pub(super) fn rotation(axis: Vector, angle: f64) -> Quaternion {
    let (s, c) = (angle / 2.).sin_cos();
    let [x, y, z] = axis.map(|v| v * s);
    [c, x, y, z]
}

struct Model<'a>(&'a Config<'a>);

impl shared::Geometry for Model<'_> {
    fn inertia(&self) -> Vector {
        from_fn(|i| self.0.spec().inertia_kg_m2[i][i])
    }
    fn axis(&self, i: usize) -> Vector {
        self.0.spec().wheels[i].axis
    }
    fn capacity(&self, i: usize) -> f64 {
        self.0.spec().wheels[i].capacity_nms
    }
}

pub(super) trait Hold {
    fn hold(
        &mut self,
        cfg: &Config,
        u: Wheels,
        dt: f64,
        steps: usize,
        observe: impl FnMut(Wheels, Vector, f64),
    );
}

impl Hold for Plant {
    fn hold(
        &mut self,
        cfg: &Config,
        u: Wheels,
        dt: f64,
        steps: usize,
        observe: impl FnMut(Wheels, Vector, f64),
    ) {
        self.advance(&Model(cfg), u, dt, steps, f64::sqrt, observe);
    }
}

#[test]
fn axial_stop_and_coast() {
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    // Opposed transverse components cancel for this tetrahedral array.
    let signs: Wheels = from_fn(|i| wheels[i].axis[2].signum());
    let cfg = model.config(&wheels).unwrap();
    let mut p = Plant {
        q: [1., 0., 0., 0.],
        rate: [0.; 3],
        h: signs.map(|s| s * 0.19),
    };
    let alpha = -4. * wheels[0].axis[2] * 0.02 / 10.;
    p.hold(&cfg, signs.map(|s| s * 0.02), 1., 4, |_, _, _| {});
    let theta = alpha * (0.5 * 0.5 * 0.5 + 0.5 * 0.5);
    assert!((2. * p.q[3].atan2(p.q[0]) - theta).abs() < 1e-12);
    assert!((p.rate[2] - alpha * 0.5).abs() < 1e-12);
    assert_eq!(p.h, signs.map(|s| s * 0.2));
    p.hold(&cfg, signs.map(|s| -s * 0.02), 0.5, 4, |_, _, _| {});
    assert!(p.rate.iter().all(|w| w.abs() < 1e-12));
    assert!((2. * p.q[3].atan2(p.q[0]) - alpha * 0.5).abs() < 1e-12);
}
