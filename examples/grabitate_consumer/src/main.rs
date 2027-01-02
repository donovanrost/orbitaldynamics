use grabitate::{Error, PointMass, Quantity};
use neurri::{Displacement, Position};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let earth = PointMass::from_m3_per_s2(398_600_441_800_000.)?;
    let r = Position::from_m([6_000_000., 3_000_000., 2_000_000.]).unwrap();
    let a = earth.acceleration(r)?;
    let scale = earth.km3_per_s2() / 7000_f64.powi(3);
    for (value, x) in a.km_per_s2().into_iter().zip(r.km()) {
        assert!((value + scale * x).abs() < 2e-16);
    }

    let j = earth.position_jacobian(r)?;
    let radial = earth.directional(r, Displacement::from_km(r.km()).unwrap())?;
    assert_eq!(j.acceleration(), a);
    assert_eq!(radial.acceleration(), a);
    for (i, row) in j.per_s2().iter().enumerate() {
        let slope: f64 = row.iter().zip(r.km()).map(|(v, x)| v * x).sum();
        assert!((slope + 2. * a.km_per_s2()[i]).abs() < 1e-15);
        assert!((radial.second_km_per_s2()[i] - 6. * a.km_per_s2()[i]).abs() < 2e-15);
    }

    assert_eq!(
        Position::from_km([1., f64::NAN, 2.]),
        Err(neurri::Error::NonFinite { component: 1 })
    );
    assert_eq!(
        earth.acceleration(Position::from_km([0.; 3]).unwrap()),
        Err(Error::Origin)
    );
    let extreme = PointMass::from_km3_per_s2(1e308)?;
    let unit = Position::from_km([1., 0., 0.]).unwrap();
    extreme.acceleration(unit)?;
    assert_eq!(
        extreme.position_jacobian(unit),
        Err(Error::Range(Quantity::Jacobian))
    );
    Ok(())
}
