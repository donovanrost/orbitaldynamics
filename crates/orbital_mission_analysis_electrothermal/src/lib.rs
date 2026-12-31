//! Explicit, sampled coupling for a regulated bus and a thermal network.
//! Use the same half-open intervals and elapsed seconds for both models.
//! Keep the power progress, network state and generator together on restart.
pub mod screened;
use orbital_mission_analysis_power_loop::{self as power, Generation, Replay, Storage};
use orbital_mission_analysis_thermal::{self as thermal, Network, State};

#[derive(Debug, PartialEq)]
pub enum Cause<G, S> {
    /// Conflicting grids, invalid mode demand or incompatible temperature and heat bindings.
    Binding,
    Power(power::Error<G, S>),
    Thermal(thermal::Failure),
}

#[derive(Debug, PartialEq)]
pub struct Stop<G, S> {
    pub index: usize,
    pub start_s: f64,
    pub cause: Cause<G, S>,
}

#[derive(Debug, PartialEq)]
pub struct Report<R, T> {
    pub generation: R,
    pub storage: T,
    pub thermal: thermal::Report,
}

pub type Outcome<I, G, S> = Result<
    Report<<G as Generation<I>>::Reading, <S as Storage>::Step>,
    Stop<<G as Generation<I>>::Error, <S as Storage>::Error>,
>;

/// Advance both models or neither. Supply mode load **excluding** heaters,
/// separate phase watts and generation inputs at the interval midpoint.
/// Prepare any string temperatures from the left edge. With a cell node,
/// leave the fixed temperature unset: the node supplies starting kelvin and
/// receives signed heat from storage. Without a node, no cell heat is routed.
/// A physical violation is a committed report, not a stop.
pub fn advance<I, G: Generation<I>, S: Storage>(
    power: &mut Replay<'_, S>,
    generator: &mut G,
    network: &mut Network,
    state: &mut State,
    mut interval: power::Interval<I>,
    row: thermal::Row<'_>,
    cell_node: Option<usize>,
) -> Outcome<I, G, S> {
    let index = power.progress().completed;
    let stop = |cause| Stop {
        index,
        start_s: interval.start_s,
        cause,
    };
    if interval.load_w.is_some_and(|w| !w.is_finite() || w < 0.)
        || row.start_s != interval.start_s
        || row.end_s != interval.end_s
        || state.time_s != row.start_s
    {
        return Err(stop(Cause::Binding));
    }
    if let Some(i) = cell_node {
        if interval.temperature_k.is_some() {
            return Err(stop(Cause::Binding));
        }
        interval.temperature_k = Some(
            *state
                .temperatures_k
                .get(i)
                .ok_or_else(|| stop(Cause::Binding))?,
        );
    }
    let decision = network
        .preview(state, row.end_s, row.enabled)
        .map_err(|e| stop(Cause::Thermal(e)))?;
    interval.load_w = interval.load_w.map(|load| load + decision.load_w);
    let candidate = power
        .propose(generator, &interval)
        .map_err(|e| stop(Cause::Power(e)))?;
    let exchange = match cell_node {
        None => None,
        Some(i) => {
            let joules = candidate.heat_j().ok_or_else(|| stop(Cause::Binding))?;
            Some((i, joules / candidate.span().duration_s()))
        }
    };
    let thermal = network
        .advance_with_exchange(state, row, exchange)
        .map_err(|e| stop(Cause::Thermal(e)))?;
    let (generation, storage) = candidate.commit();
    Ok(Report {
        generation,
        storage,
        thermal,
    })
}
