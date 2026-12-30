//! Synthetic body-centred positions at midpoint epochs (elapsed TAI seconds).
use orbital_mission_analysis_solar::{
    Array, Bus, Conversion, Error, Interval, Irradiance, Panel, Reference, Regime, Sample, Shadow,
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
    let (lo, hi, groups, r, rs) = if tracking {
        (0., 80., vec![(8, 1.), (8, 0.18)], 0.08, 0.08)
    } else {
        (28., 28., vec![(16, 1.)], 0.08 + 16. * 0.08, 0.)
    };
    let string = electrical::Layout {
        panel: 0,
        count: 1,
        groups,
        r,
        rs,
        block: 0.35,
        bypass: 0.5,
        ..Default::default()
    };
    let channel = electrical::Channel {
        strings: vec![string],
        lo,
        hi,
        tracking: 1.,
        eff: 1.,
        input: 1e15,
        output: 1e15,
        amps: 1e15,
    };
    let reference = Reference {
        kelvin: 301.,
        min_k: 190.,
        max_k: 405.,
        il: 0.53,
        voc: 2.72,
        a: 0.081,
        alpha: 0.00032,
        beta: -0.006,
        shunt: 900.,
        watts_m2: 1361.,
    };
    Conversion::Regulated {
        array: electrical::Array {
            cell: electrical::Cell {
                b: 0.035,
                optical: 1.,
                limit: 1700.,
            },
            channels: vec![channel],
        },
        reference,
        temperatures: vec![Temperature::Node(0)],
    }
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
