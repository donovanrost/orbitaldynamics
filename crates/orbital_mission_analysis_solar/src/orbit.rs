//! Midpoint replay on a prescribed orbit. Use the original UTC phase clock.
//! A shaded lookup or wiring failure invalidates the entire tentative batch.
mod direct;
use super::{
    electrical::{Field, Prepared},
    shadow, Bus, Irradiance, PanelPose, Rotation,
};
pub use direct::Direct;
use orbital_attitude_phase::Phase;
use orbital_trajectory::{
    dot,
    ephemeris::{Ephemeris, Epoch},
    foreground, DiskRadii, Geometry, Source, V,
};

#[inline]
pub fn orbit_position(source: &Source<'_>, t: f64) -> Option<V> {
    Some(source.position_at(Epoch::native(t).ok()?).ok()?.position_km)
}
/// Resolve orbit before Sun, rejecting every unsupported foreground depth.
#[inline]
pub fn geometry(source: &Source<'_>, t: f64, radii: DiskRadii) -> Option<(V, Geometry)> {
    let r = orbit_position(source, t)?;
    Some((r, foreground(r, source.sun_position(t).ok()?, radii).ok()?))
}

#[derive(Clone, Copy, Debug)]
pub struct Rated {
    pub irradiance: Irradiance,
    pub bus: Bus,
}
impl Rated {
    #[inline]
    pub fn panel_watts(
        self,
        g: &Geometry,
        fraction: f64,
        panels: &[PanelPose],
        rotation: Option<Rotation>,
    ) -> Option<f64> {
        let flux = self.irradiance.at(g.range);
        let mut total = 0.;
        for &((x, y, z), area) in panels {
            let normal = rotation.map_or([x, y, z], |rows| rows.map(|row| dot(row, [x, y, z])));
            let projected = flux * dot(normal, g.ray).clamp(0., 1.);
            total += self.bus.panel(fraction, projected, area);
        }
        self.bus.deliver(total)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Refusal {
    /// Discard this batch, including any previous rows.
    Abort,
    /// Retain completed rows and retry at this interval.
    SolarInput,
}

impl core::fmt::Display for Refusal {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Abort => f.write_str("solar evaluation aborted"),
            Self::SolarInput => f.write_str("invalid solar input"),
        }
    }
}

impl core::error::Error for Refusal {}

/// Supply inertial normals without a phase, body normals with one.
pub struct Panels<'a> {
    pub source: &'a Source<'a>,
    pub radii: DiskRadii,
    pub irradiance: Irradiance,
    pub bus: Bus,
    pub panels: Vec<PanelPose>,
    pub phase: Option<Phase>,
}
impl Panels<'_> {
    /// Preflight for clear batches only. Shaded replay resolves each row lazily.
    pub fn covered(&self, start_s: f64, stop_s: f64) -> bool {
        (1..=32).contains(&self.panels.len())
            && start_s >= self.source.first()
            && stop_s <= self.source.last()
    }
    #[inline]
    fn geometry(&self, t: f64) -> Option<Geometry> {
        Some(geometry(self.source, t, self.radii)?.1)
    }
    #[inline]
    fn rotation(&self, t: f64) -> Option<Option<Rotation>> {
        self.phase.map(|p| p.rotation_at(t)).transpose().ok()
    }
    #[inline]
    pub fn evaluate(&self, t: f64) -> Result<f64, Refusal> {
        let g = self.geometry(t).ok_or(Refusal::SolarInput)?;
        let visible = g.visible();
        let rotation = self.rotation(t).ok_or(Refusal::SolarInput)?;
        Rated {
            irradiance: self.irradiance,
            bus: self.bus,
        }
        .panel_watts(&g, visible, &self.panels, rotation)
        .ok_or(Refusal::SolarInput)
    }
}
struct Shadow {
    sample: shadow::Sample,
    shaded: Prepared,
    partial: usize,
}

pub struct Regulated<'a> {
    panels: Panels<'a>,
    array: Prepared,
    field: Field,
    shadow: Option<Shadow>,
}

impl<'a> Regulated<'a> {
    pub fn new(panels: Panels<'a>, array: Prepared, scene: Option<shadow::Scene>) -> Self {
        let shadow = scene.map(|scene| Shadow {
            sample: shadow::Sample::new(scene),
            shaded: array.clone(),
            partial: 0,
        });
        Self {
            panels,
            array,
            field: Default::default(),
            shadow,
        }
    }

    pub fn shadow(&self) -> (&[f64], usize) {
        self.shadow
            .as_ref()
            .map_or((&[], 0), |s| (s.sample.seconds(), s.partial))
    }
    pub fn into_shadow(self) -> (Vec<f64>, usize) {
        self.shadow
            .map_or_else(|| (vec![], 0), |s| (s.sample.into_seconds(), s.partial))
    }
    /// Evaluate without charging shadow time. Call commit only on acceptance.
    #[inline]
    pub fn evaluate(&mut self, t: f64) -> Result<f64, Refusal> {
        let p = &self.panels;
        // Shaded lookup and wiring failures decline the entire batch. A
        // conversion failure in either path returns the completed prefix.
        let (g, visible, rotation, active) = if let Some(s) = &mut self.shadow {
            let g = p.geometry(t).ok_or(Refusal::Abort)?;
            let rotation = p.rotation(t).ok_or(Refusal::Abort)?;
            let visible = g.visible();
            s.sample
                .project(g.ray, rotation, visible > 0.)
                .ok_or(Refusal::Abort)?;
            let active = if s.sample.clear() {
                &self.array
            } else {
                s.sample
                    .array(&self.array, &mut s.shaded)
                    .ok_or(Refusal::Abort)?;
                &s.shaded
            };
            (g, visible, rotation, active)
        } else {
            let g = p.geometry(t).ok_or(Refusal::SolarInput)?;
            let visible = g.visible();
            let rotation = p.rotation(t).ok_or(Refusal::SolarInput)?;
            (g, visible, rotation, &self.array)
        };
        active
            .evaluate(
                p.irradiance.at(g.range) * visible,
                g.ray,
                &p.panels,
                rotation,
                &mut self.field,
            )
            .ok_or(Refusal::SolarInput)
    }
    #[inline]
    pub fn commit(&mut self, duration_s: f64) {
        if let Some(s) = &mut self.shadow {
            s.partial += usize::from(s.sample.commit(duration_s));
        }
    }
}
