//! Compact finite-Sun battery replay. Only supported intervals commit.
//! Keep operation order in sync with Battery.balance and SolarArray.panel_power.
mod grid;
mod motion;
use orbital_solar::{dot, geometry, position, sun_position};
use rustler::{Binary, ResourceArc};

struct Source {
    anchors: Vec<[f64; 7]>,
    sun: Vec<[f64; 4]>,
    gravity: (f64, f64),
}
#[rustler::resource_impl]
impl rustler::Resource for Source {}

fn rows<const N: usize>(bytes: &[u8]) -> Option<Vec<[f64; N]>> {
    if bytes.len() > N * 8 * 100_000 || !bytes.len().is_multiple_of(N * 8) {
        return None;
    }
    let data: Vec<[f64; N]> = bytes
        .chunks_exact(N * 8)
        .map(|row| {
            std::array::from_fn(|i| f64::from_ne_bytes(row[i * 8..i * 8 + 8].try_into().unwrap()))
        })
        .collect();
    (data.len() >= 2
        && data.iter().flatten().all(|x| x.is_finite())
        && data.windows(2).all(|p| p[0][0] < p[1][0]))
    .then_some(data)
}
#[rustler::nif(schedule = "DirtyCpu")]
fn prepare(
    anchors: Binary,
    sun: Binary,
    gravity: (f64, f64),
    step: f64,
) -> Option<ResourceArc<Source>> {
    let anchors = rows(&anchors)?;
    if anchors.windows(2).any(|p| p[1][0] - p[0][0] > step) {
        return None;
    }
    Some(ResourceArc::new(Source {
        anchors,
        sun: rows(&sun)?,
        gravity,
    }))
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
    fn watts(
        &self,
        source: &Source,
        t: f64,
        panels: &[Panel],
        command: Option<motion::Command>,
    ) -> Option<f64> {
        let r = position(&source.anchors, source.gravity, t)?;
        let sun = sun_position(&source.sun, t)?;
        let g = geometry(r, sun, self.radii)?;
        let fraction = g.visible();
        let flux = if let Some(d) = self.distance {
            let ratio = d / g.range;
            self.irradiance * ratio * ratio
        } else {
            self.irradiance
        };
        let rotation = match command {
            Some(cmd) => Some(motion::rotation(cmd, t)?),
            None => None,
        };
        let mut total = 0.;
        for &((x, y, z), area) in panels {
            let normal = rotation.map_or([x, y, z], |rows| rows.map(|row| dot(row, [x, y, z])));
            let projected = flux * dot(normal, g.ray).clamp(0., 1.);
            total += fraction
                * projected
                * area
                * if self.input_limit.is_some() {
                    1.
                } else {
                    self.bus
                };
        }
        let watts = self
            .input_limit
            .map_or(total, |limit| total.min(limit) * self.bus);
        (total.is_finite() && (0. ..=1e12).contains(&watts)).then_some(watts)
    }
}

// Preserve BEAM min/max ties and integer-valued inputs. Tags identify the
// incoming energy (1) and configured capacity (2); computed values are floats.
type Energy = (f64, u8);
#[derive(rustler::NifUnitEnum)]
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
        let deficit = (-net).max(0.);
        if self.energy.0 < m.reserve || m.discharge_limit.is_some_and(|limit| limit < deficit) {
            return false;
        }
        let available = if let Some(limit) = m.charge_limit.filter(|&l| net > l) {
            limit
        } else {
            net
        };
        let power = if available >= 0. {
            available * m.charge
        } else {
            available / m.discharge
        };
        let raw = self.energy.0 + power * dt / 3600.;
        if !raw.is_finite() || raw < m.reserve {
            return false;
        }
        let energy = if m.capacity <= raw {
            (m.capacity, 2)
        } else {
            (if raw > 0. { raw } else { 0. }, 0)
        };
        let curtailed = self.curtailed
            + (net - available).max(0.) * dt / 3600.
            + (raw - m.capacity).max(0.) / m.charge;
        if !curtailed.is_finite() {
            return false;
        }
        // Supported steps cannot draw beyond the discharge limit or zero energy.
        self.curtailed = curtailed;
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
    source: ResourceArc<Source>,
    span: grid::Span,
    boundaries: Binary,
    model: Model,
    pose: (Vec<Panel>, Option<motion::Command>),
    loads: (f64, f64),
    state: (f64, f64, f64),
) -> Option<Summary> {
    let (panels, command) = pose;
    if !(1..=32).contains(&panels.len())
        || span.0 < source.anchors.first()?[0]
        || span.1 > source.anchors.last()?[0]
    {
        return None;
    }
    let times = grid::epochs(span, &boundaries)?;
    let mut acc = Summary::new(state, span.0);
    for &end in &times[1..] {
        let Some(t) = grid::midpoint(acc.last, end) else {
            acc.stop = Some(Stop::EpochResolution);
            break;
        };
        let Some(watts) = model.watts(&source, t, &panels, command) else {
            acc.stop = Some(Stop::SolarInput);
            break;
        };
        if !acc.advance(&model, watts - loads.0 - loads.1, end) {
            acc.stop = Some(Stop::BatteryCheck);
            break;
        }
    }
    Some(acc)
}
#[rustler::nif]
fn available() -> bool {
    true
}
rustler::init!("Elixir.Orbital.MissionAnalysis.Resource.NativeBattery.Kernel");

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
