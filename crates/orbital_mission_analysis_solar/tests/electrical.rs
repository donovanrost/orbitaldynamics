use orbital_mission_analysis_solar::{electrical as e, *};

const SAMPLE: Sample<'static> = Sample {
    epoch_s: 0.5,
    position_km: [2., 0., 0.],
    sun_direction: [1., 0., 0.],
    sun_position_km: None,
    wxyz: [1., 0., 0., 0.],
    temperatures_k: &[Some(301.)],
};

fn optics() -> e::Optics {
    e::Optics {
        iam_b: 0.035,
        transmission: 1.,
        max_group_w_m2: 1700.,
    }
}
fn string(groups: Vec<(usize, f64)>, temperature: Temperature) -> e::StringConfig {
    e::StringConfig {
        panel: 0,
        parallel: 1,
        groups: groups
            .into_iter()
            .map(|(cells, transmission)| e::BypassGroup {
                cells,
                transmission,
            })
            .collect(),
        harness_ohm: 0.08,
        blocking_v: 0.35,
        bypass_v: 0.5,
        temperature,
    }
}
fn channel(fixed: bool, string: e::StringConfig) -> e::ChannelConfig {
    let regulation = if fixed {
        e::Regulation::Fixed { bus_v: 28. }
    } else {
        e::Regulation::Tracking {
            min_v: 0.,
            max_v: 80.,
            efficiency: 1.,
        }
    };
    e::ChannelConfig {
        regulation,
        conversion_efficiency: 1.,
        max_input_w: None,
        max_output_w: None,
        max_current_a: None,
        strings: vec![string],
    }
}
fn config(fixed: bool, groups: Vec<(usize, f64)>, temp: Temperature) -> e::Config {
    e::Config {
        optics: optics(),
        channels: vec![channel(fixed, string(groups, temp))],
        cell: e::CellReference {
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
    }
}
fn model(c: e::Config) -> Result<Array, Error> {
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
        Conversion::Regulated(c),
    )
}
fn mixed() -> e::Config {
    let mut c = config(
        false,
        vec![(8, 1.), (8, 0.18)],
        Temperature::Fixed { kelvin: 280. },
    );
    let mut other = string(vec![(8, 0.3), (8, 1.), (8, 0.7)], Temperature::Node(0));
    other.panel = 1;
    other.parallel = 2;
    let ch = &mut c.channels[0];
    ch.strings.push(other);
    ch.regulation = e::Regulation::Tracking {
        min_v: 0.,
        max_v: 80.,
        efficiency: 0.94,
    };
    ch.conversion_efficiency = 0.9;
    ch.max_input_w = Some(10.);
    let mut det = channel(
        true,
        string(vec![(16, 1.)], Temperature::Fixed { kelvin: 310. }),
    );
    det.max_current_a = Some(0.25);
    det.max_output_w = Some(6.);
    c.channels.push(det);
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
    degraded.cell.photocurrent_a = 0.0009;
    degraded.cell.shunt_ohm = 1e6;
    degraded.cell.photocurrent_a_per_k = 0.;
    for (config, want) in [
        (
            config(false, vec![(8, 1.), (8, 0.18)], Temperature::Node(0)),
            &[6.830487627378172, 18.261541987615015, 0.374036739723875][..],
        ),
        (
            config(true, vec![(16, 1.)], Temperature::Fixed { kelvin: 301. }),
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
    c.optics.max_group_w_m2 = 950.;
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
    let mut bad = config(true, vec![(16, 1.)], Temperature::Fixed { kelvin: 99. });
    assert!(matches!(model(bad.clone()), Err(Error::Envelope)));
    bad.channels[0].strings[0].panel = 2;
    assert!(matches!(model(bad), Err(Error::Configuration)));
}

fn operating() -> e::OperatingString {
    e::OperatingString {
        panel: 0,
        parallel: 1,
        groups: vec![(16, 1.)],
        string_series_ohm: 1.36,
        cell_series_ohm: 0.,
        blocking_v: 0.35,
        bypass_v: 0.5,
        junction: e::Junction {
            reference_w_m2: 1361.,
            photocurrent_a: 0.54664,
            saturation_current_a: 5.4e-12,
            shunt_ohm: 900.,
            modified_ideality_v: 0.095,
        },
    }
}
#[test]
fn conditioned_strings_and_shadow_copy() {
    let base = e::Direct::from_operating(optics(), vec![operating()]);
    let clear = &base.strings().layouts()[0];
    let mut direct = base.clone();
    let mut regulated = e::Prepared::from_operating(
        optics(),
        vec![e::OperatingChannel {
            min_v: 0.,
            max_v: 80.,
            tracking_efficiency: 1.,
            conversion_efficiency: 1.,
            max_input_w: 1e15,
            max_output_w: 1e15,
            max_current_a: 1e15,
            strings: vec![operating()],
        }],
    );
    for out in [
        direct.strings_mut(),
        regulated.channels_mut().next().unwrap(),
    ] {
        out.regroup(clear, 2, vec![(8, 1.), (8, 0.18)], 0.08, 0.08);
    }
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

#[test]
fn uniform_regroup_uses_original_harness_and_recycles_masks() {
    let base = e::Direct::from_operating(optics(), vec![operating()]);
    let clear = &base.strings().layouts()[0];
    let mut shaded = base.clone();
    let mut pool = Vec::new();
    let mut field = e::Field::default();
    let panels = [((1., 0., 0.), 0.)];
    let current = |array: &e::Direct, field: &mut e::Field| {
        array
            .field(1000., SAMPLE.sun_direction, &panels, None, field)
            .unwrap();
        field.current(28.)
    };
    let expected = current(&base, &mut field);
    for _ in 0..2 {
        let out = shaded.strings_mut();
        out.recycle(&mut pool);
        let mut groups = pool.pop().unwrap();
        groups.clone_from_slice(clear.groups());
        out.regroup(clear, 1, groups, 0.08, 0.08);
        assert_eq!(current(&shaded, &mut field), expected);
    }
}

#[test]
fn all_wiring_is_checked_before_temperature_translation() {
    let mut c = mixed();
    c.channels[0].strings[0].temperature = Temperature::Fixed { kelvin: 99. };
    c.channels[1].strings[0].harness_ohm = 204900.;
    assert!(matches!(model(c), Err(Error::Configuration)));
}

#[test]
fn conditioned_input_defers_bad_groups_to_field_evaluation() {
    let mut s = operating();
    s.groups.clear();
    let direct = e::Direct::from_operating(optics(), vec![s]);
    assert_eq!(
        direct.field(
            1000.,
            SAMPLE.sun_direction,
            &[((1., 0., 0.), 0.)],
            None,
            &mut e::Field::default()
        ),
        None
    );
}
