use super::{geometry, shadow, DiskRadii, Field, Irradiance, PanelPose, Phase, Refusal, Source};
use crate::electrical::Direct as Array;

/// Midpoint I–V field for a direct connection. Geometry, rotation and
/// wiring failures invalidate the entire replay, even without a shadow scene.
/// Only a field construction failure permits keeping the preceding rows.
pub struct Direct<'a> {
    source: &'a Source<'a>,
    radii: DiskRadii,
    irradiance: Irradiance,
    panels: Vec<PanelPose>,
    phase: Option<Phase>,
    array: Array,
    shadow: Option<(shadow::Sample, Array)>,
    partial: usize,
}

impl<'a> Direct<'a> {
    /// Supply inertial panel normals without a phase, body normals with one.
    pub fn new(
        source: &'a Source<'a>,
        radii: DiskRadii,
        irradiance: Irradiance,
        panels: Vec<PanelPose>,
        phase: Option<Phase>,
        array: Array,
        scene: Option<shadow::Scene>,
    ) -> Self {
        let shadow = scene.map(|s| (shadow::Sample::new(s), array.clone()));
        Self {
            source,
            radii,
            irradiance,
            panels,
            phase,
            array,
            shadow,
            partial: 0,
        }
    }

    /// Reuse the field across samples. Discard its contents on error.
    pub fn evaluate(&mut self, t: f64, field: &mut Field) -> Result<(), Refusal> {
        let (_, g) = geometry(self.source, t, self.radii).ok_or(Refusal::Abort)?;
        let rotation = self
            .phase
            .map(|cmd| cmd.rotation_at(t))
            .transpose()
            .map_err(|_| Refusal::Abort)?;
        let visible = g.visible();
        let array = if let Some((sample, active)) = &mut self.shadow {
            sample
                .project(g.ray, rotation, visible > 0.)
                .ok_or(Refusal::Abort)?;
            if sample.clear() {
                &self.array
            } else {
                sample.direct(&self.array, active).ok_or(Refusal::Abort)?;
                active
            }
        } else {
            &self.array
        };
        array
            .field(
                self.irradiance.at(g.range) * visible,
                g.ray,
                &self.panels,
                rotation,
                field,
            )
            .ok_or(Refusal::SolarInput)
    }

    /// Charge the last successful projection once, after storage acceptance.
    pub fn commit(&mut self, seconds: f64) {
        if let Some((sample, _)) = &mut self.shadow {
            self.partial += sample.commit(seconds) as usize;
        }
    }

    pub fn into_shadow(self) -> (Vec<f64>, usize) {
        self.shadow.map_or_else(
            || (Vec::new(), 0),
            |(s, _)| (s.into_seconds(), self.partial),
        )
    }
}
