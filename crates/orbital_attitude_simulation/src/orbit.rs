use crate::{math::*, Error, RowSource};

/// Interpolated geocentric inertial forcing at the stage time. Density is
/// the natural logarithm of the numerical value in kg/m³.
#[derive(Clone, Copy, Debug)]
pub struct Sample {
    pub position_km: V,
    pub velocity_km_s: V,
    pub sun_km: V,
    pub log_density: f64,
}

/// Prescribed geocentric inertial orbit. Each row contains elapsed seconds,
/// position (km), velocity (km/s), Sun position (km), then natural log of
/// density (kg/m³). Use zeros for unused Sun or density fields. Supply rows
/// at i × step_s starting at zero, ending exactly at duration even for a
/// short final interval. Cubic Hermite position and its derivative, linear
/// Sun position and log density provide the integration stages.
#[derive(Clone, Copy, Debug)]
pub struct Orbit<O> {
    pub tape: O,
    pub step_s: f64,
}
impl<O: RowSource<11>> Orbit<O> {
    #[inline(always)]
    pub(crate) fn sample(&self, t: f64) -> Result<Sample, Error> {
        let i = ((t / self.step_s) as usize).min(self.tape.len().saturating_sub(2));
        let a = self.tape.row(i).ok_or(Error::InvalidOrbit)?;
        let b = self.tape.row(i + 1).ok_or(Error::InvalidOrbit)?;
        let h = b[0] - a[0];
        let x = (t - a[0]) / h;
        let r0 = vec3(&a[1..]);
        let v0 = vec3(&a[4..]);
        let delta = (vec3(&b[1..]) - r0).scale(1. / h);
        let c = delta - v0;
        let d = (vec3(&b[4..]) - delta) - c;
        let r = r0 + (v0 + (c + d.scale(x - 1.)).scale(x)).scale(x * h);
        let v = v0 + (c.scale(2.) + d.scale(3. * x - 2.)).scale(x);
        let sun = vec3(&a[7..]).scale(1. - x) + vec3(&b[7..]).scale(x);
        Ok(Sample {
            position_km: r,
            velocity_km_s: v,
            sun_km: sun,
            log_density: a[10] + x * (b[10] - a[10]),
        })
    }
}
