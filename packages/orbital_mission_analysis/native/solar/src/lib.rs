//! Decode one model and a bounded, native-endian midpoint block per call.
use orbital_mission_analysis_solar::{
    electrical::*, Array as Solar, Bus, Conversion, Evidence, Irradiance, Panel, Regime, Sample,
    Shadow, Temperature,
};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};
type Triple = (f64, f64, f64);
type WirePanel = (Triple, f64, f64);
type StringSpec = (usize, usize, Vec<(usize, f64)>, Triple, Option<usize>, f64);
type WireChannel = ((f64, f64, f64, f64), (f64, f64, f64), Vec<StringSpec>);
type Electrical = (
    Triple,
    Triple,
    (f64, f64, f64, f64, f64),
    Triple,
    Vec<WireChannel>,
);
type Model = (
    f64,
    Option<f64>,
    f64,
    Option<f64>,
    Vec<WirePanel>,
    (f64, Option<f64>),
    Option<Electrical>,
);
fn prepare(
    (body, radius, watts_m2, reference_km, panels, (efficiency, input_limit_w), electrical): Model,
) -> NifResult<Solar> {
    let panels = panels
        .into_iter()
        .map(|(n, area_m2, effective_m2)| Panel {
            normal: n.into(),
            area_m2,
            effective_m2,
        })
        .collect();
    let conversion = if let Some((
        (b, optical, limit),
        (kelvin, min_k, max_k),
        (il, voc, a, shunt, series_ohm),
        (alpha, beta, ref_flux),
        channels,
    )) = electrical
    {
        let cell = CellReference {
            reference_k: kelvin,
            min_k,
            max_k,
            photocurrent_a: il,
            open_circuit_v: voc,
            modified_ideality_v: a,
            shunt_ohm: shunt,
            series_ohm,
            photocurrent_a_per_k: alpha,
            open_circuit_v_per_k: beta,
            reference_w_m2: ref_flux,
        };
        let channels = channels
            .into_iter()
            .map(
                |((lo, hi, tracking, eff), (input, output, amps), strings)| {
                    let strings = strings
                        .into_iter()
                        .map(
                            |(
                                panel,
                                parallel,
                                groups,
                                (harness_ohm, blocking_v, bypass_v),
                                node,
                                kelvin,
                            )| StringConfig {
                                panel,
                                parallel,
                                groups: groups
                                    .into_iter()
                                    .map(|(cells, transmission)| BypassGroup {
                                        cells,
                                        transmission,
                                    })
                                    .collect(),
                                harness_ohm,
                                blocking_v,
                                bypass_v,
                                temperature: node
                                    .map_or(Temperature::Fixed { kelvin }, Temperature::Node),
                            },
                        )
                        .collect();
                    ChannelConfig {
                        regulation: if lo == hi {
                            Regulation::Fixed { bus_v: lo }
                        } else {
                            Regulation::Tracking {
                                min_v: lo,
                                max_v: hi,
                                efficiency: tracking,
                            }
                        },
                        conversion_efficiency: eff,
                        max_input_w: Some(input),
                        max_output_w: Some(output),
                        max_current_a: Some(amps),
                        strings,
                    }
                },
            )
            .collect();
        Conversion::Regulated(Config {
            cell,
            optics: Optics {
                iam_b: b,
                transmission: optical,
                max_group_w_m2: limit,
            },
            channels,
        })
    } else {
        Conversion::Rated(Bus {
            efficiency,
            input_limit_w,
        })
    };
    let shadow = radius.map_or(Shadow::Cylinder, |solar_radius_km| Shadow::Disk {
        solar_radius_km,
    });
    Solar::new(
        panels,
        body,
        shadow,
        Irradiance {
            watts_m2,
            reference_km,
        },
        conversion,
    )
    .map_err(|_| Error::BadArg)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn points<'a>(
    env: Env<'a>,
    model: Model,
    data: Binary<'a>,
    nodes: usize,
    details: bool,
) -> NifResult<Binary<'a>> {
    if nodes > 16 {
        return Err(Error::BadArg);
    }
    let stride = (15 + nodes) * 8;
    if !data.len().is_multiple_of(stride) || data.len() > stride * 512 {
        return Err(Error::BadArg);
    }
    let width = if details {
        8 + 6 * model.4.len() + 2 * model.6.as_ref().map_or(0, |e| e.4.len())
    } else {
        1
    };
    let mut array = prepare(model)?;
    let mut out = OwnedBinary::new(data.len() / stride * width * 8).ok_or(Error::BadArg)?;
    let mut evidence = Evidence::default();
    let mut written = 0;
    for row in data.chunks_exact(stride) {
        let words = row.as_chunks::<8>().0;
        let get = |i: usize| f64::from_ne_bytes(words[i]);
        let mut temperatures = [None; 16];
        for (i, t) in temperatures[..nodes].iter_mut().enumerate() {
            let k = get(i + 15);
            *t = (k != -1.).then_some(k)
        }
        let sample = Sample {
            epoch_s: get(0),
            position_km: [get(1), get(2), get(3)],
            sun_direction: [get(4), get(5), get(6)],
            sun_position_km: (get(7) == 1.).then(|| [get(8), get(9), get(10)]),
            wxyz: [get(11), get(12), get(13), get(14)],
            temperatures_k: &temperatures[..nodes],
        };
        // A short result asks OTP to report the first rejected row with its original terms.
        let Ok(reading) = array.evaluate(sample, details.then_some(&mut evidence)) else {
            break;
        };
        let mut emit = |v: f64| {
            out[written..written + 8].copy_from_slice(&v.to_ne_bytes());
            written += 8;
        };
        emit(reading.watts);
        if details {
            let l = reading.light;
            emit(reading.total);
            emit(l.visible);
            emit(match l.regime {
                Regime::None => 0.,
                Regime::Umbra => 1.,
                Regime::Antumbra => 2.,
                Regime::Penumbra => 3.,
            });
            emit(l.margin_km);
            for v in l.ray {
                emit(v)
            }
            for p in &evidence.panels {
                for v in p.normal {
                    emit(v)
                }
                emit(p.cosine);
                emit(p.incident_w);
                emit(p.watts)
            }
            for &(v, i) in &evidence.operating_points {
                emit(v);
                emit(i)
            }
        }
    }
    if written != out.len() && !out.realloc(written) {
        return Err(Error::BadArg);
    }
    Ok(out.release(env))
}
rustler::init!("Elixir.Orbital.MissionAnalysis.Resource.Generation.SolarArray.Native");

#[test]
fn body_radius_precedes_optional_source_radius() {
    let sample = Sample {
        epoch_s: 0.,
        position_km: [2., 0., 0.],
        sun_direction: [1., 0., 0.],
        sun_position_km: None,
        wxyz: [1., 0., 0., 0.],
        temperatures_k: &[],
    };
    let model = |radius| {
        prepare((
            1.,
            radius,
            1000.,
            None,
            vec![((1., 0., 0.), 2., 0.5)],
            (0.8, None),
            None,
        ))
        .unwrap()
    };
    assert_eq!(model(None).evaluate(sample, None).unwrap().watts, 400.);
    let mut disk = model(Some(5.));
    assert!(matches!(
        disk.evaluate(sample, None),
        Err(orbital_mission_analysis_solar::Error::MissingSun)
    ));
    assert_eq!(
        disk.evaluate(
            Sample {
                sun_position_km: Some([100., 0., 0.]),
                ..sample
            },
            None
        )
        .unwrap()
        .watts,
        400.
    );
}
