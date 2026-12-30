use orbital_mission_analysis_thermal::{Failure, Forcing, Heater, Network, Node, Row};

fn main() -> Result<(), Failure> {
    let node = Node {
        capacity_j_k: 100.,
        conductance_w_k: 0.,
        sink_k: 0.,
        survival_k: [150., 500.],
        operating_k: [200., 310.],
    };
    let strip = Heater {
        node: 0,
        on_k: 280.,
        off_k: 285.,
        power_w: 10.,
    };
    let mut net = Network::new(vec![node; 2], vec![], vec![strip], 1e-5, 1024)?;
    let initial = net.initial(0., vec![280.; 2], vec![false])?;
    let idle = [
        Forcing::default(),
        Forcing {
            operating: true,
            ..Forcing::default()
        },
    ];
    let pulse = [
        Forcing {
            heat_w: 5.,
            ..idle[0]
        },
        idle[1],
    ];
    let rows = [
        Row {
            start_s: 0.,
            end_s: 20.,
            enabled: &[true],
            forcing: Some(&idle),
        },
        Row {
            start_s: 20.,
            end_s: 30.,
            enabled: &[false],
            forcing: Some(&idle),
        },
        Row {
            start_s: 30.,
            end_s: 60.,
            enabled: &[true],
            forcing: Some(&idle),
        },
        Row {
            start_s: 60.,
            end_s: 70.,
            enabled: &[true],
            forcing: Some(&pulse),
        },
    ];
    let mut state = initial.clone();
    let mut delta_wh = 0.;
    for (r, expected) in rows.iter().zip([282., 282., 285., 285.5]) {
        let decision = net.preview(&state, r.end_s, r.enabled)?;
        let candidate_wh = delta_wh - decision.load_w * (r.end_s - r.start_s) / 3600.;
        let report = net.advance(&mut state, *r)?;
        assert_eq!(report.decision, decision);
        assert_eq!(report.temperatures_k, [expected, 280.]);
        assert_eq!(report.residual_j, 0.);
        delta_wh = candidate_wh;
    }
    assert_eq!(state.heater_energy_j, 500.);
    assert!((delta_wh + 500. / 3600.).abs() < 1e-15);
    let all = net.replay(initial.clone(), &rows);
    let first = net.replay(initial, &rows[..2]);
    let rest = net.replay(first.terminal, &rows[2..]);
    assert_eq!(all.stop, None);
    assert_eq!(all.terminal, state);
    assert_eq!(rest.terminal, state);
    assert_eq!(all.reports, [first.reports, rest.reports].concat());
    println!(
        "Final {:?} K, heater {} J, store {delta_wh} Wh",
        state.temperatures_k, state.heater_energy_j
    );
    Ok(())
}
