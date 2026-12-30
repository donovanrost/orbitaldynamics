//! Compact thermal replay. Stop at new violations for scalar evidence. A
//! reachable limit uses dense output, with scalar evidence at new crossings.
use super::circuit;
use super::{decode, dot, geometry, grid, motion, Binary, Handle, Model, Panel, Summary};
use orbital_mission_analysis_thermal::{
    diffuse_flux, earth_view_factor, thermostat, Failure, Integrator, MAX,
};
use orbital_trajectory::ephemeris::{Ephemeris, Epoch};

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
    let mut net = net;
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
    let times = grid::epochs(span, &boundaries)?;
    let times = times.get(net.skip..)?;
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
        circuit: net
            .circuit
            .as_ref()
            .map(|c| circuit::Batch::new(c.1, start)),
        battery: battery
            .as_ref()
            .filter(|_| net.circuit.is_none())
            .map(|b| Summary::new(b.3, start)),
    };
    // Geometry changes absorbed power, but emission is fixed for the segment.
    for &(i, _, _, _, _, emission, _) in &net.surfaces {
        net.nodes[i].4 += emission;
    }
    let base: Vec<_> = net.nodes.iter().map(|node| node.1).collect();
    let mut heat = base.clone();
    let mut screen = Integrator::new(n, net.edges, net.tolerance, net.budget)
        .ok()?
        .screen(net.nodes, net.bounds)
        .ok()?;
    let mut flags = out.latches.clone();
    let mut battery = battery;
    let mut continuing = net.continuing_reserve;
    for &end in &times[1..] {
        let Some(epoch) = grid::midpoint(out.last, end) else {
            out.stop = Some(Halt::Epoch);
            break;
        };
        let dt = end - out.last;
        heat.copy_from_slice(&base);
        let mut load = 0.;
        for (latch, &(i, on, off, p, enabled)) in flags.iter_mut().zip(&net.heaters) {
            let (next, w) = thermostat(t[i], *latch, on, off, p, enabled);
            *latch = next;
            if enabled && next {
                load += w;
                heat[i] += w;
            }
        }
        let mut watts = 0.;
        let mut eclipse = false;
        if let Some(radii) = net.radii {
            let src = source.as_ref()?;
            let r = src
                .position_at(Epoch::native(epoch).ok()?)
                .ok()?
                .position_km;
            let g = geometry(r, src.sun_position(epoch)?, radii)?;
            let fraction = g.visible();
            eclipse = fraction == 0.;
            let rotation = if let Some(cmd) = command {
                Some(motion::rotation(cmd, epoch)?)
            } else {
                None
            };
            let d = dot(r, r).sqrt();
            let nadir = r.map(|x| x * (-1. / d));
            let zenith = (-dot(nadir, g.ray)).max(0.);
            for &(i, (x, y, z), w, albedo, ir, _, space) in &net.surfaces {
                let normal = rotation.map_or([x, y, z], |rows| rows.map(|row| dot(row, [x, y, z])));
                let f = earth_view_factor(radii.1 / d, dot(nadir, normal));
                heat[i] += diffuse_flux(
                    w * dot(normal, g.ray).max(0.),
                    fraction,
                    f,
                    zenith,
                    albedo,
                    ir,
                    space,
                );
            }
            if let Some((m, panels, _, _)) = &battery {
                watts = m.panel_watts(&g, fraction, panels, rotation)?;
            }
        } else if !net.surfaces.is_empty() || battery.is_some() {
            return None;
        }
        // Only commit the electrical prefix after the thermal solver accepts.
        let mut candidate = out.circuit;
        if let Some((cell, _, node)) = &net.circuit {
            let (_, _, (base, phase), _) = battery.as_ref()?;
            let temp = match node {
                Some(i) if *i < n => Some(t[*i]),
                Some(_) => return None,
                None => None,
            };
            let Some(cell_heat) =
                candidate
                    .as_mut()?
                    .advance(cell, watts - (*base + load) - *phase, end, temp)
            else {
                out.stop = Some(Halt::BatteryCheck);
                break;
            };
            if let Some(i) = node {
                heat[*i] += cell_heat;
            }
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
        out.circuit = candidate;
        if let Some((m, _, (base, phase), _)) = battery.as_mut().filter(|_| net.circuit.is_none()) {
            let summary = out.battery.as_mut()?;
            let reserve = m.reserve;
            // Scalar replay already recorded this excursion. Keep the
            // physical zero floor and all rate checks. Restore the guard
            // upon recovery so every new crossing gets scalar evidence.
            if continuing && summary.energy.0 < reserve {
                m.reserve = 0.;
            }
            let ok = summary.advance(m, watts - (*base + load) - *phase, end);
            m.reserve = reserve;
            if !ok {
                out.stop = Some(Halt::BatteryCheck);
                break;
            }
            violated |= continuing;
            out.below_reserve += usize::from(continuing);
            continuing = summary.energy.0 < reserve;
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
    Some(out)
}
