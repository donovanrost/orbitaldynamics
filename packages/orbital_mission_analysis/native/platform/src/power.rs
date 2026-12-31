//! ABI 11 selects the supported prefix. A scalar callback owns the first
//! refused interval. Update wire reports only for committed steps.
use super::{circuit, motion, Model, Panel, Stop};
use orbital_mission_analysis_battery_circuit as pack;
use orbital_mission_analysis_power_balance as balance;
use orbital_mission_analysis_power_loop::{Error, Forcing, Generation, Interval, Replay, Storage};
use orbital_mission_analysis_solar::orbit::Refusal;
pub(super) type Pose = (Vec<Panel>, Option<motion::Command>);

impl Storage for Model {
    type State = balance::State;
    type Step = balance::Step;
    type Error = ();
    type Evidence = ();
    #[inline(always)]
    fn step(&self, state: Self::State, f: Forcing) -> Result<Self::Step, ()> {
        self.supported(state, f.net_w().ok_or(())?, f.span.duration_s())
            .ok_or(())
    }
    fn state(x: &Self::Step) -> Self::State {
        x.state
    }
}

impl Storage for circuit::Cell {
    type State = pack::State;
    type Step = pack::Step;
    type Error = ();
    type Evidence = ();
    #[inline(always)]
    fn step(&self, state: Self::State, f: Forcing) -> Result<Self::Step, ()> {
        self.supported(
            state,
            f.temperature_k,
            f.net_w().ok_or(())?,
            f.span.duration_s(),
        )
        .ok_or(())
    }
    fn state(x: &Self::Step) -> Self::State {
        pack::State {
            unserved_wh: 0.,
            ..x.state
        }
    }
    fn heat_j(x: &Self::Step) -> Option<f64> {
        Some(x.heat_j)
    }
}

pub(super) trait Report {
    type Model: Storage<Error = ()>;
    fn initial(&self) -> <Self::Model as Storage>::State;
    fn accepted(&mut self, step: &<Self::Model as Storage>::Step, end: f64);
    fn stop(&mut self, reason: Stop);
}

pub(super) fn prefix<R: Report, G: Generation<(), Error = Refusal>>(
    generation: &mut G,
    times: &[f64],
    loads: (f64, f64),
    (storage, mut report): (&R::Model, R),
) -> Option<R> {
    let rows = times.windows(2).map(|w| Interval {
        start_s: w[0],
        end_s: w[1],
        input: (),
        load_w: Some(loads.0),
        phase_w: Some(loads.1),
        temperature_k: None,
    });
    let mut replay = Replay::new(storage, report.initial());
    let result = replay.replay(generation, rows, |_, span, _, step| {
        report.accepted(step, span.end_s)
    });
    if let Err(error) = result {
        report.stop(handback(error)?);
    }
    Some(report)
}

fn handback(error: Error<Refusal, ()>) -> Option<Stop> {
    Some(match error {
        Error::Generation(Refusal::Abort) => return None,
        Error::Generation(Refusal::SolarInput) => Stop::SolarInput,
        Error::Storage(()) => Stop::BatteryCheck,
        Error::EpochResolution | Error::Timeline => Stop::EpochResolution,
    })
}

#[test]
fn invalid_batch_or_prefix_stop() {
    for (error, expected) in [
        (Error::Generation(Refusal::Abort), None),
        (
            Error::Generation(Refusal::SolarInput),
            Some(Stop::SolarInput),
        ),
        (Error::Storage(()), Some(Stop::BatteryCheck)),
        (Error::Timeline, Some(Stop::EpochResolution)),
        (Error::EpochResolution, Some(Stop::EpochResolution)),
    ] {
        assert_eq!(handback(error), expected);
    }
}
