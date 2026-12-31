use crate::{Forcing, Generation, Span, Storage};
use orbital_mission_analysis_battery_circuit as circuit;
use orbital_mission_analysis_power_balance as energy;
use orbital_mission_analysis_solar as solar;

impl Generation<solar::Sample<'_>> for solar::Array {
    type Reading = solar::Reading;
    type Error = solar::Error;

    #[inline]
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

    #[inline]
    fn watts(reading: &Self::Reading) -> f64 {
        reading.watts
    }
}

impl Storage for energy::Store {
    type State = energy::State;
    type Step = energy::Step;
    type Evidence = energy::Violations;
    type Error = energy::Error;

    #[inline]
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
    #[inline]
    fn state(step: &Self::Step) -> Self::State {
        step.state
    }
    #[inline]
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

    #[inline]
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
    #[inline]
    fn state(step: &Self::Step) -> Self::State {
        step.state
    }
    #[inline]
    fn heat_j(step: &Self::Step) -> Option<f64> {
        Some(step.heat_j)
    }
    #[inline]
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

/// Compact prefixes hand the first unmet demand or new reserve crossing
/// back to the caller. During an already recorded excursion only the
/// reserve guard relaxes, and only until the store recovers.
#[inline(always)]
pub fn supported_energy(
    mut store: energy::Store,
    state: energy::State,
    net_w: f64,
    duration_s: f64,
    continuing_reserve: bool,
) -> Option<energy::Step> {
    if continuing_reserve && state.energy_wh < store.reserve_wh {
        store.reserve_wh = 0.;
    }
    let x = store.advance(state, net_w, duration_s).ok()?;
    if x.reserve_margin_wh < 0.
        || x.supply_margin_wh < 0.
        || x.discharge_margin_w.is_some_and(|v| v < 0.)
    {
        return None;
    }
    Some(x)
}

/// Defer an unavailable pack or missing temperature until the first
/// electrical proposal, after generation has succeeded.
#[inline]
pub fn supported_circuit(
    pack: Option<&circuit::Pack>,
    state: circuit::State,
    temperature_k: Option<f64>,
    net_w: f64,
    duration_s: f64,
) -> Option<circuit::Step> {
    pack?
        .advance_supported(state, temperature_k?, net_w, duration_s)
        .ok()
}
impl Generation<()> for solar::orbit::Panels<'_> {
    type Reading = f64;
    type Error = solar::orbit::Refusal;
    #[inline]
    fn generate(&mut self, span: Span, _: &()) -> Result<f64, Self::Error> {
        self.evaluate(span.midpoint_s)
    }
    #[inline]
    fn watts(w: &f64) -> f64 {
        *w
    }
}
impl Generation<()> for solar::orbit::Regulated<'_> {
    type Reading = f64;
    type Error = solar::orbit::Refusal;
    #[inline]
    fn generate(&mut self, span: Span, _: &()) -> Result<f64, Self::Error> {
        self.evaluate(span.midpoint_s)
    }
    #[inline]
    fn watts(w: &f64) -> f64 {
        *w
    }
    #[inline]
    fn commit(&mut self, span: Span, _: &f64) {
        self.commit(span.duration_s());
    }
}

#[test]
fn an_existing_excursion_relaxes_only_the_reserve_guard() {
    let store = energy::Store {
        capacity_wh: 10.,
        reserve_wh: 4.,
        charge_efficiency: 1.,
        discharge_efficiency: 1.,
        max_charge_bus_w: None,
        max_discharge_bus_w: Some(2.),
    };
    let low = energy::State {
        energy_wh: 3.,
        ..Default::default()
    };
    assert!(supported_energy(store, low, -1., 3600., false).is_none());
    assert!(supported_energy(store, low, -1., 3600., true).is_some());
    assert!(supported_energy(store, low, -3., 1., true).is_none());
    assert!(supported_energy(store, low, -2., 7200., true).is_none());
    let recovered = supported_energy(store, low, 1., 3600., true).unwrap().state;
    assert_eq!(recovered.energy_wh, 4.);
    assert!(supported_energy(store, recovered, -1., 1., true).is_none());
}
