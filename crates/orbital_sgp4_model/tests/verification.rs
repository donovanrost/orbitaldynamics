use orbital_sgp4_model::{Elements, Error, Gravity, InitError, Mode, Model};
use std::f64::consts::TAU;

// Zero-based SGP4-VER.TLE blocks. The two angle pairs are inclination and node, then perigee and anomaly.
// Epoch days match the two rounding points in the reference Julian date conversion.
fn elements(block: usize) -> Elements {
    let (epoch_days, bstar, eccentricity, rev_day, angles): (_, _, _, _, [f64; 4]) = match block {
        0 => (
            18441.78495062003,
            0.28098e-4,
            0.1859667,
            10.82419157,
            [34.2682, 348.7242, 331.7664, 19.3264],
        ),
        3 => (
            20630.332154440228,
            0.11873e-3,
            0.6877146,
            2.00491383,
            [64.1586, 279.0717, 264.7651, 20.2257],
        ),
        15 => (
            20625.76535463007,
            0.12956e-2,
            0.5782022,
            4.47796565,
            [6.9327, 0.2849, 274.4436, 25.2425],
        ),
        24 => (
            20630.466833970044,
            0.10000e-3,
            0.0000335,
            1.00270176,
            [0.0019, 286.9433, 13.7918, 55.6504],
        ),
        25 => (
            20422.020126610063,
            0.24476e-3,
            0.0303955,
            16.46015938,
            [96.4736, 157.9986, 244.0492, 110.6523],
        ),
        29 => (
            20422.020126610063,
            0.24476e-3,
            0.995,
            4.00004038,
            [96.4736, 157.9986, 244.0492, 110.6523],
        ),
        30 => (
            20628.858188710175,
            0.10000e-3,
            0.5602877,
            0.00001,
            [68.4714, 236.1303, 123.7484, 302.5767],
        ),
        _ => unreachable!(),
    };
    let [inclination_rad, raan_rad, argument_of_perigee_rad, mean_anomaly_rad] =
        angles.map(f64::to_radians);
    Elements {
        epoch_days,
        bstar,
        eccentricity,
        mean_motion_rad_per_min: rev_day / (1440.0 / TAU),
        inclination_rad,
        raan_rad,
        argument_of_perigee_rad,
        mean_anomaly_rad,
    }
}

fn model(block: usize) -> Model {
    Model::new(&elements(block), Gravity::Wgs72, Mode::Improved).unwrap()
}

#[test]
fn published_teme_vectors() {
    // Last successful rows from tcppver.out.
    for (block, minutes, resonance, expected) in [
        (
            0,
            4320.0,
            0,
            [
                -9060.47373569,
                4658.70952502,
                813.68673153,
                -2.232832783,
                -4.110453490,
                -3.157345433,
            ],
        ),
        (
            3,
            2880.0,
            2,
            [
                3417.20931586,
                -16038.79510665,
                1894.74934058,
                2.585515864,
                -2.596818146,
                4.456882556,
            ],
        ),
        (
            15,
            720.0,
            0,
            [
                7140.41945884,
                20539.25485336,
                2501.21469368,
                -2.293173684,
                2.333507912,
                0.282716311,
            ],
        ),
        (
            24,
            1440.0,
            1,
            [
                42119.96263499,
                -1925.77567263,
                -0.19827433,
                0.140521206,
                3.071541613,
                0.000179561,
            ],
        ),
    ] {
        let m = model(block);
        assert_eq!(m.epoch_status(), None);
        assert_eq!(m.diagnostics().resonance, resonance);
        assert_eq!(m.diagnostics().deep_space, block != 0);
        for (i, (actual, reference)) in m
            .propagate(minutes)
            .unwrap()
            .into_iter()
            .zip(expected)
            .enumerate()
        {
            let tolerance = if i < 3 { 1e-8 } else { 1e-9 };
            assert!(
                (actual - reference).abs() <= tolerance,
                "block {block}, component {i}"
            );
        }
    }
    // python-sgp4 2.25 parity fixture, same low-inclination orbit with AFSPC wrapping.
    let afspc = Model::new(&elements(15), Gravity::Wgs72, Mode::Afspc).unwrap();
    assert!((afspc.propagate(720.0).unwrap()[0] - 7141.247425264598).abs() < 1e-9);
}

#[test]
fn independent_cursors_preserve_bits_and_count_whole_steps() {
    let edge = 720.0_f64.to_bits();
    for block in [3, 24] {
        let m = model(block);
        std::thread::scope(|scope| {
            for sign in [1.0, -1.0] {
                let m = &m;
                scope.spawn(move || {
                    let mut c = m.cursor();
                    for (t, steps) in [
                        (f64::from_bits(edge - 1), 0),
                        (720.0, 1),
                        (f64::from_bits(edge + 1), 0),
                        (2160.0, 2),
                        (2160.0, 0),
                        (1500.0, 2),
                        (-1440.0, 2),
                        (-1500.0, 0),
                        (0.0, 0),
                        (2_000_000.0, 2777),
                        (f64::NAN, 0),
                        (2_000_001.0, 0),
                        (2_000_000.0, 0),
                        (-720.0, 1),
                    ] {
                        let t = t * sign;
                        assert_eq!(c.resonance_steps(t), steps);
                        assert_eq!(
                            c.propagate(t).map(|s| s.map(f64::to_bits)),
                            m.propagate(t).map(|s| s.map(f64::to_bits))
                        );
                    }
                });
            }
        });
    }
}

#[test]
fn initialization_and_sample_errors_are_distinct() {
    assert_eq!(Error::Decayed.to_string(), "orbit has decayed (Vallado 6)");
    let prepare = |e| Model::new(&e, Gravity::Wgs72, Mode::Improved);
    let mut e = elements(0);
    e.bstar = f64::NAN;
    assert_eq!(prepare(e).unwrap_err(), InitError::NonFiniteInput);
    e = elements(0);
    e.eccentricity = 1.5;
    assert_eq!(prepare(e).unwrap_err(), InitError::NonFiniteModel);
    e = elements(0);
    e.mean_motion_rad_per_min = 0.0;
    assert_eq!(prepare(e).unwrap().propagate(0.0), Err(Error::MeanMotion));
    e = elements(0);
    e.bstar = f64::MAX;
    assert_eq!(prepare(e).unwrap().propagate(0.0), Err(Error::NonFinite));
    assert_eq!(model(30).epoch_status(), Some(Error::PerturbedEccentricity));
    assert_eq!(model(29).propagate(25.0), Err(Error::SemilatusRectum));
    let m = model(25);
    let mut c = m.cursor();
    assert_eq!(c.propagate(55.0), Err(Error::Decayed));
    assert_eq!(c.propagate(50.0).unwrap(), m.propagate(50.0).unwrap());
    for t in [f64::INFINITY, f64::NAN, -2_000_001.0, 2_000_001.0] {
        assert_eq!(c.propagate(t), Err(Error::OutOfRange));
    }
    assert_eq!(c.propagate(2000000.0), Err(Error::MeanEccentricity));
}
