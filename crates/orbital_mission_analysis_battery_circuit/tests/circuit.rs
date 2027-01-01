use core::error::Error as _;
use orbital_mission_analysis_battery_circuit::*;
fn cell() -> Cell {
    Cell {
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
    }
}
fn start() -> State {
    State {
        soc: 0.6,
        ..Default::default()
    }
}
#[test]
fn rc_work_and_limits() {
    let p = Pack::new(cell()).unwrap();
    let x = p.advance(start(), 298., -10., 30.).unwrap();
    let d = 1. - (-1_f64).exp();
    let v = 0.05 * d;
    assert!((x.state.polarization_v - v).abs() < 1e-12);
    assert!((x.heat_j + 300. * v * v - (3. + 0.05 * (30. - 30. * d))).abs() < 1e-11);
    let (_, mean, heat) = p.operating_point(298., -10.).unwrap().relax(0., 1., 30.);
    assert!((mean - 0.05 * (1. - d)).abs() < 1e-12);
    assert!((heat + 3. - x.heat_j).abs() < 1e-12);
    assert_eq!(x.crossing, Some((0., Mode::Current)));
    assert!(x.state.unserved_wh > 0.);
    let hot = Pack::new(Cell {
        dw: (275., 305.),
        cw: (275., 305.),
        ..cell()
    })
    .unwrap();
    for t in [263., 320.] {
        assert_eq!(
            hot.advance(start(), t, -10., 30.).unwrap().crossing,
            Some((0., Mode::Temperature))
        );
        assert_eq!(
            hot.advance(start(), t, 10., 360.)
                .unwrap()
                .state
                .curtailed_wh,
            1.
        );
    }
    assert_eq!(
        p.advance(State::default(), 298., -1., 1.).unwrap().crossing,
        Some((0., Mode::Empty))
    );
    for (min_v, mode) in [(3., Mode::Cutoff), (1., Mode::Peak)] {
        let pack = Pack::new(Cell {
            min_v,
            discharge_a: 50.,
            ..cell()
        })
        .unwrap();
        assert_eq!(
            pack.advance(start(), 298., -100., 1.).unwrap().crossing,
            Some((0., mode))
        );
    }
    let entropic = Pack::new(Cell {
        entropy: vec![0.001; 2],
        ..cell()
    })
    .unwrap()
    .advance(start(), 298., -10., 30.)
    .unwrap();
    assert!((entropic.heat_j - x.heat_j + 298. * 0.001 * 30.).abs() < 1e-12);
}
#[test]
fn cutoff_and_taper() {
    let p = Pack::new(Cell {
        rc: 0.,
        r1: vec![0.; 3],
        ..cell()
    })
    .unwrap();
    let x = p.advance(start(), 298., -10., 1800.).unwrap();
    assert!((x.state.throughput_ah - 0.5).abs() < 1e-10);
    assert!((x.terminal_v - 3.).abs() < 1e-10);
    let x = p.advance(start(), 298., 10., 1440.).unwrap();
    assert!((x.state.soc - 1. + 0.1 * (-1_f64).exp()).abs() < 1e-10);
    assert!((x.current_a + (-1_f64).exp()).abs() < 1e-10);
    assert!((x.state.curtailed_wh - (4. - 0.3 * 3.85 - 0.4 * (1. - (-1_f64).exp()))).abs() < 1e-9);
}
#[test]
fn stop_and_resume() {
    let p = Pack::new(cell()).unwrap();
    let a = Interval {
        start_s: 0.,
        end_s: 10.,
        generation_w: Some(0.),
        phase_w: Some(0.),
        load_w: Some(1.),
        temperature_k: Some(298.),
    };
    let b = Interval {
        start_s: 10.,
        end_s: 20.,
        ..a
    };
    let h = replay(&p, start(), &[a, b]).unwrap();
    assert_eq!(h.steps.len(), 2);
    assert_eq!(h.state, replay(&p, h.steps[0].state, &[b]).unwrap().state);
    for (temperature_k, error) in [
        (None, Error::MissingTemperature),
        (Some(262.), Error::OutsideTable),
    ] {
        let x = replay(&p, start(), &[a, Interval { temperature_k, ..b }]).unwrap_err();
        assert_eq!(x.error, error);
        assert_eq!(x.to_string(), "battery interval 1 failed");
        assert_eq!(x.source().unwrap().downcast_ref::<Error>(), Some(&error));
        assert_eq!(x.progress.steps.len(), 1);
        assert_eq!(x.progress.state, h.steps[0].state);
    }
    assert!(
        Pack::new(Cell {
            z: vec![],
            ..cell()
        })
        .is_err()
    );
}

#[test]
fn cutoff_resolves_feedback_and_stops_at_the_piece_budget() {
    let p = Pack::new(cell()).unwrap();
    let low = State {
        soc: 0.05,
        ..start()
    };
    // tau=30 s, R0=0.1 and R1=0.05 give a two-second cutoff step.
    let x = p.advance(low, 298., -10., 5.).unwrap();
    assert_eq!(x.substeps, 3);
    assert_eq!(x.crossing, Some((0., Mode::Cutoff)));
    let p = Pack::new(Cell {
        rc: 0.,
        r1: vec![0.; 3],
        min_v: 3.2,
        ..cell()
    })
    .unwrap();
    assert_eq!(p.advance(low, 298., -1., 4097.), Err(Error::SubstepLimit));
}

#[test]
fn constant_current_enters_voltage_cutoff_inside_the_interval() {
    let p = Pack::new(Cell {
        rc: 0.,
        r1: vec![0.; 3],
        ..cell()
    })
    .unwrap();
    // One ampere takes 1800 s to reach z=0.1. At 3 V cutoff,
    // i=(U-3)/0.1=10z, giving a 360 s SOC time constant.
    let x = p.advance(start(), 298., -10., 1830.).unwrap();
    assert!(x.substeps >= 30);
    assert!((x.state.soc - 0.1 * (-30_f64 / 360.).exp()).abs() < 2e-8);
    assert_eq!(
        p.advance_supported(start(), 298., -10., 1830.),
        Err(Error::Limit)
    );
}

#[test]
fn distinct_first_limits_and_directional_regimes() {
    let p = Pack::new(Cell {
        reserve: 0.599,
        dw: (270., 310.),
        ..cell()
    })
    .unwrap();
    let a = Interval {
        start_s: 40.,
        end_s: 70.,
        generation_w: Some(0.),
        load_w: Some(10.),
        phase_w: Some(0.),
        temperature_k: Some(298.),
    };
    let b = Interval {
        start_s: 70.,
        end_s: 80.,
        temperature_k: Some(320.),
        ..a
    };
    let h = replay(&p, start(), &[a, b]).unwrap();
    assert_eq!(h.violations.reserve, Some((0, 30.)));
    assert_eq!(h.violations.supply, Some((0, 0.)));
    assert_eq!(h.violations.temperature, Some((1, 0.)));
    assert_eq!(h.violations.capability, Some((0, 0., Mode::Current)));
    let ch = p.operating_point(298., 10.).unwrap();
    assert_eq!(ch.current(0.95, 0.).unwrap().mode, Mode::Cv);
    assert_eq!(ch.current(1., 0.).unwrap().mode, Mode::Ceiling);
    assert_eq!(
        p.operating_point(263., 10.)
            .unwrap()
            .current(0.95, 0.)
            .unwrap()
            .mode,
        Mode::Temperature
    );
}
