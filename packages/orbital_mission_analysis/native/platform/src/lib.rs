//! Compact finite-Sun battery replay over the shared host power loop.
//! ABI 11 owns source lookups, supported-prefix selection and BEAM reports.
//! Keep operation order in sync with Battery.balance and SolarArray.panel_power.
mod arrays;
mod circuit;
mod electrical;
mod grid;
mod hold;
mod motion;
mod power;
mod thermal;
mod wheels;
use orbital_mission_analysis_power_balance as balance;
use orbital_trajectory::ephemeris::{Ephemeris, Epoch};
use orbital_trajectory::{contacts, dot, foreground, DiskRadii, Geometry, Source, V};
use orbital_trajectory_nif::{decode, encode, Handle};
use power::{Panels, Pose, Regulated, Report};
use rustler::{Binary, Encoder, Env, Error, NifResult, OwnedBinary, Term};

fn disks((source_km, occulter_km): (f64, f64)) -> DiskRadii {
    DiskRadii {
        source_km,
        occulter_km,
    }
}

fn geometry(r: V, sun: V, radii: (f64, f64)) -> Option<Geometry> {
    foreground(r, sun, disks(radii)).ok()
}

struct ContactReport(contacts::Report);
impl Encoder for ContactReport {
    fn encode<'a>(&self, env: Env<'a>) -> Term<'a> {
        let mut groups = Term::list_new_empty(env);
        for group in self.0.roots.iter().rev() {
            let mut roots = Term::list_new_empty(env);
            for r in group.iter().rev() {
                roots =
                    roots.list_prepend((r.lower_s, r.upper_s, r.midpoint_s, r.rising, r.margin));
            }
            groups = groups.list_prepend(roots);
        }
        (self.0.queries, self.0.evaluations, groups).encode(env)
    }
}
fn orbit_position(source: &Source, t: f64) -> Option<orbital_trajectory::V> {
    Some(source.position_at(Epoch::native(t).ok()?).ok()?.position_km)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn solar_contacts(
    handle: Handle,
    grid: Binary,
    radii: (f64, f64),
    controls: (f64, usize, usize, f64),
) -> Option<ContactReport> {
    let (time_tolerance_s, max_iterations, max_evaluations, near_zero_margin) = controls;
    contacts::search_records(
        &decode(handle).ok()?,
        orbital_trajectory_nif::grid(&grid)?,
        disks(radii),
        contacts::ContactControls {
            time_tolerance_s,
            max_iterations,
            max_evaluations,
            near_zero_margin,
        },
    )
    .ok()
    .map(ContactReport)
}
#[rustler::nif(schedule = "DirtyCpu")]
fn states<'a>(env: Env<'a>, src: Handle<'a>, times: Binary<'a>) -> NifResult<Binary<'a>> {
    let src = decode(src)?;
    if times.is_empty() || !times.len().is_multiple_of(8) || times.len() > 4096 * 8 {
        return Err(Error::BadArg);
    }
    let epochs = times.as_chunks::<8>().0;
    let mut out = OwnedBinary::new(epochs.len() * 152).ok_or(Error::BadArg)?;
    for (row, bytes) in out.as_chunks_mut::<152>().0.iter_mut().zip(epochs) {
        let report = src
            .ground_report(f64::from_ne_bytes(*bytes))
            .map_err(|_| Error::BadArg)?;
        for (b, n) in row[..24]
            .as_chunks_mut::<8>()
            .0
            .iter_mut()
            .zip(report.inertial_km)
        {
            b.copy_from_slice(&n.to_be_bytes())
        }
        row[24..].copy_from_slice(&encode(&report));
    }
    Ok(out.release(env))
}
#[derive(rustler::NifMap)]
struct Model {
    radii: (f64, f64),
    irradiance: f64,
    distance: Option<f64>,
    input_limit: Option<f64>,
    bus: f64,
    capacity: f64,
    reserve: f64,
    charge: f64,
    discharge: f64,
    charge_limit: Option<f64>,
    discharge_limit: Option<f64>,
}

type Panel = ((f64, f64, f64), f64);
impl Model {
    fn flux(&self, range: f64) -> f64 {
        orbital_mission_analysis_solar::Irradiance {
            watts_m2: self.irradiance,
            reference_km: self.distance,
        }
        .at(range)
    }
    fn conversion(&self) -> orbital_mission_analysis_solar::Bus {
        orbital_mission_analysis_solar::Bus {
            efficiency: self.bus,
            input_limit_w: self.input_limit,
        }
    }
    fn panel_watts(
        &self,
        g: &orbital_trajectory::Geometry,
        fraction: f64,
        panels: &[Panel],
        rotation: Option<motion::Rotation>,
    ) -> Option<f64> {
        let flux = self.flux(g.range);
        let mut total = 0.;
        for &((x, y, z), area) in panels {
            let normal = rotation.map_or([x, y, z], |rows| rows.map(|row| dot(row, [x, y, z])));
            let projected = flux * dot(normal, g.ray).clamp(0., 1.);
            total += self.conversion().panel(fraction, projected, area);
        }
        self.conversion().deliver(total)
    }
}

// Preserve BEAM min/max ties and integer-valued inputs. Tags identify the
// incoming energy (1) and configured capacity (2); computed values are floats.
type Energy = (f64, u8);
#[derive(rustler::NifUnitEnum, Clone, Copy)]
enum Stop {
    EpochResolution,
    SolarInput,
    BatteryCheck,
}

#[derive(rustler::NifMap)]
struct Summary {
    energy: Energy,
    low: Energy,
    high: Energy,
    supply: Energy,
    unserved: f64,
    curtailed: f64,
    deficit: f64,
    count: usize,
    last: f64,
    stop: Option<Stop>,
}
impl Summary {
    fn new((e, u, c): (f64, f64, f64), start: f64) -> Self {
        let initial = (e, 1);
        Self {
            energy: initial,
            low: initial,
            high: initial,
            supply: initial,
            unserved: u,
            curtailed: c,
            deficit: 0.,
            count: 0,
            last: start,
            stop: None,
        }
    }
    fn advance(&mut self, m: &Model, net: f64, end: f64) -> bool {
        let Some(x) = m.supported(self.initial(), net, end - self.last) else {
            return false;
        };
        self.accepted(&x, end);
        true
    }
}
impl Model {
    fn supported(&self, state: balance::State, net: f64, dt: f64) -> Option<balance::Step> {
        let store = balance::Store {
            capacity_wh: self.capacity,
            reserve_wh: self.reserve,
            charge_efficiency: self.charge,
            discharge_efficiency: self.discharge,
            max_charge_bus_w: self.charge_limit,
            max_discharge_bus_w: self.discharge_limit,
        };
        let x = store.advance(state, net, dt).ok()?;
        if x.reserve_margin_wh < 0.
            || x.supply_margin_wh < 0.
            || x.discharge_margin_w.is_some_and(|v| v < 0.)
        {
            return None;
        }
        Some(x)
    }
}
impl Report for Summary {
    type Model = Model;
    fn stop(&mut self, reason: Stop) {
        self.stop = Some(reason)
    }
    fn initial(&self) -> balance::State {
        balance::State {
            energy_wh: self.energy.0,
            unserved_wh: self.unserved,
            curtailed_wh: self.curtailed,
        }
    }
    fn accepted(&mut self, x: &balance::Step, end: f64) {
        let raw = x.raw_wh;
        let deficit = (-x.net_w).max(0.);
        let energy = (
            x.state.energy_wh,
            if x.energy_source == balance::Source::Capacity {
                2
            } else {
                0
            },
        );
        self.curtailed = x.state.curtailed_wh;
        if energy.0 < self.low.0 {
            self.low = energy;
        }
        if energy.0 > self.high.0 {
            self.high = energy;
        }
        if raw < self.supply.0 {
            self.supply = (raw, 0);
        }
        self.energy = energy;
        self.deficit = self.deficit.max(deficit);
        self.count += 1;
        self.last = end;
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn replay(
    source: Handle,
    span: grid::Span,
    boundaries: Binary,
    model: Model,
    pose: Pose,
    loads: (f64, f64),
    state: (f64, f64, f64),
) -> Option<Summary> {
    rated(
        source,
        span,
        boundaries,
        &model,
        pose,
        loads,
        (&model, Summary::new(state, span.0)),
    )
}

#[rustler::nif(schedule = "DirtyCpu")]
fn circuit(
    source: Handle,
    span: grid::Span,
    boundaries: Binary,
    model: Model,
    pose: Pose,
    loads: (f64, f64),
    state: (circuit::Cell, circuit::State),
) -> Option<circuit::Batch> {
    rated(
        source,
        span,
        boundaries,
        &model,
        pose,
        loads,
        (&state.0, circuit::Batch::new(state.1, span.0)),
    )
}

#[rustler::nif(schedule = "DirtyCpu")]
fn electrical_replay(
    source: Handle,
    span: grid::Span,
    boundaries: Binary,
    model: (Model, electrical::Array, Option<electrical::shadow::Scene>),
    pose: Pose,
    loads: (f64, f64),
    state: (f64, f64, f64),
) -> Option<(Summary, Vec<f64>, usize)> {
    replay_electrical(
        source,
        span,
        boundaries,
        (&model.0, model.1, model.2),
        pose,
        loads,
        (&model.0, Summary::new(state, span.0)),
    )
}

#[rustler::nif(schedule = "DirtyCpu")]
fn electrical_circuit(
    source: Handle,
    span: grid::Span,
    boundaries: Binary,
    model: (Model, electrical::Array, Option<electrical::shadow::Scene>),
    pose: Pose,
    loads: (f64, f64),
    state: (circuit::Cell, circuit::State),
) -> Option<(circuit::Batch, Vec<f64>, usize)> {
    replay_electrical(
        source,
        span,
        boundaries,
        (&model.0, model.1, model.2),
        pose,
        loads,
        (&state.0, circuit::Batch::new(state.1, span.0)),
    )
}

fn rated<R: Report>(
    source: Handle,
    span: grid::Span,
    boundaries: Binary,
    model: &Model,
    pose: Pose,
    loads: (f64, f64),
    storage: (&R::Model, R),
) -> Option<R> {
    let mut panels = Panels {
        source: decode(source).ok()?,
        model,
        pose,
    };
    if !panels.covered(span) {
        return None;
    }
    let times = grid::epochs(span, &boundaries)?;
    power::prefix(&mut panels, &times, loads, storage)
}

fn replay_electrical<R: Report>(
    source: Handle,
    span: grid::Span,
    boundaries: Binary,
    (model, array, scene): (&Model, electrical::Array, Option<electrical::shadow::Scene>),
    pose: Pose,
    loads: (f64, f64),
    storage: (&R::Model, R),
) -> Option<(R, Vec<f64>, usize)> {
    let panels = Panels {
        source: decode(source).ok()?,
        model,
        pose,
    };
    if scene.is_none() && !panels.covered(span) {
        return None;
    }
    let mut generation = Regulated::new(panels, array, scene);
    let times = grid::epochs(span, &boundaries)?;
    let report = power::prefix(&mut generation, &times, loads, storage)?;
    Some(generation.finish(report))
}

#[rustler::nif]
fn abi_version() -> u32 {
    11
}
rustler::init!("Elixir.Orbital.MissionAnalysis.Native.KernelV11");

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn clipping_and_first_unsupported_interval() {
        let mut model = Model {
            radii: (695700., 6378.),
            irradiance: 1361.,
            distance: None,
            input_limit: None,
            bus: 1.,
            capacity: 50.,
            reserve: 10.,
            charge: 0.8,
            discharge: 0.5,
            charge_limit: Some(5.),
            discharge_limit: Some(20.),
        };
        let mut acc = Summary::new((49., 0., 0.), 0.);
        assert!(acc.advance(&model, 10., 3600.));
        assert_eq!(acc.energy, (50., 2));
        assert_eq!(acc.curtailed, 8.75);
        assert!(acc.advance(&model, -20., 7200.));
        assert_eq!(acc.low, (10., 0));
        assert!(!acc.advance(&model, -1., 7300.));
        model.reserve = 0.;
        assert!(!acc.advance(&model, -21., 7300.));
        assert_eq!((acc.count, acc.last, acc.energy), (2, 7200., (10., 0)));
    }
}

#[test]
fn platform_radii_are_source_first() {
    let radii = disks((5., 1.));
    assert_eq!(
        radii,
        DiskRadii {
            source_km: 5.,
            occulter_km: 1.
        }
    );
    assert!(geometry([2., 0., 0.], [100., 0., 0.], (5., 1.)).is_some());
    assert!(geometry([-10., 0., 0.], [-15., 0., 0.], (2., 1.)).is_none());
}
