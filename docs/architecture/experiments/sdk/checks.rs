use super::{
    api::{At, ForceError, Frame, FrameError, Gcrf, Motion, Path, TargetRateRadS, Transform},
    *,
};

const R: [f64; 3] = [6000., 3000., 2000.];
const MU: f64 = 398_600.441_8;
const FS: i128 = 1_000_000_000_000_000;

fn field(orbit: Orbit) {
    let row = orbit.sample();
    let r = row.value.position_km().0;
    let d = r[0].hypot(r[1]).hypot(r[2]);
    let result = orbit.partials().unwrap();
    assert_eq!(result.stamp, row.stamp);
    assert_eq!(result.frame, row.frame);
    let p = result.value;
    let a = MU / d.powi(2);
    for i in 0..3 {
        let expected = -a * r[i] / d;
        assert!((p.acceleration_km_s2[i] - expected).abs() < 2e-14 * a);
        assert!((p.radial_second_km_s2[i] - 6. * expected).abs() < 2e-13 * a);
        for j in 0..3 {
            let delta = if i == j { 1. } else { 0. };
            let reference = (3. * r[i] * r[j] / d.powi(2) - delta) * a / d;
            assert!((p.jacobian_s2_inv[i][j] - reference).abs() < 3e-14 * a / d);
        }
    }
}

#[test]
fn publication_and_local_derivatives() {
    let s = (MU / 35000.).sqrt();
    let orbit = start(R, [-s, 2. * s, 0.]).unwrap();
    let end = propagate(orbit, Span::seconds(600)).unwrap();
    assert_eq!(end.sample().stamp.tai_fs, 536_501_400 * FS + 1);
    assert_eq!(end.sample().stamp.context, 17);
    assert_eq!(end.sample().frame, Frame(Earth(399), Gcrf));
    field(orbit);
    field(end);
    field(start([1e-4, -2e-4, 3e-4], [0.; 3]).unwrap());
}

#[test]
fn si_input_and_output_scaling() {
    let meters = [6e6, 3e6, 2e6];
    let velocity_m_s = [-3000., 6000., 0.];
    let to_km = |x: f64| x / 1000.;
    let si = start(meters.map(to_km), velocity_m_s.map(to_km)).unwrap();
    let km = start(R, [-3., 6., 0.]).unwrap();
    let after = |x| propagate(x, Span::seconds(600)).unwrap().sample().value;
    assert_eq!(after(si), after(km));
    let p = si.partials().unwrap().value;
    let mu_m = 398_600_441_800_000.;
    let radius_m: f64 = 7e6;
    for i in 0..3 {
        let a = -mu_m * meters[i] / radius_m.powi(3);
        assert!((1000. * p.acceleration_km_s2[i] - a).abs() < 1e-13);
        assert!((1000. * p.radial_second_km_s2[i] - 6. * a).abs() < 1e-12);
        for j in 0..3 {
            let delta = if i == j { 1. } else { 0. };
            let jac =
                mu_m * (3. * meters[i] * meters[j] / radius_m.powi(5) - delta / radius_m.powi(3));
            assert!((p.jacobian_s2_inv[i][j] - jac).abs() < 1e-19);
        }
    }
}

#[test]
fn refuse_incompatible_inputs() {
    let epoch = Tai::new(536_500_800, 1).unwrap();
    let context = Context::new(Earth(399), 17, epoch, MuKm3PerS2(MU)).unwrap();
    let orbit = start(R, [0.; 3]).unwrap();
    let row = orbit.sample();
    context.bind(row).unwrap();
    let mut wrong = row;
    wrong.frame.0 = Earth(301);
    assert_eq!(
        context.bind(wrong).unwrap_err(),
        Error::Mismatch(FrameError::Origin)
    );
    wrong = row;
    wrong.stamp.tai_fs += 1;
    assert_eq!(
        context.bind(wrong).unwrap_err(),
        Error::Mismatch(FrameError::Epoch)
    );
    wrong = row;
    wrong.stamp.context += 1;
    assert_eq!(
        context.bind(wrong).unwrap_err(),
        Error::Mismatch(FrameError::Context)
    );
    assert_eq!(
        start([0.; 3], [0.; 3]).unwrap_err(),
        Error::Force(ForceError::Origin)
    );
    assert_eq!(
        start([1e-200; 3], [0.; 3]).unwrap_err(),
        Error::Force(ForceError::Range)
    );
    assert_eq!(start(R, [f64::NAN; 3]).unwrap_err(), Error::State);
    assert_eq!(
        Context::new(Earth(399), 17, epoch, MuKm3PerS2(-1.)).unwrap_err(),
        Error::Parameter
    );
    assert_eq!(Tai::new(0, FS as i64).unwrap_err(), Error::Label);
    for (span, error) in [
        (Span::femtoseconds(600 * FS + 1), Error::Precision),
        (Span::seconds(-1), Error::Duration),
        (Span::femtoseconds(i128::MAX), Error::Label),
    ] {
        assert_eq!(propagate(orbit, span).unwrap_err(), error);
    }
    let same = propagate(orbit, Span::seconds(0)).unwrap().sample();
    assert_eq!(same.value, row.value);
    assert_eq!(same.stamp, row.stamp);
}

#[test]
fn rotating_station_velocity_by_position_difference() {
    #[derive(Clone, Copy, PartialEq, Eq)]
    struct Fixed;
    let epoch = Tai::new(536_500_800, 1).unwrap();
    let context = Context::new(Earth(399), 17, epoch, MuKm3PerS2(MU)).unwrap();
    let stamp = start(R, [0.; 3]).unwrap().sample().stamp;
    let from = Frame(Earth(399), Fixed);
    let path = Path {
        from,
        to: Frame(Earth(399), Gcrf),
        stamp,
    };
    let zero = VelocityKmPerS(V([0.; 3]));
    let w: f64 = 7.292115e-5;
    let spin = Transform::new(
        path,
        Motion {
            origin: State(PointKm(V([0.; 3])), zero),
            rows: [V([1., 0., 0.]), V([0., 1., 0.]), V([0., 0., 1.])],
            rate: TargetRateRadS(V([0., 0., -w])),
        },
    )
    .unwrap();
    let fixed = At {
        frame: from,
        stamp,
        value: State(PointKm(V(R)), zero),
    };
    let state = context
        .bind(spin.state(fixed).unwrap())
        .unwrap()
        .sample()
        .value;
    let at = |t: f64| {
        let (s, c) = (w * t).sin_cos();
        [c * R[0] - s * R[1], s * R[0] + c * R[1], R[2]]
    };
    let v = state.velocity_km_s().0;
    for ((speed, plus), minus) in v.into_iter().zip(at(0.5)).zip(at(-0.5)) {
        assert!((speed - (plus - minus)).abs() < 2e-10);
    }
}
