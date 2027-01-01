use orbital_mission_analysis_electrothermal::{Cause, advance};
use orbital_mission_analysis_power_loop::{
    Forcing, Generation, Interval, Replay, Span, Storage, SupplyError,
};
use orbital_mission_analysis_thermal::{Failure, Forcing as Heat, Heater, Network, Node, Row};

struct Meter(usize);
impl Generation<()> for Meter {
    type Reading = f64;
    type Error = SupplyError;
    fn generate(&mut self, _: Span, _: &()) -> Result<f64, SupplyError> {
        Ok(2.)
    }
    fn watts(reading: &f64) -> f64 {
        *reading
    }
    fn commit(&mut self, _: Span, _: &f64) {
        self.0 += 1;
    }
}

struct TestCell;
impl Storage for TestCell {
    type State = f64;
    type Step = (f64, f64);
    type Evidence = ();
    type Error = SupplyError;
    fn step(&self, j: f64, f: Forcing) -> Result<Self::Step, SupplyError> {
        Ok((
            j + f.net_w().ok_or(SupplyError::Missing)? * f.span.duration_s(),
            f.temperature_k.ok_or(SupplyError::Missing)? - 300.,
        ))
    }
    fn state(step: &Self::Step) -> f64 {
        step.0
    }
    fn heat_j(step: &Self::Step) -> Option<f64> {
        Some(step.1)
    }
}

#[test]
fn rejected_heat_does_not_consume_a_meter_reading_or_flip_a_latch() {
    let node = Node {
        capacity_j_k: 10.,
        conductance_w_k: 0.,
        sink_k: 0.,
        survival_k: [250., 350.],
        operating_k: [270., 320.],
    };
    let heater = Heater {
        node: 0,
        on_k: 280.,
        off_k: 282.,
        power_w: 5.,
    };
    let mut net = Network::new(vec![node], vec![], vec![heater], 1e-5, 128).unwrap();
    let mut state = net.initial(7., vec![280.], vec![false]).unwrap();
    let initial = state.clone();
    let mut power = Replay::new(&TestCell, 100.);
    let mut meter = Meter(0);
    let interval = Interval {
        start_s: 7.,
        end_s: 17.,
        input: (),
        load_w: Some(1.),
        phase_w: Some(1.),
        temperature_k: None,
    };
    let row = Row {
        start_s: 7.,
        end_s: 17.,
        enabled: &[true],
        forcing: None,
    };
    let err = advance(
        &mut power,
        &mut meter,
        &mut net,
        &mut state,
        interval,
        row,
        Some(0),
    )
    .unwrap_err();
    assert_eq!(
        (err.index, err.start_s, err.cause),
        (0, 7., Cause::Thermal(Failure::Missing))
    );
    assert_eq!(state, initial);
    assert_eq!((power.progress().completed, meter.0), (0, 0));
    let heat = [Heat::default()];
    let row = Row {
        forcing: Some(&heat),
        ..row
    };
    for (input, binding) in [
        (interval, 1),
        (
            Interval {
                load_w: Some(-1.),
                ..interval
            },
            0,
        ),
        (
            Interval {
                temperature_k: Some(298.),
                ..interval
            },
            0,
        ),
    ] {
        assert_eq!(
            advance(
                &mut power,
                &mut meter,
                &mut net,
                &mut state,
                input,
                row,
                Some(binding)
            )
            .unwrap_err()
            .cause,
            Cause::Binding
        );
    }
    let report = advance(
        &mut power,
        &mut meter,
        &mut net,
        &mut state,
        interval,
        row,
        Some(0),
    )
    .unwrap();
    assert_eq!((power.progress().completed, meter.0), (1, 1));
    assert_eq!(power.progress().state, 50.);
    assert_eq!(report.thermal.input_j, 30.);
    assert_eq!(state.temperatures_k, [283.]);
    assert_eq!(state.heater_energy_j, 50.);

    // The second interval has no load reading. No proposal may be committed.
    use core::error::Error as _;
    type Power = orbital_mission_analysis_power_loop::Error<SupplyError, SupplyError>;
    let stop = advance(
        &mut power,
        &mut meter,
        &mut net,
        &mut state,
        Interval {
            start_s: 17.,
            end_s: 27.,
            load_w: None,
            ..interval
        },
        Row {
            start_s: 17.,
            end_s: 27.,
            ..row
        },
        Some(0),
    )
    .unwrap_err();
    assert_eq!(stop.to_string(), "electrothermal interval 1 at 17 s failed");
    let cause = stop.source().unwrap();
    assert_eq!(cause.to_string(), "power replay failed");
    let power_error = cause.source().unwrap().downcast_ref::<Power>().unwrap();
    assert_eq!(power_error.to_string(), "power storage failed");
    let source = power_error.source().unwrap();
    assert_eq!(
        source.downcast_ref::<SupplyError>(),
        Some(&SupplyError::Missing)
    );
    assert!(source.source().is_none());
    assert_eq!((power.progress().completed, meter.0), (1, 1));
}
