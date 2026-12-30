use orbital_mission_analysis_solar::*;

const PANEL: Panel = Panel {
    normal: [1., 0., 0.],
    area_m2: 2.,
    effective_m2: 0.5,
};
const FLUX: Irradiance = Irradiance {
    watts_m2: 1000.,
    reference_km: None,
};
const BUS: Bus = Bus {
    efficiency: 0.8,
    input_limit_w: None,
};
const SAMPLE: Sample<'static> = Sample {
    epoch_s: 0.5,
    position_km: [2., 0., 0.],
    sun_direction: [1., 0., 0.],
    sun_position_km: Some([100., 0., 0.]),
    wxyz: [1., 0., 0., 0.],
    temperatures_k: &[],
};
fn rated(shadow: Shadow, flux: Irradiance, bus: Bus) -> Array {
    Array::new(vec![PANEL], 1., shadow, flux, Conversion::Rated(bus)).unwrap()
}
#[test]
fn one_sided_projection_distance_and_clipping() {
    let mut a = rated(Shadow::Cylinder, FLUX, BUS);
    let mut evidence = Evidence::default();
    for (wxyz, cosine) in [
        ([1., 0., 0., 0.], 1.),
        ([0., 0., 0., 1.], -1.),
        ([0.5, 0.5, 0.5, 0.5], 0.),
    ] {
        let out = a
            .evaluate(Sample { wxyz, ..SAMPLE }, Some(&mut evidence))
            .unwrap();
        assert_eq!(evidence.panels[0].cosine, cosine);
        assert_eq!(out.watts, 400. * cosine.max(0.));
    }
    let flux = Irradiance {
        reference_km: Some(196.),
        ..FLUX
    };
    assert_eq!(
        rated(Shadow::Cylinder, flux, BUS)
            .evaluate(SAMPLE, None)
            .unwrap()
            .watts,
        1600.
    );
    let bus = Bus {
        input_limit_w: Some(550.),
        ..BUS
    };
    let mut a = Array::new(
        vec![PANEL, PANEL],
        1.,
        Shadow::Cylinder,
        FLUX,
        Conversion::Rated(bus),
    )
    .unwrap();
    let out = a.evaluate(SAMPLE, None).unwrap();
    assert_eq!((out.total, out.watts), (1000., 440.));
    assert_eq!(
        a.evaluate(
            Sample {
                position_km: [-2., 1., 0.],
                ..SAMPLE
            },
            None
        )
        .unwrap()
        .light
        .margin_km,
        0.
    );
}
#[test]
fn depth_order_and_nonphysical_values() {
    let disk = Shadow::Disk {
        solar_radius_km: 1.,
    };
    let mut a = rated(disk, FLUX, BUS);
    for (r, sun, reason) in [
        (1., 100., Error::Inside),
        (50., 100., Error::Depth),
        (10., 1., Error::Overlap),
        (2., f64::NAN, Error::InvalidVector),
    ] {
        assert_eq!(
            a.evaluate(
                Sample {
                    position_km: [r, 0., 0.],
                    sun_position_km: Some([sun, 0., 0.]),
                    ..SAMPLE
                },
                None
            ),
            Err(reason)
        );
    }
    let behind = a
        .evaluate(
            Sample {
                position_km: [80., 0., 0.],
                ..SAMPLE
            },
            None,
        )
        .unwrap();
    assert_eq!(behind.watts, 400.);
    let mut a = rated(
        Shadow::Cylinder,
        Irradiance {
            reference_km: Some(1e10),
            ..FLUX
        },
        BUS,
    );
    assert_eq!(a.evaluate(SAMPLE, None), Err(Error::Power));
    assert_eq!(Error::Power.status(), Status::Infeasible);
    assert_eq!(
        a.evaluate(
            Sample {
                sun_position_km: Some(SAMPLE.position_km),
                ..SAMPLE
            },
            None
        ),
        Err(Error::Range)
    );
    assert!(Array::new(vec![PANEL; 33], 1., disk, FLUX, Conversion::Rated(BUS)).is_err());
    assert!(Array::new(
        vec![Panel {
            normal: [0.; 3],
            ..PANEL
        }],
        1.,
        disk,
        FLUX,
        Conversion::Rated(BUS)
    )
    .is_err());
}
#[test]
fn no_extrapolation_or_implicit_gap_filling() {
    let mut a = rated(
        Shadow::Disk {
            solar_radius_km: 1.,
        },
        FLUX,
        BUS,
    );
    let first = Interval {
        start_s: 0.,
        end_s: 1.,
        sample: SAMPLE,
    };
    let second = Interval {
        start_s: 1.,
        end_s: 2.,
        sample: Sample {
            epoch_s: 1.5,
            ..SAMPLE
        },
    };
    for (row, reason) in [
        (
            Interval {
                sample: SAMPLE,
                ..second
            },
            Error::Timeline,
        ),
        (
            Interval {
                start_s: 1.1,
                ..second
            },
            Error::Timeline,
        ),
        (
            Interval {
                end_s: 1f64.next_up(),
                ..second
            },
            Error::EpochResolution,
        ),
        (
            Interval {
                sample: Sample {
                    sun_position_km: None,
                    ..second.sample
                },
                ..second
            },
            Error::MissingSun,
        ),
    ] {
        let out = a.replay(&[first, row, second]);
        assert_eq!(out.rows, a.replay(&[first]).rows);
        assert_eq!(
            out.stop,
            Some(Stop {
                index: 1,
                start_s: row.start_s,
                reason
            })
        );
    }
    let full = a.replay(&[first, second]);
    assert_eq!(full.rows.len(), 2);
    assert_eq!(full.rows[1..], a.replay(&[second]).rows);
}
