use orbital_mission_analysis_battery_circuit as circuit;
use orbital_mission_analysis_power_balance as energy;
use orbital_mission_analysis_power_loop::*;
use orbital_mission_analysis_solar::{self as solar, electrical::*};

fn pack() -> circuit::Pack {
    circuit::Pack::new(circuit::Cell {
        z: vec![0., 1.],
        t: vec![263., 320.],
        u: vec![3., 4.],
        entropy: vec![0.001; 2],
        reference: 298.,
        rc: 600.,
        r1: vec![0.05; 2],
        charge: vec![0.1; 4],
        discharge: vec![0.1; 4],
        q: 3600.,
        ns: 1.,
        np: 1.,
        min_v: 3.,
        max_v: 4.,
        charge_a: 1.,
        discharge_a: 1.,
        cw: (273., 320.),
        dw: (270., 310.),
        ec: 1.,
        ed: 1.,
        reserve: 0.599,
    })
    .unwrap()
}

const STORE: energy::Store = energy::Store {
    capacity_wh: 100.,
    reserve_wh: 20.,
    charge_efficiency: 0.9,
    discharge_efficiency: 0.8,
    max_charge_bus_w: None,
    max_discharge_bus_w: None,
};

fn array(regulated: bool) -> solar::Array {
    let conversion = if regulated {
        solar::Conversion::Regulated(Config {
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
            channels: vec![ChannelConfig {
                strings: vec![StringConfig {
                    panel: 0,
                    parallel: 1,
                    groups: [1., 0.18]
                        .map(|transmission| BypassGroup {
                            cells: 8,
                            transmission,
                        })
                        .into(),
                    harness_ohm: 0.08,
                    blocking_v: 0.35,
                    bypass_v: 0.5,
                    temperature: solar::Temperature::Node(0),
                }],
                regulation: Regulation::Tracking {
                    min_v: 0.,
                    max_v: 80.,
                    efficiency: 1.,
                },
                conversion_efficiency: 1.,
                max_input_w: None,
                max_output_w: None,
                max_current_a: None,
            }],
        })
    } else {
        solar::Conversion::Rated(solar::Bus {
            efficiency: 0.8,
            input_limit_w: None,
        })
    };
    solar::Array::new(
        vec![solar::Panel {
            normal: [1., 0., 0.],
            area_m2: 2.,
            effective_m2: 0.5,
        }],
        1.,
        solar::Shadow::Disk {
            solar_radius_km: 1.,
        },
        solar::Irradiance {
            watts_m2: 1000.,
            reference_km: None,
        },
        conversion,
    )
    .unwrap()
}

fn rows() -> [Interval<solar::Sample<'static>>; 4] {
    [0, 1, 2, 3].map(|i| {
        let start_s = i as f64 * 30.;
        Interval {
            start_s,
            end_s: start_s + 30.,
            load_w: Some(10.),
            phase_w: Some(1.),
            temperature_k: Some(if i == 3 { 320. } else { 298. }),
            input: solar::Sample {
                epoch_s: start_s + 15.,
                position_km: [[2., 0., 0.], [-2., 1.02, 0.], [-2., 0., 0.], [-2., 0., 0.]][i],
                sun_direction: [1., 0., 0.],
                sun_position_km: Some([100., 0., 0.]),
                wxyz: [1., 0., 0., 0.],
                temperatures_k: &[Some(301.)],
            },
        }
    })
}

#[test]
fn both_arrays_and_stores_match_separate_histories_and_restart() {
    let pack = pack();
    let cell = circuit::State {
        soc: 0.6,
        ..Default::default()
    };
    let initial = energy::State {
        energy_wh: 20.,
        ..Default::default()
    };
    let rows = rows();
    for regulated in [false, true] {
        let mut source = array(regulated);
        let light = source
            .replay(&rows.map(|r| solar::Interval {
                start_s: r.start_s,
                end_s: r.end_s,
                sample: r.input,
            }))
            .rows;
        assert_eq!(light.len(), 4);
        assert!((light[0].watts - if regulated { 6.830487627378172 } else { 400. }).abs() < 1e-9);
        if !regulated {
            assert!((light[1].watts - 200.24526032685083).abs() < 1e-9);
        }
        assert_eq!(light[2].watts, 0.);
        let direct = [0, 1, 2, 3].map(|i| {
            let r = rows[i];
            energy::Interval {
                start_s: r.start_s,
                end_s: r.end_s,
                generation_w: Some(light[i].watts),
                load_w: r.load_w,
                phase_w: r.phase_w,
            }
        });
        let mut steps = [energy::Step::default(); 4];
        let balance = energy::replay(&STORE, initial, &direct, &mut steps).unwrap();
        let history = circuit::replay(
            &pack,
            cell,
            &[0, 1, 2, 3].map(|i| {
                let r = direct[i];
                circuit::Interval {
                    start_s: r.start_s,
                    end_s: r.end_s,
                    generation_w: r.generation_w,
                    load_w: r.load_w,
                    phase_w: r.phase_w,
                    temperature_k: rows[i].temperature_k,
                }
            }),
        )
        .unwrap();
        for split in 0..=rows.len() {
            let mut a = Replay::new(&STORE, initial);
            let mut b = Replay::new(&pack, cell);
            for part in [&rows[..split], &rows[split..]] {
                a = Replay::resume(&STORE, a.progress());
                b = Replay::resume(&pack, b.progress());
                a.replay(&mut source, part.iter().copied(), |k, _, g, x| {
                    assert_eq!(g.watts.to_bits(), light[k].watts.to_bits());
                    assert_eq!(x, &steps[k]);
                })
                .unwrap();
                b.replay(&mut source, part.iter().copied(), |k, _, g, x| {
                    assert_eq!(g.watts.to_bits(), light[k].watts.to_bits());
                    assert_eq!(x, &history.steps[k]);
                    assert_eq!(x.heat_j.to_bits(), history.steps[k].heat_j.to_bits());
                })
                .unwrap();
            }
            assert_eq!(a.progress().state, balance.state);
            assert_eq!(a.progress().evidence, balance.violations);
            assert_eq!(b.progress().state, history.state);
            assert_eq!(b.progress().evidence, history.violations);
            assert_eq!(b.progress().completed, 4);
        }
    }
}

#[test]
fn rollback_then_retry_preserves_signed_heat_and_first_limits() {
    let pack = pack();
    let mut source = array(true);
    let input = rows();
    let start = circuit::State {
        soc: 0.6,
        heat_j: 42.,
        ..Default::default()
    };
    let mut run = Replay::new(&pack, start);
    let mut first = input[2];
    // A failed thermal solve discards the electrical proposal.
    let heat = {
        let c = run.propose(&mut source, &first).unwrap();
        let j = c.heat_j().unwrap();
        assert!(j < 0., "this cell cools during discharge");
        assert_eq!(j, c.step().heat_j);
        assert_eq!(c.state().heat_j, 42. + j);
        j
    };
    assert_eq!(run.progress().state, start);
    let (_, x) = run.propose(&mut source, &first).unwrap().commit();
    assert_eq!(x.heat_j.to_bits(), heat.to_bits());
    let p = run.progress();
    assert_eq!(p.evidence.reserve, Some((0, 30.)));
    assert_eq!(p.evidence.supply, Some((0, 0.)));
    assert_eq!(p.evidence.capability, Some((0, 0., circuit::Mode::Current)));
    first = input[3];
    first.temperature_k = None;
    assert!(matches!(
        run.propose(&mut source, &first),
        Err(Error::Storage(circuit::Error::MissingTemperature))
    ));
    assert_eq!(p, run.progress());
    let mut resumed = Replay::resume(&pack, p);
    resumed.propose(&mut source, &input[3]).unwrap().commit();
    assert_eq!(resumed.progress().evidence.temperature, Some((1, 0.)));
    let mut whole = Replay::new(&pack, start);
    whole
        .replay(&mut source, input[2..].iter().copied(), |_, _, _, _| {})
        .unwrap();
    assert_eq!(whole.progress(), resumed.progress());
}

#[test]
fn lazy_fault_precedence_and_completed_prefix() {
    let mut source = array(true);
    let mut run = Replay::new(&STORE, energy::State::default());
    run.replay(&mut source, [], |_, _, _, _| panic!()).unwrap();
    let [first, second, ..] = rows();
    let mut bad = second;
    bad.input.temperatures_k = &[];
    bad.load_w = None;
    let mut observed = vec![];
    let rows = [first, bad]
        .into_iter()
        .chain(std::iter::from_fn(|| panic!("read past stop")));
    assert_eq!(
        run.replay(&mut source, rows, |k, _, _, _| observed.push(k)),
        Err(Error::Generation(solar::Error::MissingTemperature))
    );
    assert_eq!(observed, [0]);
    let p = run.progress();
    assert_eq!((p.completed, p.last_end_s), (1, Some(30.)));
    for (row, reason) in [
        (
            Interval {
                start_s: 31.,
                ..bad
            },
            Error::Timeline,
        ),
        (Interval { end_s: 30., ..bad }, Error::Timeline),
        (Interval { end_s: 29., ..bad }, Error::Timeline),
        (
            Interval {
                end_s: f64::NAN,
                ..bad
            },
            Error::Timeline,
        ),
        (
            Interval {
                end_s: 30_f64.next_up(),
                ..bad
            },
            Error::EpochResolution,
        ),
        (
            Interval {
                input: first.input,
                ..bad
            },
            Error::Generation(solar::Error::Timeline),
        ),
        (
            Interval {
                load_w: None,
                ..second
            },
            Error::Storage(energy::Error::UnknownPower),
        ),
        (
            Interval {
                phase_w: None,
                ..second
            },
            Error::Storage(energy::Error::UnknownPower),
        ),
        (
            Interval {
                load_w: Some(f64::NAN),
                ..second
            },
            Error::Storage(energy::Error::InvalidPower),
        ),
        (
            Interval {
                phase_w: Some(-1.),
                ..second
            },
            Error::Storage(energy::Error::InvalidPower),
        ),
    ] {
        assert_eq!(run.propose(&mut source, &row).err(), Some(reason));
        assert_eq!(run.progress(), p);
    }
}

#[derive(Default)]
struct Table(usize);
impl Generation<Option<f64>> for Table {
    type Error = ();
    type Reading = f64;
    fn generate(&mut self, _: Span, w: &Option<f64>) -> Result<f64, ()> {
        w.ok_or(())
    }
    fn watts(w: &f64) -> f64 {
        *w
    }
    fn commit(&mut self, _: Span, _: &f64) {
        self.0 += 1;
    }
}

struct Capacitor;
impl Storage for Capacitor {
    type State = f64;
    type Step = f64;
    type Error = ();
    type Evidence = ();
    fn step(&self, j: f64, f: Forcing) -> Result<f64, ()> {
        Ok((j + f.net_w().ok_or(())? * f.span.duration_s()).clamp(0., 1e6))
    }
    fn state(j: &f64) -> f64 {
        *j
    }
}

#[test]
fn replaceable_models_commit_only_successes_and_preserve_load_order() {
    let mut source = Table::default();
    let mut row = Interval {
        start_s: 0.,
        end_s: 1800.,
        input: Some(400.),
        load_w: Some(100.),
        phase_w: Some(50.),
        temperature_k: None,
    };
    let mut cap = Replay::new(&Capacitor, 0.);
    {
        let _discard = cap.propose(&mut source, &row).unwrap();
    }
    assert_eq!(source.0, 0);
    assert!(
        cap.propose(
            &mut source,
            &Interval {
                load_w: None,
                ..row
            }
        )
        .is_err()
    );
    assert_eq!(source.0, 0);
    cap.propose(&mut source, &row).unwrap().commit();
    assert_eq!(cap.progress().state, 450000.);
    assert_eq!(source.0, 1);
    let state = energy::State {
        energy_wh: 90.,
        ..Default::default()
    };
    let mut run = Replay::new(&STORE, state);
    let c = run.propose(&mut source, &row).unwrap();
    assert_eq!(c.heat_j(), None);
    let (_, x) = c.commit();
    assert_eq!((x.raw_wh, x.state.energy_wh), (202.5, 100.));
    assert_eq!(x.state.curtailed_wh, 102.5 / 0.9);
    let limited = energy::Store {
        max_charge_bus_w: Some(10.),
        max_discharge_bus_w: Some(80.),
        ..STORE
    };
    let mut run = Replay::new(&limited, state);
    let (_, x) = run.propose(&mut source, &row).unwrap().commit();
    assert_eq!(x.state.energy_wh, 94.5);
    row.input = Some(0.);
    for i in [1, 2] {
        row.start_s = row.end_s;
        row.end_s += 3600.;
        let (_, x) = run.propose(&mut source, &row).unwrap().commit();
        assert_eq!(x.battery_w, -100.);
        assert_eq!(x.discharge_margin_w, Some(-70.));
        assert_eq!(run.progress().completed, i + 1);
    }
    assert_eq!(run.progress().evidence.discharge, Some((1, 0.)));
    assert_eq!(run.progress().evidence.reserve, Some((1, 2682.)));
    assert_eq!(run.progress().evidence.supply, Some((1, 3402.)));
    assert_eq!(source.0, 5);
    let tiny = 1e-17;
    row.input = Some(1.);
    row.load_w = Some(1.);
    row.phase_w = Some(tiny);
    assert_eq!(
        run.propose(
            &mut source,
            &Interval {
                start_s: row.end_s,
                end_s: row.end_s + 1.,
                ..row
            }
        )
        .unwrap()
        .step()
        .net_w,
        -tiny
    );
}

#[test]
fn previewed_heater_is_charged_once() {
    let ideal = energy::Store {
        charge_efficiency: 1.,
        discharge_efficiency: 1.,
        ..STORE
    };
    let initial = energy::State {
        energy_wh: 50.,
        ..Default::default()
    };
    let mut run = Replay::new(&ideal, initial);
    let mut source = Table::default();
    let row = Interval {
        start_s: 10.,
        end_s: 110.,
        input: Some(12.),
        load_w: Some(10. + 5.),
        phase_w: Some(2.),
        temperature_k: None,
    };
    let (_, step) = run.propose(&mut source, &row).unwrap().commit();
    assert_eq!(step.net_w, -5.);
    assert_eq!(step.state.energy_wh, 50. - 500. / 3600.);
}
