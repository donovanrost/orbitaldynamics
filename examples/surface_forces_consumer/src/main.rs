//! Three simultaneous Earth-centred EME2000 stages from the scalar reference arc.
use orbital_astro_surface_forces::{
    drag::{DragError, DragInputs, ExponentialAtmosphere, ExponentialDrag},
    pressure::{CannonballPressure, PressureError, PressureInputs},
};

fn main() {
    let earth = 6378.1363;
    let drag = ExponentialDrag::new(DragInputs {
        atmosphere: ExponentialAtmosphere {
            reference_altitude_km: 400.,
            reference_density_kg_m3: 3.89e-12,
            scale_height_km: 60.,
        },
        body_radius_km: earth,
        rotation_rad_s: 7.292115e-5,
        mass_kg: 250.,
        area_m2: 2.,
        cd: 2.2,
    })
    .unwrap();
    let pressure = CannonballPressure::new(PressureInputs {
        pressure_pa: 1361. / 299792458.,
        au_km: 149597870.7,
        earth_radius_km: earth,
        sun_radius_km: 695700.,
        mass_kg: 250.,
        area_m2: 2.,
        cr: 1.3,
    })
    .unwrap();

    // TDB seconds from J2000, km, km/s, geometric Sun km, expected visible fraction.
    let stages = [
        (
            0.,
            [7000., 0., 0.],
            [0., 7.55, 0.],
            [26507192.25823823, -132753652.18549876, -57555720.08034359],
            1.,
        ),
        (
            613.685746528459,
            [5523.408230699415, 4302.742730010608, 4.951156730927506e-5],
            [-4.634941033227047, 5.957742458402961, 1.838635862323987e-7],
            [26525471.282206982, -132750566.08886015, -57554382.08760172],
            0.5175801878308208,
        ),
        (
            1636.6047583363866,
            [
                -1342.6647841251943,
                6878.920791893541,
                0.00040702414971082015,
            ],
            [-7.402419408094026, -1.43695133357657, 4.5117624105307113e-7],
            [26555938.6558436, -132745417.41128731, -57552149.85251824],
            0.,
        ),
    ];
    for (t, r, v, sun, expected) in stages {
        let terms = drag.terms(r, v).unwrap();
        let partials = drag.partials(r, v).unwrap();
        assert_eq!(partials.acceleration, terms.acceleration_km_s2);
        assert!(partials.d_velocity[1][1] < 0.);
        let fraction = pressure.lighting(r, sun).unwrap();
        let [outer, umbra, annular] = pressure.switching_margins(r, sun).unwrap();
        assert!((fraction - expected).abs() < 2e-13);
        assert_eq!(outer < 0., expected < 1.);
        assert_eq!(umbra < 0., expected == 0.);
        assert!(annular > 0.);
        let srp = pressure.acceleration(r, sun).unwrap();
        assert_eq!(srp == [0.; 3], expected == 0.);
        if t == 0. {
            assert!((terms.density_kg_m3 - 9.6393242757119e-14).abs() < 2e-26);
            assert!((terms.acceleration_km_s2[1] + 4.2035798275405625e-11).abs() < 1e-23);
        }
        println!(
            "{t} s: visible {fraction}, drag {:?}, pressure {srp:?} km/s²",
            terms.acceleration_km_s2
        );
    }
    assert_eq!(
        drag.acceleration([0.; 3], [0.; 3]),
        Err(DragError::NegativeAltitude)
    );
    assert_eq!(
        pressure.lighting(stages[0].1, stages[0].1),
        Err(PressureError::InsideBody)
    );
}
