//! Common input for the two dated environmental replays.
use orbital_astro_ephemeris::{
    Source,
    third_body::{Body, ThirdBody},
};
use orbital_astro_forces::{Model, Plan};
use orbital_astro_numerical::{Cartesian, Gravity};
use orbital_astro_surface_forces::{drag::*, pressure::*};
use orbital_trajectory::ephemeris::{Clock, Scale};

pub const CLOCK: Clock = Clock::J2000(Scale::Tdb);
pub const VEHICLE: Cartesian = Cartesian {
    position_km: [7000., 0., 0.],
    velocity_km_s: [0., 7.55, 0.],
};
pub const EARTH: f64 = 6378.1363;
pub const GRAVITY: Gravity = Gravity {
    mu_km3_s2: 398_600.441_8,
    zonal: None,
};

pub fn drag() -> ExponentialDrag {
    ExponentialDrag::new(DragInputs {
        atmosphere: ExponentialAtmosphere {
            reference_altitude_km: 400.,
            reference_density_kg_m3: 3.89e-12,
            scale_height_km: 60.,
        },
        body_radius_km: EARTH,
        rotation_rad_s: 7.292115e-5,
        mass_kg: 250.,
        area_m2: 2.,
        cd: 2.2,
    })
    .unwrap()
}
pub fn pressure() -> CannonballPressure {
    CannonballPressure::new(PressureInputs {
        pressure_pa: 1361. / 299792458.,
        cr: 1.3,
        area_m2: 2.,
        mass_kg: 250.,
        au_km: 149597870.7,
        sun_radius_km: 695700.,
        earth_radius_km: EARTH,
    })
    .unwrap()
}
pub fn bodies(sources: &[(Source, f64)]) -> ThirdBody<'_> {
    ThirdBody::new(
        sources
            .iter()
            .map(|(source, gm)| Body {
                source,
                gm: *gm,
                gm_source: "gm_de440.tpc",
            })
            .collect(),
    )
    .unwrap()
}

pub fn plan(sources: &[(Source, f64)]) -> Plan<'_> {
    let sun = &sources[0].0;
    let start = sun.metadata().lo;
    let models = vec![
        Model::Gravity(GRAVITY),
        Model::Drag(drag()),
        Model::Bodies(bodies(sources)),
        Model::Pressure {
            law: pressure(),
            sun,
        },
    ];
    let plan = Plan::new(models, CLOCK, start).unwrap();
    assert!(plan.shared());
    assert_eq!(plan.slots(), 2);
    plan
}
