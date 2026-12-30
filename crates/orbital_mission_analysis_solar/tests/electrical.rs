use orbital_mission_analysis_solar::{electrical as e, *};

const SAMPLE: Sample<'static> = Sample {
    epoch_s: 0.5,
    position_km: [2., 0., 0.],
    sun_direction: [1., 0., 0.],
    sun_position_km: None,
    wxyz: [1., 0., 0., 0.],
    temperatures_k: &[Some(301.)],
};

fn cell() -> e::Cell {
    e::Cell {
        b: 0.035,
        optical: 1.,
        limit: 1700.,
    }
}
fn string(groups: Vec<(usize, f64)>) -> e::Layout {
    let (r, rs) = if groups.len() == 1 {
        (0.08 + 16. * 0.08, 0.)
    } else {
        (0.08, 0.08)
    };
    e::Layout {
        panel: 0,
        count: 1,
        groups,
        r,
        rs,
        block: 0.35,
        bypass: 0.5,
        ..Default::default()
    }
}
fn channel(fixed: bool, strings: Vec<e::Layout>) -> e::Channel {
    let (lo, hi) = if fixed { (28., 28.) } else { (0., 80.) };
    e::Channel {
        lo,
        hi,
        tracking: 1.,
        eff: 1.,
        input: 1e15,
        output: 1e15,
        amps: 1e15,
        strings,
    }
}
fn config(fixed: bool, groups: Vec<(usize, f64)>, temp: Temperature) -> Conversion {
    Conversion::Regulated {
        array: e::Array {
            cell: cell(),
            channels: vec![channel(fixed, vec![string(groups)])],
        },
        reference: Reference {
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
        },
        temperatures: vec![temp],
    }
}
fn model(c: Conversion) -> Result<Array, Error> {
    let p = Panel {
        normal: [1., 0., 0.],
        area_m2: 2.,
        effective_m2: 0.5,
    };
    Array::new(
        vec![
            p,
            Panel {
                normal: [0.8, 0.6, 0.],
                ..p
            },
        ],
        1.,
        Shadow::Cylinder,
        Irradiance {
            watts_m2: 1000.,
            reference_km: None,
        },
        c,
    )
}
fn mixed() -> Conversion {
    let mut c = config(false, vec![(8, 1.), (8, 0.18)], Temperature::Fixed(280.));
    if let Conversion::Regulated {
        array,
        temperatures,
        ..
    } = &mut c
    {
        let mut other = string(vec![(8, 0.3), (8, 1.), (8, 0.7)]);
        other.panel = 1;
        other.count = 2;
        let ch = &mut array.channels[0];
        ch.strings.push(other);
        ch.tracking = 0.94;
        ch.eff = 0.9;
        ch.input = 10.;
        let mut det = channel(true, vec![string(vec![(16, 1.)])]);
        det.amps = 0.25;
        det.output = 6.;
        array.channels.push(det);
        temperatures.extend([Temperature::Node(0), Temperature::Fixed(310.)]);
    }
    c
}

// Frozen on Apple silicon. Different libm implementations can round the
// transcendental functions differently. Keep discrete decisions exact.
fn check(actual: &[f64], expected: &[f64]) {
    assert_eq!(actual.len(), expected.len());
    for (&x, &y) in actual.iter().zip(expected) {
        if cfg!(all(target_os = "macos", target_arch = "aarch64")) {
            assert_eq!(x.to_bits(), y.to_bits());
        } else {
            assert!((x - y).abs() <= 1e-10 * y.abs().max(1.), "{x} vs {y}");
        }
    }
}

#[test]
fn operating_points_and_delivered_power() {
    let mut degraded = config(false, vec![(16, 1.)], Temperature::Node(0));
    if let Conversion::Regulated { reference, .. } = &mut degraded {
        reference.il = 0.0009;
        reference.shunt = 1e6;
        reference.alpha = 0.;
    }
    for (config, want) in [
        (
            config(false, vec![(8, 1.), (8, 0.18)], Temperature::Node(0)),
            &[6.830487627378172, 18.261541987615015, 0.374036739723875][..],
        ),
        (
            config(true, vec![(16, 1.)], Temperature::Fixed(301.)),
            &[10.862307260373074, 28.0, 0.38793954501332406],
        ),
        (
            config(true, vec![(8, 1.), (8, 0.8)], Temperature::Node(0)),
            &[8.70410797388092, 28.0, 0.3108609990671757],
        ),
        (
            mixed(),
            &[
                15.0,
                38.17277746445242,
                0.4904377977114463,
                28.0,
                0.39004456443572205,
            ],
        ),
        (
            degraded,
            &[0.024456753224861783, 38.3339677750554, 0.000637991698860253],
        ),
    ] {
        let mut a = model(config).unwrap();
        let mut evidence = Evidence::default();
        let row = a.evaluate(SAMPLE, Some(&mut evidence)).unwrap();
        assert_eq!(row.total, row.watts);
        assert_eq!(evidence.panels[1].incident_w, 1600.);
        let mut values = vec![row.watts];
        for (v, i) in evidence.operating_points {
            values.extend([v, i]);
        }
        check(&values, want);
    }
}

#[test]
fn ordered_failures_and_retry() {
    let mut c = mixed();
    if let Conversion::Regulated { array, .. } = &mut c {
        array.cell.limit = 950.;
    }
    let missing = Sample {
        temperatures_k: &[],
        ..SAMPLE
    };
    assert_eq!(
        model(c).unwrap().evaluate(missing, None),
        Err(Error::Envelope)
    );
    let mut a = model(mixed()).unwrap();
    assert_eq!(
        a.evaluate(
            Sample {
                position_km: [-2., 0., 0.],
                ..missing
            },
            None
        ),
        Err(Error::MissingTemperature)
    );
    let mut rows = [
        Interval {
            start_s: 0.,
            end_s: 1.,
            sample: SAMPLE,
        },
        Interval {
            start_s: 1.,
            end_s: 2.,
            sample: Sample {
                epoch_s: 1.5,
                temperatures_k: &[Some(406.)],
                ..SAMPLE
            },
        },
    ];
    let replay = a.replay(&rows);
    assert_eq!(
        replay.stop,
        Some(Stop {
            index: 1,
            start_s: 1.,
            reason: Error::Envelope
        })
    );
    rows[1].sample.temperatures_k = SAMPLE.temperatures_k;
    assert_eq!(a.replay(&rows[1..]).rows, replay.rows);
    assert_eq!(replay.rows.len(), 1);
    let mut bad = config(true, vec![(16, 1.)], Temperature::Fixed(99.));
    assert!(matches!(model(bad.clone()), Err(Error::Envelope)));
    if let Conversion::Regulated { array, .. } = &mut bad {
        array.channels[0].strings[0].panel = 2;
    }
    assert!(matches!(model(bad), Err(Error::Configuration)));
}

fn operating() -> e::Layout {
    e::Layout {
        reference: 1361.,
        il: 0.54664,
        i0: 5.4e-12,
        shunt: 900.,
        a: 0.095,
        ..string(vec![(16, 1.)])
    }
}
fn regroup(s: &e::Layout, groups: Vec<(usize, f64)>) -> e::Layout {
    e::Layout {
        groups,
        r: 0.08,
        rs: 0.08,
        count: 2,
        ..*s
    }
}
#[test]
fn conditioned_strings_and_shadow_copy() {
    let clear = operating();
    let shaded = regroup(&clear, vec![(8, 1.), (8, 0.18)]);
    let strings = vec![clear, shaded];
    let regulated = e::Array {
        cell: cell(),
        channels: vec![channel(false, strings.clone())],
    };
    let direct = e::Direct {
        cell: cell(),
        strings,
    };
    let panels = [((1., 0., 0.), 0.)];
    let ray = SAMPLE.sun_direction;
    let watts = regulated.watts(1000., ray, &panels, None).unwrap();
    let mut field = e::Field::default();
    direct.field(1000., ray, &panels, None, &mut field).unwrap();
    let (i, d, d2) = field.current(28.);
    check(
        &[watts, i, d, d2],
        &[
            18.179539984040403,
            0.543436982467199,
            -0.0007308292451987296,
            -0.00042509523302198653,
        ],
    );
    check(
        &field.edges,
        &[
            37.69194150440326,
            36.38894748557192,
            17.967294704963184,
            -1.3821336511617697,
        ],
    );
}
