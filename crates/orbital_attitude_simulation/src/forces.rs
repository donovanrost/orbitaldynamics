use crate::{math::*, Error, Model, RowSource};
pub type Torques = [V; 4];
pub fn total([g, d, s, b]: Torques) -> V {
    (g + d) + (s + b)
}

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
pub(crate) struct Forcing<O>(pub Option<Orbit<O>>);
impl<O: RowSource<11>> Orbit<O> {
    #[inline]
    fn sample(&self, t: f64) -> Result<(V, V, V, f64), Error> {
        let i = ((t / self.step_s) as usize).min(self.tape.len() - 2);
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
        Ok((r, v, sun, a[10] + x * (b[10] - a[10])))
    }
}
impl<O: RowSource<11>> Forcing<O> {
    #[inline]
    pub fn torques(&self, m: &Model, t: f64, q: Q) -> Result<Torques, Error> {
        let mut out = [ZERO, ZERO, ZERO, m.bias_nm];
        let Some(orbit) = self.0 else { return Ok(out) };
        let (r, vel, sun, log_rho) = orbit.sample(t)?;
        let inv = q.conjugate();
        let distance = norm(r);
        if !distance.is_finite() || distance <= m.radius_km {
            return Err(Error::InvalidOrbit);
        }
        if m.gravity_gradient {
            let n = rotate(inv, r.scale(1. / distance));
            out[0] = n
                .cross(mv(m.vehicle.inertia_kg_m2, n))
                .scale(3. * m.mu_km3_s2 / distance.powi(3));
        }
        let wind = if m.drag {
            let air = V([0., 0., 7.292115e-5]).cross(r);
            rotate(inv, vel - air).scale(1000.)
        } else {
            ZERO
        };
        let density = if m.drag { log_rho.exp() } else { 0. };
        let (ray, pressure) = if m.srp {
            let g = orbital_trajectory::foreground(
                r.0,
                sun.0,
                orbital_trajectory::DiskRadii {
                    source_km: 695700.,
                    occulter_km: m.radius_km,
                },
            )
            .map_err(|_| Error::InvalidSolarGeometry)?;
            (
                rotate(inv, V(g.ray)),
                1361. / 299792458. * (149597870.7 / g.range).powi(2) * g.visible(),
            )
        } else {
            (ZERO, 0.)
        };
        for p in m.plates {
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
        Ok(out)
    }
}
