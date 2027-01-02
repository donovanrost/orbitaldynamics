use orbital_astro_numerical::{Cartesian, Cursor, Error, Gravity, GravityError, Settings};

fn run(position_km: [f64; 3], velocity_km_s: [f64; 3]) -> Result<[f64; 6], Error<GravityError>> {
    let force = Gravity {
        mu_km3_s2: 398_600.441_8,
        zonal: None,
    };
    let initial = Cartesian {
        position_km,
        velocity_km_s,
    };
    let mut cursor = Cursor::new(force, initial, 0., 600., Settings::default(), &[])?;
    let end = cursor.sample(600.)?;
    let [x, y, z] = end.position_km;
    let [u, v, w] = end.velocity_km_s;
    Ok([x, y, z, u, v, w])
}

fn report(_r: [f64; 3], _v: [f64; 3]) {}
