use core::error::Error as _;
use orbital_mission_analysis_power_balance::*;
const STORE: Store = Store {
    capacity_wh: 100.,
    reserve_wh: 20.,
    charge_efficiency: 0.9,
    discharge_efficiency: 0.8,
    max_charge_bus_w: Some(20.),
    max_discharge_bus_w: Some(8.),
};
const ROW: Interval = Interval {
    start_s: 0.,
    end_s: 3600.,
    load_w: Some(10.),
    phase_w: Some(0.),
    generation_w: Some(0.),
};
#[test]
fn rate_and_capacity_residuals() {
    let s = State {
        energy_wh: 30.,
        ..Default::default()
    };
    let x = STORE.step(s, ROW).unwrap();
    assert_eq!(x.state.energy_wh, 20.);
    assert_eq!(x.reserve_crossing_s, None);
    assert_eq!(x.discharge_margin_w, Some(-2.));
    assert_eq!(x.state.unserved_wh, 2.);
    let y = STORE
        .advance(
            State {
                energy_wh: 91.,
                ..s
            },
            30.,
            3600.,
        )
        .unwrap();
    assert_eq!(y.state.curtailed_wh, 20.);
    assert_eq!(y.energy_source, Source::Capacity);
    let tie = STORE
        .advance(
            State {
                energy_wh: 82.,
                ..s
            },
            20.,
            3600.,
        )
        .unwrap();
    assert_eq!(tie.energy_source, Source::Capacity);
    let empty = STORE.advance(State::default(), -10., 3600.).unwrap();
    assert_eq!(empty.state.unserved_wh, 10.);
    assert_eq!(empty.supply_margin_wh, -10.);
    assert_eq!(STORE.advance(s, 10., 0.).unwrap().state, s);
    assert_eq!(
        STORE
            .step(
                s,
                Interval {
                    generation_w: Some(1e12),
                    load_w: Some(1e12),
                    phase_w: Some(1e-6),
                    ..ROW
                }
            )
            .unwrap()
            .net_w,
        -1e-6
    );
}
#[test]
fn prefix_and_restart() {
    let s = State {
        energy_wh: 30.,
        ..Default::default()
    };
    let second = Interval {
        start_s: 3600.,
        end_s: 7200.,
        ..ROW
    };
    let mut out = [Step::default(); 3];
    let end = replay(&STORE, s, &[ROW, second], &mut out).unwrap();
    assert_eq!(end.violations.reserve, Some((1, 0.)));
    assert_eq!(end.violations.discharge, Some((0, 0.)));
    assert_eq!(
        replay(&STORE, out[0].state, &[second], &mut out)
            .unwrap()
            .state,
        end.state
    );
    for (g, err) in [
        (None, Error::UnknownPower),
        (Some(-1.), Error::InvalidPower),
        (Some(f64::NAN), Error::InvalidPower),
        (Some(1.1e12), Error::InvalidPower),
    ] {
        let f = replay(
            &STORE,
            s,
            &[
                ROW,
                Interval {
                    generation_w: g,
                    ..second
                },
            ],
            &mut out,
        )
        .unwrap_err();
        assert_eq!(f.error, err);
        assert_eq!(f.to_string(), "power balance interval 1 failed");
        assert_eq!(f.source().unwrap().downcast_ref::<Error>(), Some(&err));
        assert_eq!(f.progress.completed, 1);
        assert_eq!(f.progress.state, out[0].state);
    }
    assert_eq!(
        replay(&STORE, s, &[ROW, ROW], &mut out).unwrap_err().error,
        Error::InvalidTime
    );
    assert_eq!(
        Store {
            charge_efficiency: 0.,
            ..STORE
        }
        .step(s, ROW),
        Err(Error::InvalidStore)
    );
}

#[test]
fn constant_lossless_power_partitions_exactly_at_binary_boundaries() {
    let store = Store {
        charge_efficiency: 1.,
        ..STORE
    };
    let initial = State {
        energy_wh: 20.,
        ..State::default()
    };
    let joined = store.advance(initial, 8., 3600.).unwrap();
    let first = store.advance(initial, 8., 900.).unwrap();
    assert_eq!(
        store.advance(first.state, 8., 2700.).unwrap().state,
        joined.state
    );
}
