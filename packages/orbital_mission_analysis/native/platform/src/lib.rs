//! Compact finite-Sun battery replay. Only supported intervals commit.
//! Keep operation order in sync with Battery.balance and SolarArray.panel_power.
mod arrays;
mod circuit;
mod electrical;
mod grid;
mod hold;
mod motion;
mod thermal;
mod wheels;
use orbital_trajectory::{contacts, dot, geometry, Source};
use orbital_trajectory_nif::{decode, Handle};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};

#[rustler::nif(schedule = "DirtyCpu")]
fn solar_contacts(
    handle: Handle,
    grid: Binary,
    radii: (f64, f64),
    controls: (f64, usize, usize, f64),
) -> Option<contacts::Report> {
    contacts::search(&decode(handle).ok()?, &grid, radii, controls)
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
        let (position, data) = src.state(f64::from_ne_bytes(*bytes)).ok_or(Error::BadArg)?;
        for (b, n) in row[..24].as_chunks_mut::<8>().0.iter_mut().zip(position) {
            b.copy_from_slice(&n.to_be_bytes())
        }
        row[24..].copy_from_slice(&data);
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
    fn watts<const ELECTRICAL: bool>(
        &self,
        source: &Source,
        t: f64,
        panels: &[Panel],
        command: Option<motion::Command>,
        array: Option<&electrical::Array>,
    ) -> Option<f64> {
        let r = source.position(t)?;
        let sun = source.sun_position(t)?;
        let g = geometry(r, sun, self.radii)?;
        let fraction = g.visible();
        let rotation = match command {
            Some(cmd) => Some(motion::rotation(cmd, t)?),
            None => None,
        };
        if ELECTRICAL {
            array?.watts(self.flux(g.range) * fraction, g.ray, panels, rotation)
        } else {
            self.panel_watts(&g, fraction, panels, rotation)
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
        let dt = end - self.last;
        use orbital_mission_analysis_power_balance::{Source, State, Store};
        let store = Store {
            capacity_wh: m.capacity,
            reserve_wh: m.reserve,
            charge_efficiency: m.charge,
            discharge_efficiency: m.discharge,
            max_charge_bus_w: m.charge_limit,
            max_discharge_bus_w: m.discharge_limit,
        };
        let state = State {
            energy_wh: self.energy.0,
            unserved_wh: self.unserved,
            curtailed_wh: self.curtailed,
        };
        let Ok(x) = store.advance(state, net, dt) else {
            return false;
        };
        if x.reserve_margin_wh < 0.
            || x.supply_margin_wh < 0.
            || x.discharge_margin_w.is_some_and(|v| v < 0.)
        {
            return false;
        }
        let raw = x.raw_wh;
        let deficit = (-net).max(0.);
        let energy = (
            x.state.energy_wh,
            if x.energy_source == Source::Capacity {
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
        true
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn replay(
    source: Handle,
    span: grid::Span,
    boundaries: Binary,
    model: Model,
    pose: (Vec<Panel>, Option<motion::Command>),
    loads: (f64, f64),
    state: (f64, f64, f64),
) -> Option<Summary> {
    replay_store::<_, false>(
        source,
        span,
        boundaries,
        &model,
        (pose, None),
        loads,
        Summary::new(state, span.0),
    )
}

#[rustler::nif(schedule = "DirtyCpu")]
fn circuit(
    source: Handle,
    span: grid::Span,
    boundaries: Binary,
    model: Model,
    pose: (Vec<Panel>, Option<motion::Command>),
    loads: (f64, f64),
    state: (circuit::Cell, circuit::State),
) -> Option<circuit::Batch> {
    replay_store::<_, false>(
        source,
        span,
        boundaries,
        &model,
        (pose, None),
        loads,
        (&state.0, circuit::Batch::new(state.1, span.0)),
    )
    .map(|s| s.1)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn electrical_replay(
    source: Handle,
    span: grid::Span,
    boundaries: Binary,
    model: (Model, electrical::Array, Option<electrical::shadow::Scene>),
    pose: (Vec<Panel>, Option<motion::Command>),
    loads: (f64, f64),
    state: (f64, f64, f64),
) -> Option<(Summary, Vec<f64>, usize)> {
    replay_electrical(
        source,
        span,
        boundaries,
        model,
        pose,
        loads,
        Summary::new(state, span.0),
    )
}

#[rustler::nif(schedule = "DirtyCpu")]
fn electrical_circuit(
    source: Handle,
    span: grid::Span,
    boundaries: Binary,
    model: (Model, electrical::Array, Option<electrical::shadow::Scene>),
    pose: (Vec<Panel>, Option<motion::Command>),
    loads: (f64, f64),
    state: (circuit::Cell, circuit::State),
) -> Option<(circuit::Batch, Vec<f64>, usize)> {
    replay_electrical(
        source,
        span,
        boundaries,
        model,
        pose,
        loads,
        (&state.0, circuit::Batch::new(state.1, span.0)),
    )
    .map(|(s, t, n)| (s.1, t, n))
}

fn replay_electrical<S: Storage>(
    source: Handle,
    span: grid::Span,
    boundaries: Binary,
    (model, array, scene): (Model, electrical::Array, Option<electrical::shadow::Scene>),
    pose: Pose,
    loads: (f64, f64),
    mut acc: S,
) -> Option<(S, Vec<f64>, usize)> {
    let Some(mut scene) = scene else {
        return replay_store::<_, true>(
            source,
            span,
            boundaries,
            &model,
            (pose, Some(&array)),
            loads,
            acc,
        )
        .map(|s| (s, vec![], 0));
    };
    let source = decode(source).ok()?;
    let mut partial = 0;
    let mut sample = electrical::shadow::Sample::default();
    let mut shaded = array.clone();
    let mut field = electrical::Field::default();
    let times = grid::epochs(span, &boundaries)?;
    for &end in &times[1..] {
        let dt = end - acc.last();
        let Some(t) = grid::midpoint(acc.last(), end) else {
            acc.stop(Stop::EpochResolution);
            break;
        };
        let g = geometry(source.position(t)?, source.sun_position(t)?, model.radii)?;
        let rotation = match pose.1 {
            Some(cmd) => Some(motion::rotation(cmd, t)?),
            None => None,
        };
        let visible = g.visible();
        scene.sample(g.ray, rotation, visible > 0., &mut sample)?;
        let active = if sample.clear() {
            &array
        } else {
            sample.array(&scene, &array, &mut shaded)?;
            &shaded
        };
        let Some(watts) = active.evaluate(
            model.flux(g.range) * visible,
            g.ray,
            &pose.0,
            rotation,
            &mut field,
        ) else {
            acc.stop(Stop::SolarInput);
            break;
        };
        if !acc.step(&model, watts - loads.0 - loads.1, end) {
            acc.stop(Stop::BatteryCheck);
            break;
        }
        partial += scene.commit(&sample, dt) as usize;
    }
    Some((acc, scene.seconds, partial))
}

trait Storage {
    fn last(&self) -> f64;
    fn stop(&mut self, reason: Stop);
    fn step(&mut self, m: &Model, net: f64, end: f64) -> bool;
}
impl Storage for Summary {
    fn last(&self) -> f64 {
        self.last
    }
    fn stop(&mut self, reason: Stop) {
        self.stop = Some(reason)
    }
    fn step(&mut self, m: &Model, net: f64, end: f64) -> bool {
        self.advance(m, net, end)
    }
}
impl Storage for (&circuit::Cell, circuit::Batch) {
    fn last(&self) -> f64 {
        self.1.last
    }
    fn stop(&mut self, reason: Stop) {
        self.1.stop = Some(reason)
    }
    fn step(&mut self, _: &Model, net: f64, end: f64) -> bool {
        self.1.advance(self.0, net, end, None).is_some()
    }
}
type Pose = (Vec<Panel>, Option<motion::Command>);
fn replay_store<S: Storage, const ELECTRICAL: bool>(
    source: Handle,
    span: grid::Span,
    boundaries: Binary,
    model: &Model,
    generation: (Pose, Option<&electrical::Array>),
    loads: (f64, f64),
    mut acc: S,
) -> Option<S> {
    let source = decode(source).ok()?;
    let ((panels, command), array) = generation;
    if !(1..=32).contains(&panels.len()) || span.0 < source.first() || span.1 > source.last() {
        return None;
    }
    let times = grid::epochs(span, &boundaries)?;

    for &end in &times[1..] {
        let Some(t) = grid::midpoint(acc.last(), end) else {
            acc.stop(Stop::EpochResolution);
            break;
        };
        let Some(watts) = model.watts::<ELECTRICAL>(&source, t, &panels, command, array) else {
            acc.stop(Stop::SolarInput);
            break;
        };
        if !acc.step(model, watts - loads.0 - loads.1, end) {
            acc.stop(Stop::BatteryCheck);
            break;
        }
    }
    Some(acc)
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
