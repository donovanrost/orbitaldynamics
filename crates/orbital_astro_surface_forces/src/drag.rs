//! Spherical exponential atmosphere, rigid rotation about inertial +Z and no winds.
use super::{finite, norm, scale, sub, V};
use std::array::from_fn;

#[derive(Clone, Copy, Debug)]
pub struct ExponentialAtmosphere {
    pub reference_altitude_km: f64,
    pub reference_density_kg_m3: f64,
    pub scale_height_km: f64,
}

#[derive(Clone, Copy, Debug)]
pub struct DragInputs {
    pub atmosphere: ExponentialAtmosphere,
    pub body_radius_km: f64,
    pub rotation_rad_s: f64,
    pub mass_kg: f64,
    pub area_m2: f64,
    pub cd: f64,
}

#[derive(Clone, Copy, Debug)]
pub struct ExponentialDrag(DragInputs);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DragError {
    InvalidConfiguration,
    NegativeAltitude,
    DensityArithmetic,
    NonFinite,
}

impl core::fmt::Display for DragError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidConfiguration => f.write_str("invalid drag configuration"),
            Self::NegativeAltitude => f.write_str("negative altitude"),
            Self::DensityArithmetic => f.write_str("density arithmetic failed"),
            Self::NonFinite => f.write_str("non-finite drag value"),
        }
    }
}

impl core::error::Error for DragError {}

#[derive(Clone, Copy, Debug)]
pub struct DragTerms {
    pub altitude_km: f64,
    pub density_kg_m3: f64,
    pub air_km_s: V,
    /// Spacecraft velocity minus atmosphere velocity.
    pub relative_km_s: V,
    pub acceleration_km_s2: V,
}

#[derive(Clone, Copy, Debug)]
pub struct DragPartials {
    pub acceleration: V,
    pub d_position: [V; 3],
    pub d_velocity: [V; 3],
    pub d_cd: V,
}

impl ExponentialDrag {
    pub fn new(p: DragInputs) -> Result<Self, DragError> {
        let a = p.atmosphere;
        if ![
            a.reference_altitude_km,
            a.reference_density_kg_m3,
            a.scale_height_km,
            p.body_radius_km,
            p.rotation_rad_s,
            p.mass_kg,
            p.area_m2,
            p.cd,
        ]
        .into_iter()
        .all(f64::is_finite)
            || a.reference_density_kg_m3 < 0.
            || a.scale_height_km <= 0.
            || p.body_radius_km <= 0.
            || p.mass_kg <= 0.
            || p.area_m2 < 0.
            || p.cd < 0.
        {
            return Err(DragError::InvalidConfiguration);
        }
        Ok(Self(p))
    }

    /// Density in kg/m³ at a nonnegative spherical altitude in km.
    pub fn density(&self, h: f64) -> Result<f64, DragError> {
        if !h.is_finite() {
            return Err(DragError::NonFinite);
        }
        if h < 0. {
            return Err(DragError::NegativeAltitude);
        }
        let a = self.0.atmosphere;
        let exponent = -(h - a.reference_altitude_km) / a.scale_height_km;
        let rho = a.reference_density_kg_m3 * exponent.exp();
        if !exponent.is_finite() || !rho.is_finite() {
            return Err(DragError::DensityArithmetic);
        }
        Ok(rho)
    }

    /// Analytic altitude derivative in kg/m³ per km for a sampled density.
    pub fn density_slope(&self, rho: f64) -> Result<f64, DragError> {
        let slope = -rho / self.0.atmosphere.scale_height_km;
        if rho < 0. || !slope.is_finite() {
            return Err(DragError::DensityArithmetic);
        }
        Ok(slope)
    }

    pub fn terms(&self, r: V, v: V) -> Result<DragTerms, DragError> {
        let p = self.0;
        let h = norm(r) - p.body_radius_km;
        let rho = self.density(h)?;
        let [x, y, z] = r;
        let w = p.rotation_rad_s;
        // Retain the full cross product, including the signs of zero components.
        let air = [0. * z - w * y, w * x - 0. * z, 0. * y - 0. * x];
        let u = sub(v, air);
        let speed = norm(u);
        if !speed.is_finite() {
            return Err(DragError::NonFinite);
        }
        let acceleration = self.force(u, speed, rho, p.cd)?;
        Ok(DragTerms {
            altitude_km: h,
            density_kg_m3: rho,
            air_km_s: air,
            relative_km_s: u,
            acceleration_km_s2: acceleration,
        })
    }

    fn force(&self, u: V, speed: f64, rho: f64, cd: f64) -> Result<V, DragError> {
        if speed == 0. || rho == 0. {
            return Ok([0.; 3]);
        }
        // SI density and area, but both the input speed and output use km.
        let a = scale(
            u,
            -0.5 * rho * cd * self.0.area_m2 / self.0.mass_kg * speed * 1000.,
        );
        if !finite(a) {
            return Err(DragError::NonFinite);
        }
        Ok(a)
    }

    pub fn acceleration(&self, r: V, v: V) -> Result<V, DragError> {
        Ok(self.terms(r, v)?.acceleration_km_s2)
    }

    /// Includes both the density gradient and the position dependence of co-rotation.
    pub fn partials(&self, r: V, v: V) -> Result<DragPartials, DragError> {
        let p = self.0;
        let t = self.terms(r, v)?;
        let rho = t.density_kg_m3;
        let u = t.relative_km_s;
        let speed = norm(u);
        let grad = scale(
            r,
            self.density_slope(rho)? / (t.altitude_km + p.body_radius_km),
        );
        let b = -500. * p.cd * p.area_m2 / p.mass_kg;
        let w = p.rotation_rad_s;
        let dv: [V; 3] = from_fn(|i| {
            from_fn(|j| {
                if speed == 0. {
                    0.
                } else {
                    b * rho * ((if i == j { speed } else { 0. }) + u[i] * u[j] / speed)
                }
            })
        });
        let dr: [V; 3] = from_fn(|i| {
            let [x, y, z] = dv[i];
            let rotation = [-w * y + 0. * z, w * x - 0. * z, 0. * x + 0. * y];
            from_fn(|j| rotation[j] + b * speed * u[i] * grad[j])
        });
        if !dr.into_iter().chain(dv).all(finite) {
            return Err(DragError::NonFinite);
        }
        Ok(DragPartials {
            acceleration: t.acceleration_km_s2,
            d_position: dr,
            d_velocity: dv,
            d_cd: self.force(u, speed, rho, 1.)?,
        })
    }
}
