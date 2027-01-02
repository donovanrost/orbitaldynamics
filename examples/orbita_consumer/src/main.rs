//! One dependency, an inclined circular orbit and its terminal force gradient.
use orbita::*;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let model = PointMass::from_km3_per_s2(398_600.441_8)?;
    let epoch = Tai::new(536_500_800, 1)?;
    let s = (model.km3_per_s2() / 35_000.).sqrt();
    let initial = At {
        frame: Frame(EarthCentre, Gcrf),
        stamp: Stamp {
            epoch,
            context: Context(17),
        },
        value: State {
            position: Position::from_km([6000., 3000., 2000.]).unwrap(),
            velocity: Velocity::from_km_per_s([-s, 2. * s, 0.]).unwrap(),
        },
    };
    let orbit = Orbit::new(model, initial)?;
    let stop = epoch.checked_add(Interval::from_seconds(600)?)?;
    let end = orbit.propagate(Run(1), stop)?;
    end.check(Run(1), &orbit, stop)?;
    let sample = end.state();
    assert_eq!(sample.stamp.epoch.parts(), (536_501_400, 1));
    assert_eq!(sample.stamp.context, Context(17));
    let r = sample.value.position.km();
    let v = sample.value.velocity.km_per_s();
    let n = (model.km3_per_s2() / 7000_f64.powi(3)).sqrt();
    let (sin, cos) = (600. * n).sin_cos();
    for i in 0..3 {
        let x = initial.value.position.km()[i];
        let u = initial.value.velocity.km_per_s()[i];
        assert!((r[i] - (x * cos + u * sin / n)).abs() < 1e-6);
        assert!((v[i] - (u * cos - x * n * sin)).abs() < 1e-9);
    }

    // These optional calls evaluate the local field at the accepted endpoint.
    let gradient = end.force_jacobian()?;
    let radial = end.force_directional(At {
        frame: sample.frame,
        stamp: sample.stamp,
        value: Displacement::from_km(r).unwrap(),
    })?;
    radial.result().check(Run(1), &orbit, stop)?;
    let a = gradient.value().acceleration().km_per_s2();
    for (second, acceleration) in radial.value().second_km_per_s2().into_iter().zip(a) {
        assert!((second - 6. * acceleration).abs() < 2e-15);
    }
    let other = orbit.propagate(Run(2), stop)?;
    assert_eq!(other.check(Run(1), &orbit, stop), Err(Mismatch::Run));
    let later = stop.checked_add(Interval::from_femtoseconds(1)?)?;
    assert_eq!(end.check(Run(1), &orbit, later), Err(Mismatch::Stop));
    assert_eq!(
        orbit.propagate(Run(3), later).unwrap_err(),
        Error::Time(TimeError::Precision)
    );
    println!(
        "TAI {:?}, km {r:?}, km/s {v:?}, gradient (s^-2) {:?}",
        stop.parts(),
        gradient.value().per_s2()
    );
    Ok(())
}
