//! ABI 11 thermal configuration and committed prefix evidence.
use super::{
    circuit, decode, disks, grid, motion, power::Report as _, Binary, Handle, Model, Panel, Summary,
};
use orbital_mission_analysis_electrothermal::screened::{self, Accepted, Storage};
use orbital_mission_analysis_thermal::{surface::Surface as Face, Heater as Switch, MAX};
type Node = (f64, f64, f64, f64, f64);
type Edge = (usize, usize, f64, f64);
type Heater = (usize, f64, f64, f64, bool);
type Surface = (usize, (f64, f64, f64), f64, f64, f64, f64, f64);
type Battery = (Model, Vec<Panel>, (f64, f64), (f64, f64, f64));

#[derive(rustler::NifMap)]
#[rustler(decode)]
struct Network {
    nodes: Vec<Node>,
    edges: Vec<Edge>,
    limits: Vec<(f64, f64)>,
    bounds: Vec<Vec<(f64, f64, f64, bool)>>,
    heaters: Vec<Heater>,
    surfaces: Vec<Surface>,
    radii: Option<(f64, f64)>,
    tolerance: f64,
    budget: usize,
    skip: usize,
    continuing_reserve: bool,
    circuit: Option<(circuit::Cell, circuit::State, Option<usize>)>,
}
#[derive(rustler::NifUnitEnum)]
enum Halt {
    Epoch,
    DenseLimit,
    Integration,
    BatteryCheck,
}
#[derive(rustler::NifMap)]
struct Report {
    temperatures: Vec<f64>,
    lows: Vec<f64>,
    highs: Vec<f64>,
    latches: Vec<bool>,
    joules: f64,
    retries: usize,
    count: usize,
    last: f64,
    battery: Option<Summary>,
    circuit: Option<circuit::Batch>,
    stop: Option<Halt>,
    below_reserve: usize,
    last_violated: bool,
    violated: usize,
    dense_count: usize,
    low_dense: Vec<bool>,
    high_dense: Vec<bool>,
    outside: Vec<Vec<f64>>,
    eclipse_heating: usize,
}

#[rustler::nif(schedule = "DirtyCpu")]
fn thermal(
    source: Option<Handle>,
    span: grid::Span,
    boundaries: Binary,
    net: Network,
    command: Option<motion::Command>,
    battery: Option<Battery>,
    state: (Vec<f64>, Vec<bool>, f64),
) -> Option<Report> {
    let (temps, latches, joules) = state;
    let n = net.nodes.len();
    if !(1..=MAX).contains(&n)
        || temps.len() != n
        || net.limits.len() != n
        || net.bounds.len() != n
        || net.bounds.iter().any(|b| !matches!(b.len(), 2 | 4))
        || latches.len() != net.heaters.len()
        || net.heaters.len() > 16
        || net.edges.len() > 496
        || net.surfaces.len() > 32
        || net.budget > 4096
        || net.edges.iter().any(|e| e.0 >= n || e.1 >= n)
        || net.heaters.iter().any(|h| h.0 >= n)
        || net.surfaces.iter().any(|s| s.0 >= n)
        || battery.as_ref().is_some_and(|b| b.1.len() > 32)
    {
        return None;
    }
    let source = source.map(decode).transpose().ok()?;

    let mesh = grid::mesh(span, &boundaries)?;
    let start = *mesh.epochs().get(net.skip)?;
    let circuit = net
        .circuit
        .as_ref()
        .map(|c| circuit::Batch::new(c.1, start));
    let summary = battery
        .as_ref()
        .filter(|_| circuit.is_none())
        .map(|b| Summary::new(b.3, start));
    let storage = match (&net.circuit, &circuit, &battery, &summary) {
        (Some((cell, _, node)), Some(batch), _, _) => Some(Storage::Circuit {
            pack: cell.pack.as_ref(),
            temperature_k: cell.temperature,
            node: *node,
            state: batch.initial(),
        }),
        (_, _, Some((m, ..)), Some(s)) => Some(Storage::Energy {
            store: m.store(),
            state: s.initial(),
        }),
        _ => None,
    };
    let inputs = screened::Inputs {
        source: source.as_ref(),
        radii: net.radii.map(disks),
        phase: command.map(motion::phase),
        supply: battery
            .as_ref()
            .map(|(m, panels, (base, phase), _)| screened::Supply {
                rated: m.rated(),
                panels,
                base_w: *base,
                phase_w: *phase,
            }),
        storage,
    };
    let network = screened::Network {
        nodes: net.nodes,
        edges: net.edges,
        bounds: net.bounds,
        budget: net.budget,
        tolerance: net.tolerance,
        heaters: net
            .heaters
            .into_iter()
            .map(|(node, on_k, off_k, power_w, enabled)| {
                (
                    Switch {
                        node,
                        on_k,
                        off_k,
                        power_w,
                    },
                    enabled,
                )
            })
            .collect(),
        surfaces: net
            .surfaces
            .into_iter()
            .map(
                |(node, n, direct_w, albedo_w, infrared_w, emission_w_k4, space_w)| Face {
                    node,
                    normal: n.into(),
                    direct_w,
                    albedo_w,
                    infrared_w,
                    emission_w_k4,
                    space_w,
                },
            )
            .collect(),
    };
    let state = screened::State {
        temperatures: temps,
        latches,
        joules,
        continuing_reserve: net.continuing_reserve,
    };
    let (r, (battery, circuit)) = screened::replay(
        &mesh,
        net.skip,
        network,
        inputs,
        state,
        (summary, circuit),
        // Storage above is constructed only with its matching accumulator.
        |(summary, circuit), step, end| match step {
            Accepted::Energy(x) => summary.as_mut().unwrap().accepted(x, end),
            Accepted::Circuit(x) => circuit.as_mut().unwrap().accepted(x, end),
        },
    )?;
    Some(Report {
        battery,
        circuit,
        stop: r.stop.map(Into::into),
        temperatures: r.temperatures,
        lows: r.lows,
        highs: r.highs,
        latches: r.latches,
        joules: r.joules,
        retries: r.retries,
        count: r.count,
        last: r.last,
        below_reserve: r.below_reserve,
        last_violated: r.last_violated,
        violated: r.violated,
        dense_count: r.dense_count,
        low_dense: r.low_dense,
        high_dense: r.high_dense,
        outside: r.outside,
        eclipse_heating: r.eclipse_heating,
    })
}

impl From<screened::Halt> for Halt {
    fn from(h: screened::Halt) -> Self {
        match h {
            screened::Halt::Epoch => Self::Epoch,
            screened::Halt::DenseLimit => Self::DenseLimit,
            screened::Halt::Integration => Self::Integration,
            screened::Halt::Battery => Self::BatteryCheck,
        }
    }
}
