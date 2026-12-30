use super::*;
use orbital_mission_analysis_power_balance as energy;
use orbital_mission_analysis_power_loop::Supplied;

#[test]
fn histories_and_conservation() {
    for case in cases() {
        let data = inputs(case);
        let mut h = History::new(case);
        run(case, &mut h, &data).unwrap();
        assert_eq!(h.first.map_or("none", |e| e.check), case.expected);
        if let Some(e) = h.first {
            assert!(e.margin < 0.);
        }
        if case.required > 0. {
            let event = h.first.unwrap();
            assert_eq!((event.epoch, event.margin), (8., -2.));
        }
        let mut start_k = 298.;
        let mut negative = false;
        for (i, (report, row)) in h.rows.iter().enumerate() {
            let step = report.storage;
            let heat = &report.thermal;
            let heater = if i < 4 { 0.5 } else { 0. };
            assert_eq!(heat.decision.load_w, heater);
            assert_eq!(step.temperature_k, start_k);
            assert_eq!(step.net_w, (report.generation.watts - (1. + heater)) - 0.25);
            assert_eq!(report.generation.watts == 0., row.start >= case.eclipse);
            negative |= step.heat_j < 0.;
            let input = (1. + heater) * STEP + step.heat_j;
            assert!((heat.input_j - input).abs() < 1e-12);
            assert_eq!(heat.rejected_j, 0.);
            assert!((100. * (heat.temperatures_k[0] - start_k) - input).abs() < 1e-9);
            assert!(heat.residual_j.abs() < 1e-9);
            start_k = heat.temperatures_k[0];
            let s = row.state;
            let out = s.downlinked + s.delivery.map_or(0., |d| d.delivered);
            assert_eq!(s.stored, 8. + s.written - out);
            assert_eq!(s.stored, 8. + s.generated - s.lost - out);
            assert_eq!(s.stored, if case.required > 0. { 0. } else { 8. + row.end });
        }
        assert!(negative);
        assert_ne!(h.rows[0].0.generation.watts, h.rows[1].0.generation.watts);
        assert_eq!(h.thermal.heater_energy_j, 20.);
        for split in [1, 3, 5, 9] {
            let mut resumed = History::new(case);
            run(case, &mut resumed, &data[..split]).unwrap();
            run(case, &mut resumed, &data[split..]).unwrap();
            assert_eq!(resumed, h);
        }
    }
}

#[test]
fn missing_invalid_and_corrected_retry() {
    let case = cases().next().unwrap();
    let mut full = History::new(case);
    let data = inputs(case);
    run(case, &mut full, &data).unwrap();
    let mut prefix = History::new(case);
    run(case, &mut prefix, &data[..3]).unwrap();
    for bad in [None, Some(f64::NAN)] {
        let mut corrupt = data;
        corrupt[3].heat_w = bad;
        let mut h = History::new(case);
        let Stop::Pair(err) = run(case, &mut h, &corrupt).unwrap_err() else {
            panic!()
        };
        assert_eq!((err.index, err.start_s), (3, 30.));
        assert_eq!(
            err.cause,
            coupled::Cause::Thermal(if bad.is_none() {
                thermal::Failure::Missing
            } else {
                thermal::Failure::Invalid
            })
        );
        assert_eq!(h, prefix);
        run(case, &mut h, &data[3..]).unwrap();
        assert_eq!(h, full);
    }
    let mut h = History::new(case);
    let mut bad = data;
    bad[3].traffic = Some(-1.);
    assert!(matches!(
        run(case, &mut h, &bad),
        Err(Stop::InvalidTraffic(_))
    ));
    assert!(h.rows.is_empty());
    bad[3].traffic = None;
    assert_eq!(run(case, &mut h, &bad), Err(Stop::UnknownTraffic(3)));
    assert_eq!(h, prefix);
}

#[test]
fn event_ties_use_component_priority_then_node_id() {
    let mut h = History::new(cases().next().unwrap());
    for component in ["recorder", "wing", "bus", "battery"] {
        h.observe(Event {
            epoch: 10.,
            component,
            check: "test",
            margin: -1.,
            unit: "test",
        });
        assert_eq!(h.first.unwrap().component, component);
    }
}

fn heater_case(edges: &[f64]) -> (f64, f64, f64) {
    let store = energy::Store {
        capacity_wh: 100.,
        reserve_wh: 0.,
        charge_efficiency: 1.,
        discharge_efficiency: 1.,
        max_charge_bus_w: None,
        max_discharge_bus_w: None,
    };
    let mut power = Replay::new(
        &store,
        energy::State {
            energy_wh: 50.,
            ..Default::default()
        },
    );
    let node = thermal::Node {
        capacity_j_k: 100.,
        conductance_w_k: 0.,
        sink_k: 0.,
        survival_k: [150., 500.],
        operating_k: [200., 310.],
    };
    let heater = thermal::Heater {
        node: 0,
        on_k: 280.,
        off_k: 282.,
        power_w: 5.,
    };
    let mut net = thermal::Network::new(vec![node], vec![], vec![heater], 1e-5, 128).unwrap();
    let mut state = net.initial(0., vec![280.], vec![false]).unwrap();
    for pair in edges.windows(2) {
        let electrical = Interval {
            start_s: pair[0],
            end_s: pair[1],
            input: Some(3.),
            load_w: Some(2.),
            phase_w: Some(1.),
            temperature_k: None,
        };
        let heat = [thermal::Forcing::default()];
        let row = thermal::Row {
            start_s: pair[0],
            end_s: pair[1],
            forcing: Some(&heat),
            enabled: &[true],
        };
        coupled::advance(
            &mut power,
            &mut Supplied,
            &mut net,
            &mut state,
            electrical,
            row,
            None,
        )
        .unwrap();
    }
    let s = power.progress().state;
    assert_eq!((s.curtailed_wh, s.unserved_wh), (0., 0.));
    (
        state.heater_energy_j,
        state.temperatures_k[0],
        50. - s.energy_wh,
    )
}

#[test]
fn inserting_a_switch_sample_changes_the_experiment() {
    for (grid, joules) in [(&[0., 100.][..], 500.), (&[0., 50., 100.][..], 250.)] {
        let (heat, k, wh) = heater_case(grid);
        assert_eq!(heat, joules);
        assert_eq!(k, 280. + joules / 100.);
        assert!((wh - joules / 3600.).abs() < 1e-12);
    }
}

// Frozen from the independent scalar ground path. No reference value is
// passed to the simulated spacecraft.
#[test]
fn compare_ground_history() {
    for case in cases() {
        let mut h = History::new(case);
        run(case, &mut h, &inputs(case)).unwrap();
        let light = if case.eclipse < 100. {
            "eclipse"
        } else {
            "nominal"
        };
        let mut reference = include_str!("reference.txt")
            .lines()
            .filter(|s| s.starts_with(light));
        for (r, row) in h.rows {
            let mut fields = reference.next().unwrap().split_whitespace().skip(1);
            let x = r.storage.state;
            for (actual, abs) in [
                (row.start, 0.),
                (r.generation.watts, 1e-9),
                (x.soc, 1e-12),
                (x.polarization_v, 1e-12),
                (x.heat_j, 1e-12),
                (r.thermal.temperatures_k[0], 1e-12),
            ] {
                let expected = fields.next().unwrap().parse::<f64>().unwrap();
                assert!((actual - expected).abs() <= abs + 1e-12 * expected.abs());
            }
            assert_eq!(
                r.thermal.decision.latches[0],
                fields.next().unwrap() == "true"
            );
        }
        assert_eq!(reference.next(), None);
    }
}
