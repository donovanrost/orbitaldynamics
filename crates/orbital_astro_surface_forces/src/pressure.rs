//! Cannonball solar pressure with one spherical Earth occulter.
//! Supply the geometric Sun (target 10, observer 399) in EME2000 km at
//! the same instant as the spacecraft. No ephemeris or clock is implicit.
use super::{finite, norm, scale, sub, V};
use orbital_trajectory::{dot, force_shadow::Disks, Depth, DiskRadii};
use std::array::from_fn;

#[derive(Clone, Copy, Debug)]
pub struct PressureInputs {
    /// Pressure at the reference distance au_km, in pascals.
    pub pressure_pa: f64,
    pub cr: f64,
    pub area_m2: f64,
    pub mass_kg: f64,
    pub au_km: f64,
    pub sun_radius_km: f64,
    pub earth_radius_km: f64,
}

#[derive(Clone, Copy, Debug)]
pub struct CannonballPressure {
    factor: f64,
    cr: f64,
    radii: DiskRadii,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PressureError {
    InvalidConfiguration,
    InsideBody,
    DepthUnresolved,
    NonFinite,
}

impl core::fmt::Display for PressureError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidConfiguration => f.write_str("invalid radiation pressure configuration"),
            Self::InsideBody => f.write_str("inside a body"),
            Self::DepthUnresolved => f.write_str("unresolved depth order"),
            Self::NonFinite => f.write_str("non-finite radiation pressure value"),
        }
    }
}

impl core::error::Error for PressureError {}

impl From<Depth> for PressureError {
    fn from(d: Depth) -> Self {
        match d {
            Depth::Inside => Self::InsideBody,
            Depth::Invalid => Self::NonFinite,
            _ => Self::DepthUnresolved,
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct PressurePartials {
    pub acceleration: V,
    pub d_position: [V; 3],
    pub d_cr: V,
}

impl CannonballPressure {
    /// Applies the ground configuration limit of 10¹⁵ to each input.
    pub fn new(p: PressureInputs) -> Result<Self, PressureError> {
        if ![
            p.pressure_pa,
            p.mass_kg,
            p.au_km,
            p.sun_radius_km,
            p.earth_radius_km,
        ]
        .into_iter()
        .all(|x| x > 0. && x <= 1e15)
            || ![p.area_m2, p.cr]
                .into_iter()
                .all(|x| (0.0..=1e15).contains(&x))
        {
            return Err(PressureError::InvalidConfiguration);
        }
        let factor = p.pressure_pa * p.area_m2 / p.mass_kg * p.au_km * p.au_km / 1000.;
        if !factor.is_finite() {
            return Err(PressureError::NonFinite);
        }
        Ok(Self {
            factor,
            cr: p.cr,
            radii: DiskRadii {
                source_km: p.sun_radius_km,
                occulter_km: p.earth_radius_km,
            },
        })
    }

    /// Visible fraction of a uniformly bright apparent solar disk.
    pub fn lighting(&self, r: V, sun: V) -> Result<f64, PressureError> {
        Ok(Disks::new(r, sun, self.radii)?.visible()?)
    }

    /// Outer, umbra and antumbra margins, negative inside. No root search.
    pub fn switching_margins(&self, r: V, sun: V) -> Result<V, PressureError> {
        Ok(Disks::new(r, sun, self.radii)?.switching_margins()?)
    }

    pub fn acceleration(&self, r: V, sun: V) -> Result<V, PressureError> {
        let nu = self.lighting(r, sun)?;
        let d = sub(r, sun);
        let dist = norm(d);
        let cube = dist * dist * dist;
        let a = scale(d, self.factor * self.cr * nu / cube);
        if !cube.is_finite() || !finite(a) {
            return Err(PressureError::NonFinite);
        }
        Ok(a)
    }

    /// Position derivative at fixed Sun, including penumbra and annular
    /// illumination gradients. Cr may be zero even when its column is nonzero.
    pub fn partials(&self, r: V, sun: V) -> Result<PressurePartials, PressureError> {
        let (nu, g) = Disks::new(r, sun, self.radii)?.lighting_gradient()?;
        let d = sub(r, sun);
        // The variational caller uses the squared range directly, unlike acceleration.
        let dist2 = dot(d, d);
        let cube = dist2 * dist2.sqrt();
        let k = self.factor / cube;
        let d_cr = scale(d, k * nu);
        let acceleration = scale(d_cr, self.cr);
        let d_position: [V; 3] = from_fn(|i| {
            from_fn(|j| {
                let radial = (if i == j { 1. } else { 0. }) - 3. * d[i] * d[j] / dist2;
                k * self.cr * (nu * radial + d[i] * g[j])
            })
        });
        if !cube.is_finite() || !finite(acceleration) || !d_position.into_iter().all(finite) {
            return Err(PressureError::NonFinite);
        }
        Ok(PressurePartials {
            acceleration,
            d_position,
            d_cr,
        })
    }
}
