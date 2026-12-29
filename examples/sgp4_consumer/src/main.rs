// Vallado SGP4-VER.TLE and tcppver.out, blocks 0 and 3 (zero-based).
// https://celestrak.org/publications/AIAA/2006-6753/
use orbital_sgp4_model::{Elements, Error, Gravity, Mode, Model};
use std::f64::consts::TAU;

fn check(
    elements: Elements,
    minutes: f64,
    expected: [f64; 6],
) -> Result<(), Box<dyn std::error::Error>> {
    let model = Model::new(&elements, Gravity::Wgs72, Mode::Improved)?;
    let state = model.propagate(minutes)?;
    for (i, (value, reference)) in state.into_iter().zip(expected).enumerate() {
        let tolerance = if i < 3 { 1e-8 } else { 1e-9 };
        assert!((value - reference).abs() <= tolerance);
    }
    assert_eq!(model.propagate(2_000_001.0), Err(Error::OutOfRange));
    Ok(())
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    // Add the UTC day fraction to the midnight Julian date before changing origin.
    // Mean motion is in revolutions/day and B* has an implied decimal point.
    let rev_day_per_rad_min = 1440.0 / TAU;
    check(
        Elements {
            // 00005, year 2000 day 179.78495062
            epoch_days: 2451722.5 + 0.78495062 - 2433281.5,
            bstar: 0.28098e-4,
            eccentricity: 0.1859667,
            argument_of_perigee_rad: 331.7664_f64.to_radians(),
            inclination_rad: 34.2682_f64.to_radians(),
            mean_anomaly_rad: 19.3264_f64.to_radians(),
            mean_motion_rad_per_min: 10.82419157 / rev_day_per_rad_min,
            raan_rad: 348.7242_f64.to_radians(),
        },
        4320.0,
        [
            -9060.47373569,
            4658.70952502,
            813.68673153,
            -2.232832783,
            -4.110453490,
            -3.157345433,
        ],
    )?;
    check(
        Elements {
            // 08195, year 2006 day 176.33215444, half-day resonance
            epoch_days: 2453911.5 + 0.33215444 - 2433281.5,
            bstar: 0.11873e-3,
            eccentricity: 0.6877146,
            argument_of_perigee_rad: 264.7651_f64.to_radians(),
            inclination_rad: 64.1586_f64.to_radians(),
            mean_anomaly_rad: 20.2257_f64.to_radians(),
            mean_motion_rad_per_min: 2.00491383 / rev_day_per_rad_min,
            raan_rad: 279.0717_f64.to_radians(),
        },
        2880.0,
        [
            3417.20931586,
            -16038.79510665,
            1894.74934058,
            2.585515864,
            -2.596818146,
            4.456882556,
        ],
    )
}
