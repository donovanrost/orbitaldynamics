//! One held mode/phase, explicit caller endpoints, no geometry or callbacks.
use orbital_mission_analysis_thermal::{
    Coefficients, Coupling, Forcing, Heater, Limit, Network, Node, Row,
};
use rustler::{Error, NifResult};

type Bands = ((f64, f64), (f64, f64), bool);
type Switch = (usize, f64, f64, f64, bool);
type Prior = Vec<Vec<(f64, Option<f64>)>>;
type Evidence = (f64, f64, bool, Vec<(f64, Option<f64>)>);
type Output = (
    Vec<f64>,
    Vec<bool>,
    f64,
    usize,
    usize,
    (f64, f64, f64, f64),
    Vec<Evidence>,
);

#[derive(rustler::NifMap)]
struct Parameters {
    nodes: Vec<Coefficients>,
    bands: Vec<Bands>,
    edges: Vec<Coupling>,
    heaters: Vec<Switch>,
    tolerance: f64,
    budget: usize,
}

#[rustler::nif(schedule = "DirtyCpu")]
fn batch(
    p: Parameters,
    temps: Vec<f64>,
    latches: Vec<bool>,
    prior: Prior,
    times: Vec<f64>,
) -> NifResult<Vec<Output>> {
    let mut input = prepare(p, temps, latches, prior, times)?;
    let mut out = Vec::with_capacity(input.times.len() - 1);
    for pair in input.times.windows(2) {
        let row = Row {
            start_s: pair[0],
            end_s: pair[1],
            forcing: Some(&input.forcing),
            enabled: &input.enabled,
        };
        let Ok(r) = input.net.advance(&mut input.state, row) else {
            break;
        };
        out.push(output(r));
    }
    Ok(out)
}

struct Input {
    net: Network,
    state: orbital_mission_analysis_thermal::State,
    times: Vec<f64>,
    forcing: Vec<Forcing>,
    enabled: Vec<bool>,
}

fn prepare(
    p: Parameters,
    temps: Vec<f64>,
    latches: Vec<bool>,
    prior: Prior,
    times: Vec<f64>,
) -> NifResult<Input> {
    let n = p.nodes.len();
    if !(3..=129).contains(&times.len()) || p.bands.len() != n || prior.len() != n {
        return Err(Error::BadArg);
    }
    let (nodes, forcing): (Vec<_>, Vec<_>) = p
        .nodes
        .iter()
        .zip(p.bands)
        .map(|(&(c, q, k, s, r), (survival, operating, active))| {
            (
                Node {
                    capacity_j_k: c,
                    conductance_w_k: k,
                    sink_k: s,
                    survival_k: survival.into(),
                    operating_k: operating.into(),
                },
                Forcing {
                    heat_w: q,
                    extra_conductance_w_k: 0.,
                    emission_w_k4: r,
                    operating: active,
                },
            )
        })
        .unzip();
    let (heaters, enabled): (Vec<_>, Vec<_>) = p
        .heaters
        .into_iter()
        .map(|(node, on_k, off_k, power_w, enabled)| {
            (
                Heater {
                    node,
                    on_k,
                    off_k,
                    power_w,
                },
                enabled,
            )
        })
        .unzip();
    let net =
        Network::new(nodes, p.edges, heaters, p.tolerance, p.budget).map_err(|_| Error::BadArg)?;
    let mut state = net
        .initial(times[0], temps, latches)
        .map_err(|_| Error::BadArg)?;
    // OTP owns historical extrema and strict ties. Seed only the accumulators
    // whose arithmetic depends on preceding chunks.
    for (h, previous) in state.history.iter_mut().zip(prior) {
        if previous.len() != 4 {
            return Err(Error::BadArg);
        }
        for (l, (outside_s, first_crossing_s)) in h.limits.iter_mut().zip(previous) {
            *l = Some(Limit {
                outside_s,
                first_crossing_s,
                margin_k: f64::MAX,
                resolved: false,
            });
        }
    }
    Ok(Input {
        net,
        state,
        times,
        forcing,
        enabled,
    })
}

fn output(r: orbital_mission_analysis_thermal::Report) -> Output {
    let evidence = r
        .evidence
        .iter()
        .map(|h| {
            (
                h.min_k,
                h.max_k,
                h.limits[0].is_some_and(|l| l.resolved),
                h.limits
                    .iter()
                    .flatten()
                    .map(|l| (l.outside_s, l.first_crossing_s))
                    .collect(),
            )
        })
        .collect();
    (
        r.temperatures_k,
        r.decision.latches,
        r.decision.load_w,
        r.retries,
        r.accepted,
        (r.stored_j, r.input_j, r.rejected_j, r.residual_j),
        evidence,
    )
}

use super::battery::*;
use orbital_mission_analysis_power_loop::{Interval, Replay, Storage, Supplied};

type ThermalInput = (Parameters, Vec<f64>, Vec<bool>, Prior, Vec<f64>);

fn paired<S: Storage, T>(
    input: ThermalInput,
    drives: Vec<Drive>,
    storage: S,
    initial: S::State,
    temperature_k: Option<f64>,
    node: Option<usize>,
    encode: fn(S::Step) -> T,
) -> NifResult<Vec<(Output, T)>> {
    let (p, temps, latches, prior, times) = input;
    let mut input = prepare(p, temps, latches, prior, times)?;
    if drives.len() + 1 != input.times.len() {
        return Err(Error::BadArg);
    }
    let mut power = Replay::new(&storage, initial);
    let mut out = Vec::with_capacity(drives.len());
    for (pair, (_, g, l, p)) in input.times.windows(2).zip(drives) {
        let row = Row {
            start_s: pair[0],
            end_s: pair[1],
            forcing: Some(&input.forcing),
            enabled: &input.enabled,
        };
        let interval = Interval {
            start_s: row.start_s,
            end_s: row.end_s,
            input: Some(g),
            load_w: Some(l),
            phase_w: Some(p),
            temperature_k,
        };
        let Ok(report) = orbital_mission_analysis_electrothermal::advance(
            &mut power,
            &mut Supplied,
            &mut input.net,
            &mut input.state,
            interval,
            row,
            node,
        ) else {
            break;
        };
        // Ground exchange has a stricter envelope. Hand this row back
        // before publishing any affected result, including the thermal row.
        if node.is_some()
            && S::heat_j(&report.storage).is_some_and(|j| (j / (pair[1] - pair[0])).abs() > 1e12)
        {
            break;
        }
        out.push((output(report.thermal), encode(report.storage)));
    }
    Ok(out)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn paired_energy(
    input: ThermalInput,
    drives: Vec<Drive>,
    config: EnergyConfig,
    initial: (f64, f64, f64),
) -> NifResult<Vec<(Output, EnergyRow)>> {
    let (model, state) = store(config, initial);
    paired(input, drives, model, state, None, None, energy_row)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn paired_circuit(
    input: ThermalInput,
    drives: Vec<Drive>,
    config: (CellTables, Ratings, Controls, State),
    node: Option<usize>,
) -> NifResult<Vec<(Output, CircuitRow)>> {
    let (tables, ratings, controls, initial) = config;
    let (model, state, temp) = pack(tables, ratings, controls, initial).ok_or(Error::BadArg)?;
    paired(input, drives, model, state, temp, node, circuit_row)
}
