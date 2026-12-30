//! Midpoint generation for fixed body panels. Supply kilometres, W/m²,
//! square metres, kelvin and elapsed seconds on one caller-defined time scale.
//! Prepare an [Array], then [Array::replay] contiguous half-open intervals.
//! Split at events before sampling. There is no interpolation, drive history
//! or battery state. Resume at the failed interval with corrected forcing.
pub use orbital_trajectory::Regime;
use orbital_trajectory::{dot, foreground, Depth, V};
pub mod electrical;
use electrical::{Field, Layout};

pub type Rotation = [V; 3];
/// Already oriented normal (or body normal with a supplied rotation), effective m².
pub type PanelPose = ((f64, f64, f64), f64);

#[derive(Debug, Clone, Copy)]
pub struct Panel {
    pub normal: V,
    pub area_m2: f64,
    pub effective_m2: f64,
}
#[derive(Debug, Clone, Copy)]
pub struct Irradiance {
    pub watts_m2: f64,
    pub reference_km: Option<f64>,
}
impl Irradiance {
    #[inline]
    pub fn at(self, range_km: f64) -> f64 {
        if let Some(d) = self.reference_km {
            let ratio = d / range_km;
            self.watts_m2 * ratio * ratio
        } else {
            self.watts_m2
        }
    }
}
#[derive(Debug, Clone, Copy)]
pub struct Bus {
    pub efficiency: f64,
    pub input_limit_w: Option<f64>,
}
impl Bus {
    #[inline]
    pub fn panel(self, fraction: f64, projected: f64, effective_m2: f64) -> f64 {
        fraction
            * projected
            * effective_m2
            * if self.input_limit_w.is_some() {
                1.
            } else {
                self.efficiency
            }
    }
    #[inline]
    pub fn deliver(self, total: f64) -> Option<f64> {
        let w = self
            .input_limit_w
            .map_or(total, |limit| total.min(limit) * self.efficiency);
        (total.is_finite() && (0. ..=1e12).contains(&w)).then_some(w)
    }
}
#[derive(Clone, Copy, Debug)]
pub enum Temperature {
    Fixed(f64),
    Node(usize),
}
/// Reference single-diode parameters after declared life losses. Slopes in A/K and V/K.
#[derive(Clone, Copy, Debug)]
pub struct Reference {
    pub kelvin: f64,
    pub min_k: f64,
    pub max_k: f64,
    pub il: f64,
    pub voc: f64,
    pub a: f64,
    pub alpha: f64,
    pub beta: f64,
    pub shunt: f64,
    pub watts_m2: f64,
}
impl Reference {
    fn translate(self, s: &mut Layout, t: f64) -> Result<(), Error> {
        if !(self.min_k..=self.max_k).contains(&t) {
            return Err(Error::Envelope);
        }
        let dt = t - self.kelvin;
        let a = self.a * t / self.kelvin;
        let il = self.il + self.alpha * dt;
        let voc = self.voc + self.beta * dt;
        if !(il - voc / self.shunt > 1e-8 && (1. ..=150.).contains(&(voc / a))) {
            return Err(Error::Configuration);
        }
        s.il = il;
        s.i0 = (il - voc / self.shunt) / ((voc / a).exp() - 1.);
        s.a = a;
        s.reference = self.watts_m2;
        s.shunt = self.shunt;
        Ok(())
    }
}
#[derive(Clone, Debug)]
pub enum Conversion {
    Rated(Bus),
    /// One temperature source per layout, in channel then string order.
    /// Reference translation overwrites il, i0, a, shunt and reference in each layout.
    Regulated {
        array: electrical::Array,
        reference: Reference,
        temperatures: Vec<Temperature>,
    },
}
#[derive(Clone, Copy, Debug)]
pub enum Shadow {
    Cylinder,
    Disk { solar_radius_km: f64 },
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    Configuration,
    Timeline,
    EpochResolution,
    MissingSun,
    InvalidVector,
    Inside,
    Overlap,
    Depth,
    Range,
    MissingTemperature,
    Envelope,
    Power,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Status {
    Unknown,
    Invalid,
    Infeasible,
}
impl Error {
    pub fn status(self) -> Status {
        match self {
            Self::MissingSun
            | Self::Depth
            | Self::MissingTemperature
            | Self::Envelope
            | Self::EpochResolution => Status::Unknown,
            Self::Power => Status::Infeasible,
            _ => Status::Invalid,
        }
    }
}
#[derive(Debug, Clone, Copy)]
/// Position and Sun vectors use a common body-centred inertial frame.
/// A topocentric ray is derived from the two positions for a finite disk
/// or inverse-square model. The cylinder always uses the supplied unit direction.
pub struct Sample<'a> {
    pub epoch_s: f64,
    pub position_km: V,
    pub sun_direction: V,
    pub sun_position_km: Option<V>,
    /// Active Hamilton body-to-inertial rotation.
    pub wxyz: [f64; 4],
    pub temperatures_k: &'a [Option<f64>],
}
#[derive(Debug, Clone, Copy)]
pub struct Interval<'a> {
    pub start_s: f64,
    pub end_s: f64,
    pub sample: Sample<'a>,
}
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Light {
    pub ray: V,
    pub range_km: Option<f64>,
    pub visible: f64,
    pub regime: Regime,
    pub margin_km: f64,
}
#[derive(Debug, Clone, Copy, PartialEq)]
/// Bus power and accumulated panel power (terminal W for a conditioned array,
/// bus W otherwise). Light is independent of panel attitude.
pub struct Reading {
    pub watts: f64,
    pub total: f64,
    pub light: Light,
}
#[derive(Debug, Clone, Copy, PartialEq)]
/// Per-panel watts are terminal before clipping, bus-side without a clip,
/// or zero for electrical channels where generation belongs to strings.
pub struct PanelReading {
    pub normal: V,
    pub cosine: f64,
    pub incident_w: f64,
    pub watts: f64,
}
#[derive(Debug, Default)]
pub struct Evidence {
    pub panels: Vec<PanelReading>,
    pub operating_points: Vec<(f64, f64)>,
}
#[derive(Debug, PartialEq)]
pub struct Stop {
    pub index: usize,
    pub start_s: f64,
    pub reason: Error,
}
#[derive(Debug, PartialEq)]
pub struct Replay {
    pub rows: Vec<Reading>,
    pub stop: Option<Stop>,
}

fn norm(v: V) -> f64 {
    dot(v, v).sqrt()
}
fn unit(v: V) -> bool {
    (norm(v) - 1.).abs() <= 1e-9
}
fn rotation(q: [f64; 4]) -> Result<Rotation, Error> {
    let [w, x, y, z] = q;
    let n = (w * w + x * x + y * y + z * z).sqrt();
    if !n.is_finite() || n < 1e-12 {
        return Err(Error::InvalidVector);
    }
    let [w, x, y, z] = q.map(|v| v / n);
    Ok([
        [
            1. - 2. * (y * y + z * z),
            2. * (x * y - w * z),
            2. * (x * z + w * y),
        ],
        [
            2. * (x * y + w * z),
            1. - 2. * (x * x + z * z),
            2. * (y * z - w * x),
        ],
        [
            2. * (x * z - w * y),
            2. * (y * z + w * x),
            1. - 2. * (x * x + y * y),
        ],
    ])
}
/// Prepared model and reusable scratch. No state evolves between samples.
pub struct Array {
    panels: Vec<Panel>,
    poses: Vec<PanelPose>,
    body: f64,
    shadow: Shadow,
    flux: Irradiance,
    conversion: Conversion,
    field: Field,
}
impl Array {
    pub fn new(
        panels: Vec<Panel>,
        body_radius_km: f64,
        shadow: Shadow,
        flux: Irradiance,
        mut conversion: Conversion,
    ) -> Result<Self, Error> {
        let positive = |x: f64| x.is_finite() && x > 0.;
        if !(1..=32).contains(&panels.len())
            || panels.iter().any(|p| {
                !unit(p.normal)
                    || !(0. ..=1e8).contains(&p.area_m2)
                    || !p.effective_m2.is_finite()
                    || p.effective_m2 < 0.
            })
            || !positive(body_radius_km)
            || matches!(shadow,Shadow::Disk{solar_radius_km} if !positive(solar_radius_km))
            || !flux.watts_m2.is_finite()
            || flux.watts_m2 < 0.
            || flux.reference_km.is_some_and(|x| !positive(x))
        {
            return Err(Error::Configuration);
        }
        match &mut conversion {
            Conversion::Rated(bus) => {
                if !(0. ..=1.).contains(&bus.efficiency)
                    || bus
                        .input_limit_w
                        .is_some_and(|x| !(0. ..=1e12).contains(&x))
                {
                    return Err(Error::Configuration);
                }
            }
            Conversion::Regulated {
                array,
                reference: r,
                temperatures,
            } => {
                if !array.valid(panels.len())
                    || !(100. ..=600.).contains(&r.min_k)
                    || !(r.min_k..=600.).contains(&r.max_k)
                    || !(r.min_k..=r.max_k).contains(&r.kelvin)
                    || !(100. ..=5000.).contains(&r.watts_m2)
                    || !(1. ..=1e8).contains(&r.shunt)
                    || !(0.001..=2.).contains(&r.a)
                    || !(0. ..=100.).contains(&r.il)
                    || !(0. ..=10.).contains(&r.voc)
                    || !(-1. ..=1.).contains(&r.alpha)
                    || !(-0.1..=0.1).contains(&r.beta)
                {
                    return Err(Error::Configuration);
                }
                let mut temps = temperatures.iter();
                for s in array.channels.iter_mut().flat_map(|ch| &mut ch.strings) {
                    for t in [r.min_k, r.max_k] {
                        r.translate(s, t)?;
                    }
                    if let Temperature::Fixed(t) = *temps.next().ok_or(Error::Configuration)? {
                        r.translate(s, t)?;
                    }
                }
                if temps.next().is_some() {
                    return Err(Error::Configuration);
                }
            }
        }
        let poses = panels
            .iter()
            .map(|p| (p.normal.into(), p.effective_m2))
            .collect();
        Ok(Self {
            panels,
            poses,
            body: body_radius_km,
            shadow,
            flux,
            conversion,
            field: Field::default(),
        })
    }

    fn light(&self, s: Sample<'_>) -> Result<Light, Error> {
        let r = s.position_km;
        let u = s.sun_direction;
        if !unit(u) || !norm(r).is_finite() {
            return Err(Error::InvalidVector);
        }
        if norm(r) <= self.body {
            return Err(Error::Inside);
        }
        let axial = dot(r, u);
        let margin = axial.max(norm(std::array::from_fn(|i| r[i] - u[i] * axial)) - self.body);
        let mut light = Light {
            ray: u,
            range_km: None,
            visible: 1.,
            regime: Regime::None,
            margin_km: margin,
        };
        if let Shadow::Disk { solar_radius_km } = self.shadow {
            let sun = s.sun_position_km.ok_or(Error::MissingSun)?;
            match foreground(r, sun, (solar_radius_km, self.body)) {
                Ok(g) => {
                    (light.visible, light.regime) = g.lighting();
                    light.range_km = Some(g.range);
                    light.ray = g.ray;
                    return Ok(light);
                }
                Err(Depth::Behind) => (),
                Err(Depth::Inside) => return Err(Error::Inside),
                Err(Depth::Overlap) => return Err(Error::Overlap),
                Err(Depth::Unresolved) => return Err(Error::Depth),
                Err(Depth::Invalid) => return Err(Error::InvalidVector),
            }
        } else {
            if margin < 0. {
                light.visible = 0.;
                light.regime = Regime::Umbra
            }
            if self.flux.reference_km.is_none() {
                return Ok(light);
            }
        }
        let sun = s.sun_position_km.ok_or(Error::MissingSun)?;
        let ray = std::array::from_fn(|i| sun[i] - r[i]);
        let d = norm(ray);
        if !d.is_finite() || d <= 0. {
            return Err(Error::Range);
        }
        light.ray = ray.map(|x| x * (1. / d));
        light.range_km = Some(d);
        Ok(light)
    }
    /// Independent point query. Optional evidence is replaced on success.
    pub fn evaluate(
        &mut self,
        s: Sample<'_>,
        mut evidence: Option<&mut Evidence>,
    ) -> Result<Reading, Error> {
        if !s.epoch_s.is_finite() {
            return Err(Error::Timeline);
        }
        let light = self.light(s)?;
        let m = rotation(s.wxyz)?;
        let f = self.flux.at(light.range_km.unwrap_or(1.));
        if !f.is_finite() {
            return Err(Error::Power);
        }
        if let Some(e) = evidence.as_deref_mut() {
            e.panels.clear();
            e.operating_points.clear()
        }
        let mut total = 0.;
        if evidence.is_some() || matches!(self.conversion, Conversion::Rated(_)) {
            for panel in &self.panels {
                let normal = m.map(|row| dot(row, panel.normal));
                let cosine = dot(normal, light.ray).clamp(-1., 1.);
                let projected = f * cosine.max(0.);
                let watts = if let Conversion::Rated(bus) = self.conversion {
                    bus.panel(light.visible, projected, panel.effective_m2)
                } else {
                    0.
                };
                total += watts;
                if let Some(e) = evidence.as_deref_mut() {
                    e.panels.push(PanelReading {
                        normal,
                        cosine,
                        incident_w: projected * panel.area_m2,
                        watts,
                    })
                }
            }
        }
        let watts = match &mut self.conversion {
            Conversion::Rated(bus) => bus.deliver(total).ok_or(Error::Power)?,
            Conversion::Regulated {
                array,
                reference,
                temperatures,
            } => {
                let flux = f * light.visible;
                for (layout, t) in array
                    .channels
                    .iter_mut()
                    .flat_map(|ch| &mut ch.strings)
                    .zip(temperatures)
                {
                    if let Temperature::Node(i) = *t {
                        reference.translate(
                            layout,
                            s.temperatures_k
                                .get(i)
                                .copied()
                                .flatten()
                                .ok_or(Error::MissingTemperature)?,
                        )?;
                    }
                    let c = dot(
                        m.map(|row| dot(row, self.panels[layout.panel].normal)),
                        light.ray,
                    )
                    .clamp(-1., 1.);
                    let g = flux
                        * ((1. + array.cell.b) * c - array.cell.b).max(0.)
                        * array.cell.optical;
                    if layout
                        .groups
                        .iter()
                        .any(|&(_, mask)| g * mask > array.cell.limit)
                    {
                        return Err(Error::Envelope);
                    }
                }
                total = array
                    .outputs(
                        flux,
                        light.ray,
                        &self.poses,
                        Some(m),
                        &mut self.field,
                        |v, i| {
                            if let Some(e) = evidence.as_deref_mut() {
                                e.operating_points.push((v, i))
                            }
                        },
                    )
                    .ok_or(Error::Power)?;
                total
            }
        };
        Ok(Reading {
            watts,
            total,
            light,
        })
    }

    /// Evaluate contiguous [start, end) spans in declaration order. The epoch
    /// must equal `start + (end - start) / 2`. No rows after a stop are visited.
    pub fn replay(&mut self, intervals: &[Interval<'_>]) -> Replay {
        let mut rows = Vec::with_capacity(intervals.len());
        for (
            index,
            &Interval {
                start_s: a,
                end_s: b,
                sample,
            },
        ) in intervals.iter().enumerate()
        {
            let mid = a + (b - a) / 2.;
            let result = if !a.is_finite()
                || !b.is_finite()
                || a >= b
                || (index > 0 && intervals[index - 1].end_s != a)
            {
                Err(Error::Timeline)
            } else if !(a < mid && mid < b) {
                Err(Error::EpochResolution)
            } else if sample.epoch_s != mid {
                Err(Error::Timeline)
            } else {
                self.evaluate(sample, None)
            };
            match result {
                Ok(row) => rows.push(row),
                Err(reason) => {
                    return Replay {
                        rows,
                        stop: Some(Stop {
                            index,
                            start_s: a,
                            reason,
                        }),
                    }
                }
            }
        }
        Replay { rows, stop: None }
    }
}
