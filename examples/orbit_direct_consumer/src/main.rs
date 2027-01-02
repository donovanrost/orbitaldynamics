//! Use the same exact time admission with a caller-owned force and cursor.
use orbita::*;
use orbital_astro_numerical::{Cursor, Dynamics, Gravity, Settings, Stage};
use std::convert::Infallible;

struct Bias([f64; 3]);
impl Dynamics for Bias {
    type Error = Infallible;
    fn acceleration(&self, _: Stage) -> Result<[f64; 3], Infallible> {
        Ok(self.0)
    }
}

struct Central(PointMass);
impl Dynamics for Central {
    type Error = StageError;
    fn acceleration(&self, stage: Stage) -> Result<[f64; 3], StageError> {
        let p = Position::from_km(stage.state.position_km).map_err(StageError::Position)?;
        Ok(self
            .0
            .acceleration(p)
            .map_err(StageError::Gravity)?
            .km_per_s2())
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let epoch = Tai::new(536_500_800, 1)?;
    let stop = epoch.checked_add(Interval::from_seconds(600)?)?;
    let mu = 398_600.441_8_f64;
    let s = (mu / 35_000.).sqrt();
    let mut row = At {
        frame: Frame(EarthCentre, Gcrf),
        stamp: Stamp {
            epoch,
            context: Context(17),
        },
        value: State {
            position: Position::from_km([0.; 3]).unwrap(),
            velocity: Velocity::from_km_per_s([-s, 2. * s, 0.]).unwrap(),
        },
    };

    // A constant field is defined even at the origin. No point mass is needed.
    let SolverInput {
        initial,
        seconds: t,
    } = solver_input(&row, stop)?;
    let a = [1e-5, -2e-5, 3e-5];
    let mut custom = Cursor::new(Bias(a), initial, 0., t, Settings::default(), &[])?;
    let raw = custom.sample(t)?;
    for (i, acc) in a.into_iter().enumerate() {
        let v = initial.velocity_km_s[i];
        assert!((raw.position_km[i] - t * (v + 0.5 * t * acc)).abs() < 1e-9);
        assert!((raw.velocity_km_s[i] - v - t * acc).abs() < 1e-12);
    }

    row.value.position = Position::from_km([6000., 3000., 2000.]).unwrap();
    let model = PointMass::from_km3_per_s2(mu)?;
    let end = Orbit::new(model, row)?.propagate(Run(1), stop)?;
    let SolverInput {
        initial,
        seconds: t,
    } = solver_input(&row, stop)?;
    let mut direct = Cursor::new(Central(model), initial, 0., t, Settings::default(), &[])?;
    let same = direct.sample(t)?;
    let state = end.state().value;
    assert_eq!(
        same.position_km.map(f64::to_bits),
        state.position.km().map(f64::to_bits)
    );
    assert_eq!(
        same.velocity_km_s.map(f64::to_bits),
        state.velocity.km_per_s().map(f64::to_bits)
    );
    assert_eq!(direct.stats(), end.stats());

    // The production implementation uses a different order of operations.
    let gravity = Gravity {
        mu_km3_s2: mu,
        zonal: None,
    };
    let mut production = Cursor::new(gravity, initial, 0., t, Settings::default(), &[])?;
    let reference = production.sample(t)?;
    for i in 0..3 {
        assert!((reference.position_km[i] - same.position_km[i]).abs() <= 1e-8);
        assert!((reference.velocity_km_s[i] - same.velocity_km_s[i]).abs() <= 1e-11);
    }
    println!("Custom endpoint {raw:?}, point mass {same:?}, production {reference:?}");
    Ok(())
}
