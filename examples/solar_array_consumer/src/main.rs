//! Synthetic body-centred positions at midpoint epochs (elapsed TAI seconds).
use orbital_mission_analysis_solar::{
    Array, Bus, Conversion, Error, Interval, Irradiance, Panel, Regime, Sample, Shadow,
    Temperature, electrical,
};

fn model(conversion: Conversion, shadow: Shadow) -> Array {
    Array::new(
        vec![Panel {
            normal: [1., 0., 0.],
            area_m2: 2.,
            effective_m2: 0.5,
        }],
        1.,
        shadow,
        Irradiance {
            watts_m2: 1000.,
            reference_km: None,
        },
        conversion,
    )
    .unwrap()
}

fn electrical(tracking: bool) -> Conversion {
    use electrical::{
        BypassGroup, CellReference, ChannelConfig, Config, Optics, Regulation, StringConfig,
    };
    let (regulation, groups) = if tracking {
        (
            Regulation::Tracking {
                min_v: 0.,
                max_v: 80.,
                efficiency: 1.,
            },
            vec![
                BypassGroup {
                    cells: 8,
                    transmission: 1.,
                },
                BypassGroup {
                    cells: 8,
                    transmission: 0.18,
                },
            ],
        )
    } else {
        (
            Regulation::Fixed { bus_v: 28. },
            vec![BypassGroup {
                cells: 16,
                transmission: 1.,
            }],
        )
    };
    let string = StringConfig {
        panel: 0,
        parallel: 1,
        groups,
        harness_ohm: 0.08,
        blocking_v: 0.35,
        bypass_v: 0.5,
        temperature: Temperature::Node(0),
    };
    let channel = ChannelConfig {
        strings: vec![string],
        regulation,
        conversion_efficiency: 1.,
        max_input_w: None,
        max_output_w: None,
        max_current_a: None,
    };
    Conversion::Regulated(Config {
        cell: CellReference {
            reference_k: 301.,
            min_k: 190.,
            max_k: 405.,
            photocurrent_a: 0.53,
            open_circuit_v: 2.72,
            modified_ideality_v: 0.081,
            photocurrent_a_per_k: 0.00032,
            open_circuit_v_per_k: -0.006,
            shunt_ohm: 900.,
            series_ohm: 0.08,
            reference_w_m2: 1361.,
        },
        optics: Optics {
            iam_b: 0.035,
            transmission: 1.,
            max_group_w_m2: 1700.,
        },
        channels: vec![channel],
    })
}

// Angular disk overlap at either symmetric penumbra point. Subtract the
// triangle pair from the two circular sectors using Heron's formula.
fn penumbra() -> (f64, f64) {
    let y = 1.02_f64;
    let body = 2_f64.hypot(y);
    let sun = 102_f64.hypot(y);
    let r = (1. / body).asin();
    let s = (1. / sun).asin();
    let d = ((2. * 102. + y * y) / (body * sun)).acos();
    // Half angles avoid acos close to one for the larger disk.
    let p = (r + s + d) / 2.;
    let sector = |a: f64| 2. * a * a * (((p - a) * (p - d) / (a * d)).sqrt()).asin();
    let lens = sector(r) + sector(s) - 2. * (p * (p - r) * (p - s) * (p - d)).sqrt();
    let visible = 1. - lens / (std::f64::consts::PI * s * s);
    (visible, 102. / sun)
}

fn main() {
    let positions = [
        [2., 0., 0.],
        [-2., 1.02, 0.],
        [-2., 0., 0.],
        [-2., -1.02, 0.],
        [2., 0., 0.],
    ];
    let mut rows: Vec<_> = positions
        .into_iter()
        .enumerate()
        .map(|(i, position_km)| {
            let start_s = i as f64;
            Interval {
                start_s,
                end_s: start_s + 1.,
                sample: Sample {
                    epoch_s: start_s + 0.5,
                    position_km,
                    sun_direction: [1., 0., 0.],
                    sun_position_km: Some([100., 0., 0.]),
                    wxyz: if i == 4 {
                        [0., 0., 0., 1.]
                    } else {
                        [1., 0., 0., 0.]
                    },
                    temperatures_k: &[Some(301.)],
                },
            }
        })
        .collect();
    let mut array = model(
        Conversion::Rated(Bus {
            efficiency: 0.8,
            input_limit_w: None,
        }),
        Shadow::Disk {
            solar_radius_km: 1.,
        },
    );
    let all = array.replay(&rows);
    assert_eq!(all.stop, None);
    // Normal incidence: 1000 W/m² × 2 m² × 0.25 × 0.8 = 400 W.
    assert_eq!(all.rows[0].watts, 400.);
    assert_eq!(all.rows[2].watts, 0.);
    assert_eq!(all.rows[4].watts, 0.);
    for (row, regime) in all.rows.iter().zip([
        Regime::None,
        Regime::Penumbra,
        Regime::Umbra,
        Regime::Penumbra,
        Regime::None,
    ]) {
        assert_eq!(row.light.regime, regime);
        if regime == Regime::Penumbra {
            let (visible, cosine) = penumbra();
            assert!((row.light.visible - visible).abs() < 1e-12);
            assert!((row.watts - 400. * visible * cosine).abs() < 1e-9);
        }
        println!("{regime:?} {} W", row.watts);
    }
    for split in 0..=rows.len() {
        assert_eq!(
            [
                array.replay(&rows[..split]).rows,
                array.replay(&rows[split..]).rows
            ]
            .concat(),
            all.rows
        );
    }
    rows[2].sample.sun_position_km = None;
    let failed = array.replay(&rows);
    assert_eq!(failed.rows, all.rows[..2]);
    let stop = failed.stop.unwrap();
    assert_eq!(
        (stop.index, stop.start_s, stop.reason),
        (2, 2., Error::MissingSun)
    );
    rows[2].sample.sun_position_km = Some([100., 0., 0.]);
    assert_eq!(array.replay(&rows[stop.index..]).rows, all.rows[2..]);
    for (mppt, expected) in [(true, 6.830487627378172), (false, 10.862307260373074)] {
        let mut field = model(electrical(mppt), Shadow::Cylinder);
        let watts = field.evaluate(rows[0].sample, None).unwrap().watts;
        assert!((watts - expected).abs() < 1e-9);
        println!("tracking={mppt} {watts} W");
        assert_eq!(
            field.evaluate(
                Sample {
                    temperatures_k: &[],
                    ..rows[0].sample
                },
                None
            ),
            Err(Error::MissingTemperature)
        );
    }
}
