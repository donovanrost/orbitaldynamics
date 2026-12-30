use crate::{math::*, plan::positive, Error, Model, Sample};
/// One-sided surface with outward unit normal and centre-of-pressure offset
/// from the mass centre in body axes. Specular and diffuse fractions sum to
/// at most one. Drag uses the projected area and co-rotating atmosphere.
#[derive(Clone, Copy, Debug)]
pub struct Plate {
    pub normal_b: V,
    pub cop_b_m: V,
    pub area_m2: f64,
    pub cd: f64,
    pub rho_spec: f64,
    pub rho_diff: f64,
}

/// One evaluation of external physics, never a controller input. The attitude
/// maps body to inertial axes. Solver stages use the normalized rotation.
/// Diagnostics use the output attitude as published, including the checked
/// initial attitude. Capture any absolute epoch in the model itself.
#[derive(Debug, Clone, Copy)]
pub struct Stage {
    pub elapsed_s: f64,
    pub attitude: Q,
    pub body_rate_rad_s: V,
    pub forcing: Option<Sample>,
}

/// Total external body torque in N m. Components, when present, are gravity
/// gradient, drag, solar pressure and bias in that order. Other decompositions
/// should omit them. The total drives both dynamics and inertial impulse.
#[derive(Debug, Clone, Copy)]
pub struct Loads {
    pub body_nm: V,
    pub components: Option<[V; 4]>,
}

impl Loads {
    fn built_in([g, d, s, b]: [V; 4]) -> Self {
        Self {
            body_nm: (g + d) + (s + b),
            components: Some([g, d, s, b]),
        }
    }
}

// This token is deliberately not reexported. Only the two known zero
// configurations can skip the stage rotation and external impulse.
pub struct ZeroCheck;

/// Deterministic, statically dispatched plant physics. Evaluations can repeat,
/// move backward in time, be rejected, or serve only an output diagnostic.
/// Do not advance a stream, draw noise, read a clock or update a controller.
pub trait TorqueModel {
    /// Validate model inputs and tape requirements once before propagation.
    /// By default the model uses no tape.
    fn validate(&self, _plant: &Model, forcing: bool) -> Result<(), Error> {
        if forcing {
            Err(Error::InvalidInput("orbit presence"))
        } else {
            Ok(())
        }
    }
    fn loads(&self, stage: &Stage) -> Result<Loads, Error>;
    #[doc(hidden)]
    fn unforced(&self, _: ZeroCheck) -> bool {
        false
    }
}

/// No external loads or forcing tape. Wheel reactions remain active.
#[derive(Debug, Clone, Copy)]
pub struct NoLoad;
impl TorqueModel for NoLoad {
    fn unforced(&self, _: ZeroCheck) -> bool {
        true
    }
    fn loads(&self, _: &Stage) -> Result<Loads, Error> {
        Ok(Loads {
            body_nm: ZERO,
            components: None,
        })
    }
}

/// WGS 84 nominal angular velocity about inertial +Z (rad/s).
pub const WGS84_SPIN_RAD_S: f64 = 7.292115e-5;
/// [IAU 2015 B3](https://www.iau.org/static/resolutions/IAU2015_English.pdf#page=9)
/// nominal solar radius (km).
pub const SOLAR_RADIUS_KM: f64 = 695700.;
/// IAU 2015 B3 nominal total solar irradiance at one au (W/m²).
pub const SOLAR_FLUX_W_M2: f64 = 1361.;

/// Built-in external torque. Use the plant's locked inertia. Spin is signed
/// about +Z. Flux at one au can be zero. Supply an orbit exactly when at least
/// one environmental effect is enabled. Bias is constant in body axes.
#[derive(Clone, Copy, Debug)]
pub struct Environment<'a> {
    pub inertia_kg_m2: M,
    pub plates: &'a [Plate],
    pub gravity_gradient: bool,
    pub drag: bool,
    pub srp: bool,
    pub bias_nm: V,
    pub mu_km3_s2: f64,
    pub radius_km: f64,
    pub spin_rad_s: f64,
    pub solar_radius_km: f64,
    pub flux_w_m2: f64,
}

impl TorqueModel for Environment<'_> {
    fn validate(&self, plant: &Model, forcing: bool) -> Result<(), Error> {
        use Error::InvalidInput;
        if self.inertia_kg_m2 != plant.vehicle.inertia_kg_m2 {
            return Err(InvalidInput("environment inertia"));
        }
        if !self.spin_rad_s.is_finite()
            || !positive(self.solar_radius_km)
            || !self.flux_w_m2.is_finite()
            || self.flux_w_m2 < 0.
        {
            return Err(InvalidInput("environment constants"));
        }
        if !positive(self.radius_km)
            || !positive(self.mu_km3_s2)
            || !self.bias_nm.0.iter().all(|x| x.is_finite())
        {
            return Err(InvalidInput("body constants or bias"));
        }
        if (self.drag || self.srp) && self.plates.is_empty() {
            return Err(InvalidInput("missing plates"));
        }
        for p in self.plates {
            if !positive(p.area_m2)
                || !(0.0..=1e15).contains(&p.cd)
                || !(0.0..=1.).contains(&p.rho_diff)
                || !(0.0..=1.).contains(&p.rho_spec)
                || p.rho_spec + p.rho_diff > 1.
                || !p
                    .cop_b_m
                    .0
                    .iter()
                    .chain(&p.normal_b.0)
                    .all(|x| x.is_finite())
                || (norm(p.normal_b) - 1.).abs() > 1e-10
            {
                return Err(InvalidInput("plate"));
            }
        }
        if (self.gravity_gradient || self.drag || self.srp) != forcing {
            return Err(InvalidInput("orbit presence"));
        }

        Ok(())
    }
    fn unforced(&self, _: ZeroCheck) -> bool {
        !(self.gravity_gradient || self.drag || self.srp) && self.bias_nm == ZERO
    }
    fn loads(&self, stage: &Stage) -> Result<Loads, Error> {
        let mut out = [ZERO, ZERO, ZERO, self.bias_nm];
        let Some(Sample {
            position_km: r,
            velocity_km_s: vel,
            sun_km: sun,
            log_density: log_rho,
        }) = stage.forcing
        else {
            return Ok(Loads::built_in(out));
        };
        let inv = stage.attitude.conjugate();
        let distance = norm(r);
        if !distance.is_finite() || distance <= self.radius_km {
            return Err(Error::InvalidOrbit);
        }
        if self.gravity_gradient {
            let n = rotate(inv, r.scale(1. / distance));
            out[0] = n
                .cross(mv(self.inertia_kg_m2, n))
                .scale(3. * self.mu_km3_s2 / distance.powi(3));
        }
        let wind = if self.drag {
            let air = V([0., 0., self.spin_rad_s]).cross(r);
            rotate(inv, vel - air).scale(1000.)
        } else {
            ZERO
        };
        let density = if self.drag { log_rho.exp() } else { 0. };
        let (ray, pressure) = if self.srp {
            let g = orbital_trajectory::foreground(
                r.0,
                sun.0,
                orbital_trajectory::DiskRadii {
                    source_km: self.solar_radius_km,
                    occulter_km: self.radius_km,
                },
            )
            .map_err(|_| Error::InvalidSolarGeometry)?;
            (
                rotate(inv, V(g.ray)),
                self.flux_w_m2 / 299792458. * (149597870.7 / g.range).powi(2) * g.visible(),
            )
        } else {
            (ZERO, 0.)
        };
        for p in self.plates {
            let n = p.normal_b;
            let arm = p.cop_b_m;
            let speed = n.dot(wind);
            if speed > 0. {
                out[1] = out[1]
                    + arm
                        .cross(wind)
                        .scale(-0.5 * density * p.cd * p.area_m2 * speed);
            }
            let cosine = n.dot(ray);
            if cosine > 0. {
                let force = ray.scale(1. - p.rho_spec)
                    + n.scale(2. * (p.rho_spec * cosine + p.rho_diff / 3.));
                out[2] = out[2] + arm.cross(force).scale(-pressure * p.area_m2 * cosine);
            }
        }
        Ok(Loads::built_in(out))
    }
}
