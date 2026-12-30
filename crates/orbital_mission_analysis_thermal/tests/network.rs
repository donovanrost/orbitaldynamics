use orbital_mission_analysis_thermal::*;

fn node() -> Node {
    Node {
        capacity_j_k: 100.,
        conductance_w_k: 0.,
        sink_k: 0.,
        survival_k: [150., 500.],
        operating_k: [200., 310.],
    }
}
fn heater() -> Heater {
    Heater {
        node: 0,
        on_k: 280.,
        off_k: 285.,
        power_w: 10.,
    }
}
fn row(start_s: f64, end_s: f64, f: &[Forcing]) -> Row<'_> {
    Row {
        start_s,
        end_s,
        forcing: Some(f),
        enabled: &[],
    }
}
#[test]
fn frozen_scalar_steps() {
    let text = include_str!(
        "../../../packages/orbital_mission_analysis/test/fixtures/thermal_network.txt"
    );
    for name in ["pulse", "radiation", "heater"] {
        let mut a = node();
        let mut t = 280.;
        let mut heaters = vec![];
        let mut edges = vec![];
        match name {
            "pulse" => {
                a.conductance_w_k = 1.;
                a.sink_k = 280.;
                t = 400.;
                edges.push((0, 1, 2., 0.));
            }
            "radiation" => edges.push((0, 1, 1., 5.670374419e-8 * 0.2)),
            _ => heaters.push(heater()),
        }
        let mut state_flags = vec![false; heaters.len()];
        let mut net = Network::new(vec![a, node()], edges, heaters, 1e-5, 1024).unwrap();
        let mut s = net.initial(0., vec![t, 280.], state_flags.clone()).unwrap();
        for line in text.lines().filter(|l| l.starts_with(name)) {
            let v: Vec<_> = line.split_whitespace().collect();
            let x = |i: usize| v[i].parse::<f64>().unwrap();
            let f = [
                Forcing {
                    heat_w: x(3),
                    ..Default::default()
                },
                Forcing {
                    operating: true,
                    ..Default::default()
                },
            ];
            state_flags.fill(v[4] == "work");
            let input = Row {
                enabled: &state_flags,
                ..row(x(1), x(2), &f)
            };
            let preview = net.preview(&s, input.end_s, input.enabled).unwrap();
            let r = net.advance(&mut s, input).unwrap();
            assert_eq!(r.decision, preview);
            assert_eq!(s.temperatures_k, [x(5), x(6)]);
            assert_eq!((r.accepted, r.retries), (x(7) as usize, x(8) as usize));
            assert_eq!(preview.load_w, x(9));
            assert_eq!(s.latches.first().copied().unwrap_or(false), v[10] == "true");
            let h = &s.history[1];
            assert_eq!((h.min_k, h.max_k), (x(11), x(12)));
            let l = h.limits[3].unwrap();
            assert_eq!(l.first_crossing_s, (v[13] != "null").then(|| x(13)));
            assert_eq!(l.outside_s, x(14));
            assert_eq!(l.resolved, v[15] == "resolved");
            assert_eq!(r.rejected_j, x(16));
            assert_eq!(s.heater_energy_j, x(17));
        }
    }
}
#[test]
fn independent_balances() {
    let mut net = Network::new(vec![node(); 2], vec![(0, 1, 2., 0.)], vec![], 1e-5, 1024).unwrap();
    let mut s = net.initial(0., vec![320., 280.], vec![]).unwrap();
    let r = net
        .advance(&mut s, row(0., 100., &[Forcing::default(); 2]))
        .unwrap();
    assert!(r.residual_j.abs() < 1e-8);
    assert!((s.temperatures_k[0] - s.temperatures_k[1] - 40. * (-4f64).exp()).abs() < 0.001);
    let mut net = Network::new(vec![node()], vec![], vec![], 1e-6, 4096).unwrap();
    let sigma = 5.670374419e-8 * 0.8;
    for q in [0., sigma * 300f64.powi(4)] {
        let mut s = net.initial(0., vec![350.], vec![]).unwrap();
        let f = Forcing {
            emission_w_k4: sigma,
            heat_w: q,
            ..Default::default()
        };
        net.advance(&mut s, row(0., 2000., &[f])).unwrap();
        let exact = if q == 0. {
            (350f64.powi(-3) + 3. * sigma * 2000. / 100.).powf(-1. / 3.)
        } else {
            300.
        };
        assert!((s.temperatures_k[0] - exact).abs() < 0.001);
    }
}
#[test]
fn failures_are_atomic_and_indexed() {
    let mut net = Network::new(
        vec![node(); 2],
        vec![(0, 1, 2., 0.)],
        vec![heater()],
        1e-5,
        1,
    )
    .unwrap();
    let initial = net.initial(0., vec![280.; 2], vec![false]).unwrap();
    let f = [Forcing::default(); 2];
    let good = Row {
        enabled: &[false],
        ..row(0., 1., &f)
    };
    let bad = Row {
        enabled: &[true],
        ..row(1., 101., &f)
    };
    let prefix = net.replay(initial.clone(), &[good]);
    let batch = net.replay(initial.clone(), &[good, bad]);
    assert_eq!(batch.reports, prefix.reports);
    assert_eq!(batch.terminal, prefix.terminal);
    assert_eq!(
        batch.stop,
        Some((
            1,
            Failure::Integration {
                trials: 1,
                retries: 1
            }
        ))
    );
    let cold = [Forcing {
        heat_w: -1e6,
        ..Default::default()
    }; 2];
    let invalid = [Forcing {
        heat_w: f64::NAN,
        ..Default::default()
    }; 2];
    for (row, reason) in [
        (
            Row {
                forcing: None,
                ..bad
            },
            Failure::Missing,
        ),
        (Row { start_s: 2., ..bad }, Failure::Invalid),
        (
            Row {
                forcing: Some(&invalid),
                ..bad
            },
            Failure::Invalid,
        ),
        (
            Row {
                forcing: Some(&cold),
                ..bad
            },
            Failure::Integration {
                trials: 1,
                retries: 1,
            },
        ),
    ] {
        let batch = net.replay(initial.clone(), &[good, row]);
        assert_eq!(batch.stop, Some((1, reason)));
        assert_eq!(batch.terminal, prefix.terminal);
    }
    assert_eq!(
        net.initial(0., vec![0., 280.], vec![false]),
        Err(Failure::Invalid)
    );
    assert!(Network::new(vec![node(); 2], vec![(0, 1, 0., 1.); 2], vec![], 1e-5, 8).is_err());
}
#[test]
fn rounded_endpoint_forces_dense_replay() {
    let ulp = 2f64.powi(-44);
    let n = Node {
        capacity_j_k: 1.,
        operating_k: [200., 300. + 5. * ulp],
        ..node()
    };
    let mut net = Network::new(vec![n; 2], vec![], vec![], 0.5, 8).unwrap();
    let mut s = net.initial(0., vec![300.; 2], vec![]).unwrap();
    let f = [
        Forcing {
            heat_w: 4.5 * ulp / 30.,
            operating: true,
            ..Default::default()
        },
        Forcing::default(),
    ];
    net.advance(&mut s, row(0., 30., &f)).unwrap();
    let l = s.history[0].limits[3].unwrap();
    assert!(l.resolved && l.first_crossing_s.unwrap() > 0. && l.outside_s > 0.);
}
#[test]
fn analytic_and_restart() {
    let mut net = Network::new(vec![node()], vec![], vec![], 1e-5, 8).unwrap();
    let s = net.initial(0., vec![280.], vec![]).unwrap();
    let f = [Forcing {
        heat_w: 100.,
        operating: true,
        ..Default::default()
    }];
    let rows = [row(0., 0., &f), row(0., 60., &f), row(60., 90., &f)];
    let batch = net.replay(s.clone(), &rows);
    assert_eq!(batch.reports[0].accepted, 1);
    let l = batch.terminal.history[0].limits[3].unwrap();
    assert!((l.first_crossing_s.unwrap() - 30.).abs() < 1e-12);
    assert!((l.outside_s - 60.).abs() < 1e-12);
    let a = net.replay(s, &rows[..2]);
    let b = net.replay(a.terminal, &rows[2..]);
    assert_eq!(batch.terminal, b.terminal);
    assert_eq!(batch.reports, [a.reports, b.reports].concat());
    assert_eq!(evolve(304., 5., 1e-14, 100., 290., 1.).0, 304.05);
    let d = (-1.02f64).exp();
    assert_eq!(
        evolve(304., 0., 5.1, 100., 290., 20.).0,
        304. * d + 290. * (1. - d)
    );
}

#[test]
fn changing_conductance_invalidates_both_linear_factors_and_keeps_ties() {
    let mut net = Network::new(vec![node(); 2], vec![], vec![], 1e-5, 1024).unwrap();
    let mut state = net.initial(10., vec![280.; 2], vec![]).unwrap();
    for (i, k) in [0., 0.1, 0., 0.2].into_iter().enumerate() {
        let mut fresh = Network::new(vec![node(); 2], vec![], vec![], 1e-5, 1024).unwrap();
        let t = 10. + i as f64;
        let f = [Forcing {
            extra_conductance_w_k: k,
            ..Default::default()
        }; 2];
        let r = row(t, t + 1., &f);
        let mut copy = state.clone();
        assert_eq!(
            net.advance(&mut state, r).unwrap(),
            fresh.advance(&mut copy, r).unwrap()
        );
        assert_eq!(state, copy);
        assert_eq!(state.limiting().unwrap().0, 0);
    }
}

#[test]
fn restart_matches_dense_duration_with_moving_operating_mask() {
    let mut a = node();
    a.conductance_w_k = 1.;
    a.sink_k = 280.;
    let mut net = Network::new(vec![a, node()], vec![(0, 1, 2., 0.)], vec![], 1e-5, 1024).unwrap();
    let s = net.initial(0., vec![400., 280.], vec![]).unwrap();
    let idle = [Forcing::default(); 2];
    let active = [
        idle[0],
        Forcing {
            operating: true,
            ..idle[1]
        },
    ];
    let rows: Vec<_> = (0..300)
        .map(|i| {
            row(
                i as f64,
                (i + 1) as f64,
                if (50..60).contains(&i) {
                    &idle
                } else {
                    &active
                },
            )
        })
        .collect();
    let all = net.replay(s.clone(), &rows);
    assert!(all.stop.is_none());
    assert!(all.terminal.history[1].limits[3].unwrap().outside_s > 100.);
    for size in [1, 128, rows.len()] {
        let mut state = s.clone();
        let mut reports = vec![];
        for chunk in rows.chunks(size) {
            let part = net.replay(state, chunk);
            state = part.terminal;
            reports.extend(part.reports);
        }
        assert_eq!(reports, all.reports);
        assert_eq!(state, all.terminal);
    }
}

#[test]
fn compact_screen_skips_unused_evidence_and_stops_on_new_excursions() {
    let mut solver = Integrator::new(2, vec![], 1e-5, 16).unwrap();
    let nodes = [(100., 10., 0., 0., 0.); 2];
    let mut bounds = vec![vec![(1., 200., 0., false), (-1., 310., 0., false)]; 2];
    let quiet = solver
        .solve(&nodes, &[280.; 2], 10., &bounds, true)
        .unwrap();
    assert!(quiet.first.is_empty() && quiet.outside.is_empty() && quiet.rejected_j.is_none());
    assert_eq!(quiet.temperatures[..2], [281.; 2]);
    assert_eq!(
        solver
            .solve(&nodes, &[310.; 2], 10., &bounds, true)
            .unwrap_err(),
        Failure::DenseLimit
    );
    for b in &mut bounds {
        b[1] = (-1., 310., 3., true);
    }
    let active = solver
        .solve(&nodes, &[311.; 2], 10., &bounds, true)
        .unwrap();
    assert_eq!(active.outside[0][1], 13.);
    assert!(active.violated);
}

#[test]
fn prepared_screen_replaces_heat_and_commits_durations_only_on_success() {
    let nodes = vec![(100., 0., 0., 0., 0.); 2];
    let bounds = vec![vec![(1., 200., 0., false), (-1., 310., 3., true)]; 2];
    let mut screen = Integrator::new(2, vec![], 1e-5, 8)
        .unwrap()
        .screen(nodes, bounds)
        .unwrap();
    let first = screen.advance(&[311.; 2], 10., &[10.; 2]).unwrap();
    assert_eq!(first.temperatures[..2], [312.; 2]);
    assert_eq!(first.outside[0][1], 13.);
    assert_eq!(
        screen
            .advance(&[312.; 2], 10., &[10., f64::NAN])
            .unwrap_err(),
        Failure::Invalid
    );
    assert_eq!(
        screen.advance(&[312.; 2], 10., &[-1e6; 2]).unwrap_err(),
        Failure::Integration {
            trials: 8,
            retries: 8
        }
    );
    let next = screen.advance(&[312.; 2], 10., &[-10.; 2]).unwrap();
    assert_eq!(next.temperatures[..2], [311.; 2]);
    assert_eq!(next.outside[0][1], 23.);
}

#[test]
fn exchange_follows_heaters_and_rejects_bad_inputs_atomically() {
    let mut net = Network::new(vec![node()], vec![], vec![heater()], 1e-5, 1024).unwrap();
    let mut state = net.initial(0., vec![280.], vec![false]).unwrap();
    let initial = state.clone();
    let forcing = [Forcing {
        heat_w: -10.,
        ..Default::default()
    }];
    let r = Row {
        enabled: &[true],
        ..row(0., 1., &forcing)
    };
    for bad in [(1, 0.), (0, f64::NAN)] {
        assert_eq!(
            net.advance_with_exchange(&mut state, r, Some(bad)),
            Err(Failure::Invalid)
        );
        assert_eq!(state, initial);
    }
    // Adding this exchange before the 10 W heater would round it away.
    let report = net
        .advance_with_exchange(&mut state, r, Some((0, -f64::EPSILON)))
        .unwrap();
    assert_eq!(report.input_j, -f64::EPSILON);
}
