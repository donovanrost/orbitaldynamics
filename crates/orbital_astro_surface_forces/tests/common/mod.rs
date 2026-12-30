use orbital_astro_surface_forces::{drag::*, pressure::*};
pub const AU: f64 = 149597870.7;
pub const EARTH: f64 = 6378.1363;
pub const DRAG: DragInputs = DragInputs {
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
};
pub const PRESSURE: PressureInputs = PressureInputs {
    pressure_pa: 1361. / 299792458.,
    cr: 1.3,
    area_m2: 2.,
    mass_kg: 250.,
    au_km: AU,
    sun_radius_km: 695700.,
    earth_radius_km: EARTH,
};
pub fn numbers(line: &str) -> Vec<f64> {
    line.split(',').map(|x| x.parse().unwrap()).collect()
}
