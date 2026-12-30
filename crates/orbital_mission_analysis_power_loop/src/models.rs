use crate::{Forcing, Generation, Span, Storage};
use orbital_mission_analysis_battery_circuit as circuit;
use orbital_mission_analysis_power_balance as energy;
use orbital_mission_analysis_solar as solar;

impl Generation<solar::Sample<'_>> for solar::Array {
    type Reading = solar::Reading;
    type Error = solar::Error;

    fn generate(
        &mut self,
        span: Span,
        input: &solar::Sample<'_>,
    ) -> Result<Self::Reading, Self::Error> {
        if input.epoch_s != span.midpoint_s {
            return Err(solar::Error::Timeline);
        }
        self.evaluate(*input, None)
    }

    fn watts(reading: &Self::Reading) -> f64 {
        reading.watts
    }
}

impl Storage for energy::Store {
    type State = energy::State;
    type Step = energy::Step;
    type Evidence = energy::Violations;
    type Error = energy::Error;

    fn step(&self, state: Self::State, f: Forcing) -> Result<Self::Step, Self::Error> {
        self.step(
            state,
            energy::Interval {
                start_s: f.span.start_s,
                end_s: f.span.end_s,
                generation_w: Some(f.generation_w),
                load_w: f.load_w,
                phase_w: f.phase_w,
            },
        )
    }
    fn state(step: &Self::Step) -> Self::State {
        step.state
    }
    fn record(
        &self,
        evidence: &mut Self::Evidence,
        index: usize,
        previous: Self::State,
        _: Span,
        step: &Self::Step,
    ) {
        evidence.record(index, previous, step);
    }
}

impl Storage for circuit::Pack {
    type State = circuit::State;
    type Step = circuit::Step;
    type Evidence = circuit::Violations;
    type Error = circuit::Error;

    fn step(&self, state: Self::State, f: Forcing) -> Result<Self::Step, Self::Error> {
        self.step(
            state,
            circuit::Interval {
                start_s: f.span.start_s,
                end_s: f.span.end_s,
                generation_w: Some(f.generation_w),
                load_w: f.load_w,
                phase_w: f.phase_w,
                temperature_k: f.temperature_k,
            },
        )
    }
    fn state(step: &Self::Step) -> Self::State {
        step.state
    }
    fn heat_j(step: &Self::Step) -> Option<f64> {
        Some(step.heat_j)
    }
    fn record(
        &self,
        evidence: &mut Self::Evidence,
        index: usize,
        previous: Self::State,
        span: Span,
        step: &Self::Step,
    ) {
        evidence.record(self, index, previous, step, span.duration_s());
    }
}
