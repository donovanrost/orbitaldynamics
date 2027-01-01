//! Compact thermal screening on the original resource mesh. The first
//! unsupported row belongs to the caller. A missing result discards all
//! tentative evidence, even if an earlier row succeeded.
use orbital_attitude_phase::Phase;
use orbital_mission_analysis_battery_circuit as circuit;
use orbital_mission_analysis_mesh::{Mesh, midpoint};
use orbital_mission_analysis_power_balance as energy;
use orbital_mission_analysis_power_loop::{supported_circuit, supported_energy};
use orbital_mission_analysis_solar::{
    PanelPose,
    orbit::{Rated, geometry},
};
use orbital_mission_analysis_thermal::{
    Bound, Coefficients, Coupling, Failure, Heater, Integrator, MAX,
    surface::{Illumination, Surface},
    thermostat,
};
use orbital_trajectory::{DiskRadii, Source};

#[derive(Clone, Debug)]
pub struct Network {
    pub nodes: Vec<Coefficients>,
    pub edges: Vec<Coupling>,
    pub bounds: Vec<Vec<Bound>>,
    pub heaters: Vec<(Heater, bool)>,
    pub surfaces: Vec<Surface>,
    pub tolerance: f64,
    pub budget: usize,
}
#[derive(Clone, Copy, Debug)]
pub struct Supply<'a> {
    pub rated: Rated,
    pub panels: &'a [PanelPose],
    pub base_w: f64,
    pub phase_w: f64,
}

#[derive(Clone, Copy, Debug)]
pub enum Storage<'a> {
    Energy {
        store: energy::Store,
        state: energy::State,
    },
    Circuit {
        pack: Option<&'a circuit::Pack>,
        state: circuit::State,
        temperature_k: Option<f64>,
        node: Option<usize>,
    },
}

/// Supply both rated generation and storage for a paired replay.
/// Without radii, only an unpaired network without surfaces is supported.
pub struct Inputs<'a> {
    pub source: Option<&'a Source<'a>>,
    pub radii: Option<DiskRadii>,
    pub phase: Option<Phase>,
    pub supply: Option<Supply<'a>>,
    pub storage: Option<Storage<'a>>,
}
#[derive(Clone, Debug)]
pub struct State {
    pub temperatures: Vec<f64>,
    pub latches: Vec<bool>,
    pub joules: f64,
    pub continuing_reserve: bool,
}
pub enum Accepted<'a> {
    Energy(&'a energy::Step),
    Circuit(&'a circuit::Step),
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Halt {
    Epoch,
    DenseLimit,
    Integration,
    Battery,
}

impl core::fmt::Display for Halt {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Epoch => f.write_str("invalid thermal epoch"),
            Self::DenseLimit => f.write_str("thermal dense output limit reached"),
            Self::Integration => f.write_str("thermal integration failed"),
            Self::Battery => f.write_str("battery replay failed"),
        }
    }
}

impl core::error::Error for Halt {}

#[derive(Debug)]
pub struct Report<'a> {
    /// Physical state after the last accepted row, including accumulated
    /// unserved energy even when a ground summary omits that counter.
    pub storage: Option<Storage<'a>>,
    pub continuing_reserve: bool,
    pub temperatures: Vec<f64>,
    pub lows: Vec<f64>,
    pub highs: Vec<f64>,
    pub latches: Vec<bool>,
    pub joules: f64,
    pub retries: usize,
    pub count: usize,
    pub last: f64,
    pub stop: Option<Halt>,
    pub below_reserve: usize,
    pub last_violated: bool,
    pub violated: usize,
    pub dense_count: usize,
    pub low_dense: Vec<bool>,
    pub high_dense: Vec<bool>,
    pub outside: Vec<Vec<f64>>,
    pub eclipse_heating: usize,
}

/// Keep the accumulator local to this call. Only the returned evidence is
/// committed. For continuation, copy outside seconds into the original
/// bounds and resume with the returned state at skip + count.
pub fn replay<'a, E>(
    mesh: &Mesh,
    skip: usize,
    mut net: Network,
    inputs: Inputs<'a>,
    state: State,
    mut evidence: E,
    mut record: impl FnMut(&mut E, Accepted<'_>, f64),
) -> Option<(Report<'a>, E)> {
    let State {
        temperatures: temps,
        latches,
        joules,
        continuing_reserve,
    } = state;
    let Inputs {
        source,
        radii,
        phase,
        supply,
        storage,
    } = inputs;
    let n = net.nodes.len();
    if !(1..=MAX).contains(&n)
        || temps.len() != n
        || net.bounds.len() != n
        || net.bounds.iter().any(|b| !matches!(b.len(), 2 | 4))
        || latches.len() != net.heaters.len()
        || net.heaters.iter().any(|(h, _)| h.node >= n)
        || net.surfaces.iter().any(|s| s.node >= n)
    {
        return None;
    }
    let times = mesh.epochs().get(skip..)?;
    let start = *times.first()?;
    let mut t = [0.; MAX];
    t[..n].copy_from_slice(&temps);
    let mut out = Report {
        temperatures: temps.clone(),
        lows: temps.clone(),
        highs: temps,
        latches,
        joules,
        retries: 0,
        count: 0,
        last: start,
        stop: None,
        below_reserve: 0,
        last_violated: false,
        violated: 0,
        dense_count: 0,
        low_dense: vec![false; n],
        high_dense: vec![false; n],
        outside: net
            .bounds
            .iter()
            .map(|b| b.iter().map(|v| v.2).collect())
            .collect(),
        eclipse_heating: 0,
        storage,
        continuing_reserve,
    };
    for surface in &net.surfaces {
        net.nodes[surface.node].4 += surface.emission_w_k4;
    }
    let base: Vec<_> = net.nodes.iter().map(|node| node.1).collect();
    let mut heat = base.clone();
    let mut screen = Integrator::new(n, net.edges, net.tolerance, net.budget)
        .ok()?
        .screen(net.nodes, net.bounds)
        .ok()?;
    let mut flags = out.latches.clone();
    for &end in &times[1..] {
        let Some(epoch) = midpoint(out.last, end) else {
            out.stop = Some(Halt::Epoch);
            break;
        };
        let dt = end - out.last;
        heat.copy_from_slice(&base);
        let mut load = 0.;

        for (latch, &(h, enabled)) in flags.iter_mut().zip(&net.heaters) {
            let (next, w) = thermostat(t[h.node], *latch, h.on_k, h.off_k, h.power_w, enabled);
            *latch = next;
            if enabled && next {
                load += w;
                heat[h.node] += w;
            }
        }
        let mut watts = 0.;
        let mut eclipse = false;
        if let Some(radii) = radii {
            let (r, g) = geometry(source?, epoch, radii)?;
            let fraction = g.visible();
            eclipse = fraction == 0.;
            let rotation = phase.map(|cmd| cmd.rotation_at(epoch)).transpose().ok()?;
            let light = Illumination::new(r, g.ray, fraction, radii.occulter_km, rotation);
            for surface in &net.surfaces {
                heat[surface.node] += light.absorbed_w(surface);
            }
            if let Some(b) = supply {
                watts = b.rated.panel_watts(&g, fraction, b.panels, rotation)?;
            }
        } else if !net.surfaces.is_empty() || supply.is_some() {
            return None;
        }
        let net_w = |b: Supply<'_>| watts - (b.base_w + load) - b.phase_w;
        // A linked cell contributes heat to this trial. Do not publish it
        // or its electrical evidence before screening succeeds.
        let mut candidate = None;
        if let Some(Storage::Circuit {
            pack,
            state,
            temperature_k,
            node,
        }) = out.storage
        {
            let temp = match node {
                Some(i) => Some(*t[..n].get(i)?),
                None => temperature_k,
            };
            let Some(step) = supported_circuit(pack, state, temp, net_w(supply?), dt) else {
                out.stop = Some(Halt::Battery);
                break;
            };
            if let Some(i) = node {
                heat[i] += step.heat_j / dt;
            }
            candidate = Some(step);
        }
        let scan = match screen.advance(&t[..n], dt, &heat) {
            Ok(scan) => scan,
            Err(reason) => {
                out.stop = Some(if reason == Failure::DenseLimit {
                    Halt::DenseLimit
                } else {
                    Halt::Integration
                });
                break;
            }
        };
        let mut violated = scan.violated;

        match &mut out.storage {
            Some(Storage::Circuit { state, .. }) => {
                let step = candidate?;
                *state = step.state;
                record(&mut evidence, Accepted::Circuit(&step), end);
            }
            Some(Storage::Energy { store, state }) => {
                // Screen may have updated its private outside totals. On
                // refusal those die with the screen, never reaching out.
                let Some(step) =
                    supported_energy(*store, *state, net_w(supply?), dt, out.continuing_reserve)
                else {
                    out.stop = Some(Halt::Battery);
                    break;
                };
                *state = step.state;
                record(&mut evidence, Accepted::Energy(&step), end);
                violated |= out.continuing_reserve;
                out.below_reserve += usize::from(out.continuing_reserve);
                out.continuing_reserve = state.energy_wh < store.reserve_wh;
            }
            None => {}
        }
        out.last_violated = violated;
        out.violated += usize::from(violated);
        out.dense_count += usize::from(scan.any);
        for i in 0..n {
            if out.count == 0 || scan.low[i] < out.lows[i] {
                out.low_dense[i] = scan.dense[i];
                out.lows[i] = scan.low[i];
            }
            if out.count == 0 || scan.high[i] > out.highs[i] {
                out.high_dense[i] = scan.dense[i];
                out.highs[i] = scan.high[i];
            }
            if scan.dense[i] {
                let row = &scan.outside[i];
                let len = out.outside[i].len();
                out.outside[i].copy_from_slice(&row[..len]);
            }
        }
        t = scan.temperatures;
        out.latches.copy_from_slice(&flags);
        out.eclipse_heating += usize::from(eclipse && load > 0.);
        out.joules += load * dt;
        out.retries += scan.retries;
        out.count += 1;
        out.last = end;
    }
    out.temperatures.copy_from_slice(&t[..n]);
    Some((out, evidence))
}
