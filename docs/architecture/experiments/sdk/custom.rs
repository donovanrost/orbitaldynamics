//! Downstream model with an exact constant-acceleration reference.
use orbital_astro_numerical::{Cartesian, Cursor, Dynamics, Settings, Stage};
struct BiasKmPerS2([f64; 3]);
impl Dynamics for BiasKmPerS2 {
    type Error = std::convert::Infallible;
    fn acceleration(&self, _: Stage) -> Result<[f64; 3], Self::Error> {
        Ok(self.0)
    }
}

#[test]
fn custom_force_in_relative_seconds() {
    let orbit = super::start([6000., 3000., 2000.], [-3., 6., 0.]).unwrap();
    let plan = orbit.plan(super::Span::seconds(600)).unwrap();
    let dt = plan.seconds();
    let initial = orbit.cartesian();
    let a = [1e-5, -2e-5, 3e-5];
    let mut cursor =
        Cursor::new(BiasKmPerS2(a), initial, 0., dt, Settings::default(), &[]).unwrap();
    let Cartesian {
        position_km,
        velocity_km_s,
    } = cursor.sample(dt).unwrap();
    for i in 0..3 {
        let v = initial.velocity_km_s[i];
        let r = initial.position_km[i] + dt * (v + 0.5 * dt * a[i]);
        assert!((position_km[i] - r).abs() < 1e-9);
        assert!((velocity_km_s[i] - v - dt * a[i]).abs() < 1e-12);
    }
}
