use orbital_mission_analysis_battery_circuit as circuit;
use orbital_mission_analysis_power_balance as energy;

fn main() {
    let store = energy::Store {
        capacity_wh: 100.,
        reserve_wh: 20.,
        charge_efficiency: 0.9,
        discharge_efficiency: 0.8,
        max_charge_bus_w: None,
        max_discharge_bus_w: None,
    };
    let initial = energy::State {
        energy_wh: 50.,
        ..Default::default()
    };
    let rows = [
        (0., 1800., 30., 10.),
        (1800., 5400., 0., 40.),
        (5400., 9000., 0., 40.),
        (9000., 12600., 200., 0.),
    ]
    .map(|(start_s, end_s, g, l)| energy::Interval {
        start_s,
        end_s,
        generation_w: Some(g),
        load_w: Some(l),
        phase_w: Some(0.),
    });
    let mut out = [energy::Step::default(); 4];
    let done = energy::replay(&store, initial, &rows, &mut out).unwrap();
    assert_eq!(out.map(|x| x.state.energy_wh), [59., 9., 0., 100.]);
    let (k, offset) = done.violations.reserve.unwrap();
    assert_eq!(rows[k].start_s + offset, 4608.);
    assert_eq!(out[1].reserve_margin_wh, -11.);
    assert_eq!(out[2].supply_margin_wh, -41.);
    assert!((done.state.unserved_wh - 32.8).abs() < 1e-12);
    assert!((done.state.curtailed_wh - 80. / 0.9).abs() < 1e-12);

    let pack = circuit::Pack::new(circuit::Cell {
        z: vec![0., 1.],
        t: vec![263., 298., 320.],
        u: vec![3., 4.],
        entropy: vec![0.; 2],
        reference: 298.,
        rc: 600.,
        r1: vec![0.1, 0.05, 0.05],
        charge: vec![0.3, 0.3, 0.1, 0.1, 0.1, 0.1],
        discharge: vec![0.3, 0.3, 0.1, 0.1, 0.1, 0.1],
        q: 3600.,
        ns: 1.,
        np: 1.,
        min_v: 3.,
        max_v: 4.,
        charge_a: 1.,
        discharge_a: 1.,
        cw: (273., 320.),
        dw: (263., 320.),
        ec: 1.,
        ed: 1.,
        reserve: 0.,
    })
    .unwrap();
    let cell = circuit::State {
        soc: 0.6,
        ..Default::default()
    };
    let drive = [circuit::Interval {
        start_s: 0.,
        end_s: 30.,
        generation_w: Some(0.),
        load_w: Some(10.),
        phase_w: Some(0.),
        temperature_k: Some(298.),
    }];
    let trace = circuit::replay(&pack, cell, &drive).unwrap();
    assert_eq!(
        trace.violations.capability,
        Some((0, 0., circuit::Mode::Current))
    );
    assert_eq!(trace.violations.supply, Some((0, 0.)));
    assert!((trace.state.polarization_v - 0.05 * (1. - (-1_f64).exp())).abs() < 1e-12);
    assert!((trace.state.soc - (0.6 - 30. / 3600.)).abs() < 1e-12);
    println!("energy {:?}, circuit {:?}", done, trace);
}
