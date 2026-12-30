use orbital_astro_surface_forces::drag::{
    DragError, DragInputs, ExponentialAtmosphere, ExponentialDrag,
};
use rustler::Atom;

rustler::atoms! { invalid_configuration, negative_altitude, density_arithmetic, non_finite }

type Triple = (f64, f64, f64);
type Terms = (f64, f64, Triple, Triple, Triple);

fn reason(error: DragError) -> Atom {
    match error {
        DragError::InvalidConfiguration => invalid_configuration(),
        DragError::NegativeAltitude => negative_altitude(),
        DragError::DensityArithmetic => density_arithmetic(),
        DragError::NonFinite => non_finite(),
    }
}

// One bounded evidence evaluation, never an integration stage.
#[rustler::nif]
fn drag_terms(
    r: Triple,
    v: Triple,
    atmosphere: Triple,
    body: (f64, f64),
    vehicle: Triple,
) -> Result<Terms, Atom> {
    let drag = ExponentialDrag::new(DragInputs {
        atmosphere: ExponentialAtmosphere {
            reference_altitude_km: atmosphere.0,
            reference_density_kg_m3: atmosphere.1,
            scale_height_km: atmosphere.2,
        },
        body_radius_km: body.0,
        rotation_rad_s: body.1,
        mass_kg: vehicle.0,
        area_m2: vehicle.1,
        cd: vehicle.2,
    })
    .map_err(reason)?;
    let t = drag.terms(r.into(), v.into()).map_err(reason)?;
    Ok((
        t.altitude_km,
        t.density_kg_m3,
        t.air_km_s.into(),
        t.relative_km_s.into(),
        t.acceleration_km_s2.into(),
    ))
}

rustler::init!("Elixir.Orbital.Astro.ForceModels.AtmosphericDrag.Native");
