use super::*;
use orbital_mission_analysis_battery_circuit::Cell;
use orbital_mission_analysis_solar::electrical::{Direct, Junction, OperatingString, Optics};

fn cell() -> Cell {
    Cell {
        z: vec![0., 1.],
        t: vec![250., 350.],
        u: vec![3., 4.],
        entropy: vec![0.001; 2],
        reference: 300.,
        rc: 0.,
        r1: vec![0.; 2],
        charge: vec![0.1; 4],
        discharge: vec![0.1; 4],
        q: 1000.,
        ns: 1.,
        np: 1.,
        min_v: 0.1,
        max_v: 4.,
        charge_a: 1.,
        discharge_a: 5.,
        cw: (275., 325.),
        dw: (260., 340.),
        ec: 1.,
        ed: 1.,
        reserve: 0.,
    }
}
fn field(cells: usize) -> Field {
    let mut f = Field::default();
    Direct::from_operating(
        Optics {
            iam_b: 0.,
            transmission: 1.,
            max_group_w_m2: 1500.,
        },
        vec![OperatingString {
            panel: 0,
            parallel: 1,
            groups: vec![(cells, 1.)],
            string_series_ohm: 0.,
            cell_series_ohm: 0.,
            blocking_v: 0.,
            bypass_v: 0.5,
            junction: Junction {
                reference_w_m2: 1000.,
                photocurrent_a: 5.,
                saturation_current_a: 1e-9,
                modified_ideality_v: 0.033,
                shunt_ohm: 1000.,
            },
        }],
    )
    .field(1000., [1., 0., 0.], &[((1., 0., 0.), 1.)], None, &mut f)
    .unwrap();
    f
}
fn close(x: f64, y: f64) {
    assert!((x - y).abs() <= 1e-12 * (1. + y.abs()), "{x} vs {y}");
}
fn state(soc: f64) -> State {
    State {
        soc,
        unserved_wh: 7.,
        ..State::default()
    }
}

#[test]
fn constant_current_and_voltage_accounting() {
    let pack = Pack::new(cell()).unwrap();
    let light = field(8);
    let bus = Bus::new(&pack, 300., 0., &[]).unwrap();
    let cc = bus.advance(&light, state(0.5), 0, 10., &mut []).unwrap();
    assert_eq!(
        (cc.entry.regime, cc.exit.regime, cc.pieces),
        (Regime::Cc, Regime::Cc, 1)
    );
    close(cc.state.soc, 0.51);
    close(cc.throughput_ah, 10. / 3600.);
    close(cc.heat_j, (0.1 + 300. * 0.001) * 10.);
    close(cc.min_v, 3.6);
    close(cc.max_v, 3.61);
    close(
        cc.shunt_wh,
        3.605 * (light.current(3.605).0 - 1.) * 10. / 3600.,
    );
    assert_eq!(cc.state.unserved_wh, 7.);
    let cv = bus.advance(&light, state(0.95), 0, 10., &mut []).unwrap();
    assert_eq!((cv.entry.regime, cv.exit.regime), (Regime::Cv, Regime::Cv));
    // Linear open voltage and constant R give tau = R Q / (dU/dz).
    let decay = (-10_f64 / 100.).exp();
    close(cv.state.soc, 1. - 0.05 * decay);
    close(cv.exit.cell_a, -0.5 * decay);
    close(cv.throughput_ah, 0.5 * 100. * (1. - decay) / 3600.);
    close(
        cv.shunt_wh,
        4. * (10. * light.current(4.).0 - 3600. * cv.throughput_ah) / 3600.,
    );
    let transition = bus.advance(&light, state(0.895), 0, 10., &mut []).unwrap();
    assert_eq!(
        (transition.entry.regime, transition.exit.regime),
        (Regime::Cc, Regime::Cv)
    );
    assert!(transition.pieces >= 2);
    for (temp, z) in [(300., 1.), (270., 0.5)] {
        let p = Bus::new(&pack, temp, 0., &[])
            .unwrap()
            .point(&light, z, 0., 0)
            .unwrap();
        assert_eq!(p.regime, Regime::Blocked);
        close(p.residual_w, p.pack_v * light.current(p.pack_v).0);
    }
}
#[test]
fn polarization_and_latched_demand() {
    let pack = Pack::new(Cell {
        rc: 100.,
        r1: vec![0.2; 2],
        ..cell()
    })
    .unwrap();
    let bus = Bus::new(&pack, 300., 0., &[]).unwrap();
    let cc = bus.advance(&field(8), state(0.5), 0, 10., &mut []).unwrap();
    close(cc.state.polarization_v, -0.2 * (1. - (-0.5_f64).exp()));
    let bus = Bus::new(&pack, 300., 30., &[10., 15.]).unwrap();
    let mut shed = [0.; 2];
    let step = bus
        .advance(&Field::default(), state(0.5), 0, 1., &mut shed)
        .unwrap();
    assert_eq!((step.entry.latch, step.exit.latch), (2, 2));
    assert_eq!(shed, [10. / 3600., 15. / 3600.]);
    close(
        step.entry.cell_a,
        10. / (3.5 + (3.5_f64.powi(2) - 2.).sqrt()),
    );
    close(step.entry.pack_v * step.entry.cell_a, 5.);
    assert_eq!(bus.point(&field(8), 0.5, 0., 2).unwrap().latch, 2);
    for (dt, latch) in [(1., 3), (0., 0), (f64::NAN, 0)] {
        assert_eq!(
            bus.advance(&Field::default(), state(0.5), latch, dt, &mut shed),
            Err(Failure::Domain)
        );
    }
    assert_eq!(
        bus.advance(&field(8), state(0.5), 0, 1., &mut []),
        Err(Failure::Domain)
    );
}

#[test]
fn first_rising_root_precedes_a_second_solar_branch() {
    let pack = Pack::new(Cell {
        discharge: vec![1.; 4],
        ..cell()
    })
    .unwrap();
    let light = field(2);
    let point = |watts| {
        Bus::new(&pack, 300., watts, &[])
            .unwrap()
            .point(&light, 1., 0., 0)
            .unwrap()
    };
    // V = 4 - i. Below the string cutoff a second feasible interval
    // opens after the falling battery-only crossing.
    let residual = |i: f64| (4. - i) * (i + light.current(4. - i).0) - 3.9;
    assert!(residual(1.5) < 0. && residual(2.) > 0.);
    assert!(residual(2.4) < 0. && residual(2.8) > 0.);
    let p = point(3.9);
    assert_eq!(p.regime, Regime::Coupled);
    close(p.cell_a, 2. - 0.1_f64.sqrt());
    close(residual(p.cell_a), 0.);
    let tangent = point(4.);
    assert_eq!(tangent.cell_a, 2.);
    let miss = point(20.);
    assert_eq!(miss.regime, Regime::Shortfall);
    for k in 0..=3900 {
        assert!(residual(k as f64 / 1000.) + 3.9 - 20. <= miss.residual_w + 1e-12);
    }
}

#[test]
fn a_mid_interval_latch_charges_only_the_remaining_duration() {
    let pack = Pack::new(Cell {
        discharge_a: 1.,
        ..cell()
    })
    .unwrap();
    // Available power at the discharge limit starts at 3.4 W, then
    // decreases by 1 mW per 0.001 drop in SOC.
    let bus = Bus::new(&pack, 300., 3.395, &[1., 2.]).unwrap();
    let mut shed = [0.; 2];
    let step = bus
        .advance(&Field::default(), state(0.5), 0, 10., &mut shed)
        .unwrap();
    assert_eq!((step.entry.latch, step.exit.latch), (0, 1));
    assert_eq!(step.pieces, 2);
    assert!(shed[0] > 0. && shed[0] < 10. / 3600.);
    assert_eq!(shed[1], 0.);
    let held = bus
        .advance(&field(8), step.state, 1, 10., &mut shed)
        .unwrap();
    assert_eq!(held.exit.latch, 1);
    assert_eq!(shed, [10. / 3600., 0.]);
}
