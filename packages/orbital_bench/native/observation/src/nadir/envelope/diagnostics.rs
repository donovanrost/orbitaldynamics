use super::*;
// Evaluator only. Differentiate the J2 acceleration along the true velocity.
// The orbit-plane rate about R is a_N / v_T, independent of the receiver.
pub(super) fn field_error([r, v, a, j]: [V; 4]) -> [f64; 6] {
    use geometry::{dot, sub};
    let s = dot(r, r);
    let k = 398600.4418 / (s * s.sqrt());
    let d = 1.5 * 0.00108262668 * 6378.1363_f64.powi(2) / s;
    let u = 5. * r[2] * r[2] / s;
    let log_s = 2. * dot(r, v) / s;
    let du = 10. * r[2] * v[2] / s - u * log_s;
    let c: V = from_fn(|i| d * (u - if i == 2 { 3. } else { 1. }));
    let az = from_fn(|i| k * r[i] * (c[i] - 1.));
    let jerk = from_fn(|i| {
        k * ((v[i] - 1.5 * log_s * r[i]) * (c[i] - 1.) + r[i] * (d * du - log_s * c[i]))
    });
    let full = Truth::new([r, v, a, j]);
    let zonal = Truth::new([r, v, az, jerk]);
    let delta = sub(zonal.rate, full.rate);
    let radial = dot(delta, full.rtn[0]);
    let normal = dot(sub(az, a), full.rtn[2]);
    assert!((normal / dot(v, full.rtn[1]) - radial).abs() < 1e-16);
    [
        norm(rotation(zonal.rtn, full.rtn)) * MICRO,
        norm(delta) * MICRO,
        difference(zonal.accel, full.accel) * MICRO,
        normal * 1000.,
        radial * MICRO,
        norm(sub(delta, scale(full.rtn[0], radial))) * MICRO,
    ]
}

pub(super) fn challenges(model: Model, truth: &[Truth], c: Cell) {
    let mut s = Work::default();
    let z = c.sample(3_000_000, |k| truth[k * 60].state, 7);
    for case in 0..5 {
        let mut n = model.start(0, z[0].unwrap(), true);
        let acquisition = if case == 0 { 2 } else { 3 };
        let mut refused = false;
        for (k, &value) in z.iter().enumerate().skip(1) {
            let mut fix = value;
            match (case, k) {
                (1, 1) | (3, 3) | (4, _) => fix = None,
                (2, 2) => fix.as_mut().unwrap()[0] += 10.,
                _ => (),
            }
            if k == acquisition {
                refused = n.nav().estimate().unwrap().accepted < 2;
            }
            let left =
                ((case == 3 && k == 3) || (case == 2 && k == 2)).then(|| n.reference(60 * k));
            let report = n.step(k, fix, &mut s);
            if case == 2 && k == 2 {
                assert_eq!(report.status, Status::InnovationGate);
            }
            if case == 4 && k == 6 {
                assert_eq!(report.status, Status::Expired);
            }
            if let Some(before) = left {
                let after = n.reference(k * 60);
                assert_eq!(
                    before.attitude.0.map(f64::to_bits),
                    after.attitude.0.map(f64::to_bits)
                );
                if model.cache.is_baseline() {
                    assert_eq!(
                        before.rate_inertial_rad_s.vector().0.map(f64::to_bits),
                        after.rate_inertial_rad_s.vector().0.map(f64::to_bits)
                    );
                    assert_eq!(
                        before
                            .acceleration_inertial_rad_s2
                            .vector()
                            .0
                            .map(f64::to_bits),
                        after
                            .acceleration_inertial_rad_s2
                            .vector()
                            .0
                            .map(f64::to_bits)
                    );
                }
                assert!(
                    difference(
                        before.rate_inertial_rad_s.vector().0,
                        after.rate_inertial_rad_s.vector().0
                    ) * MICRO
                        <= 0.01
                );
                assert!(
                    difference(
                        before.acceleration_inertial_rad_s2.vector().0,
                        after.acceleration_inertial_rad_s2.vector().0
                    ) * MICRO
                        <= 0.001
                );
            }
        }
        assert_eq!(refused, case != 3);
    }
}
