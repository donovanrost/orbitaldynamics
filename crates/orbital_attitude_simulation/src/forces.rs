use crate::{math::*, Error, Model, Rows};
pub type Torques = [V; 4];
pub fn total([g, d, s, b]: Torques) -> V {
    add(add(g, d), add(s, b))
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
pub struct Orbit<'a> {
    pub tape: Rows<'a, 11>,
    pub step_s: f64,
}
pub(crate) struct Forcing<'a>(pub Option<Orbit<'a>>);
impl Orbit<'_> {
    #[inline]
    fn sample(&self, t: f64) -> (V, V, V, f64) {
        let i = ((t / self.step_s) as usize).min(self.tape.len() - 2);
        let a = self.tape.row(i);
        let b = self.tape.row(i + 1);
        let h = b[0] - a[0];
        let x = (t - a[0]) / h;
        let r0 = vec3(&a[1..]);
        let v0 = vec3(&a[4..]);
        let delta = mul(sub(vec3(&b[1..]), r0), 1. / h);
        let c = sub(delta, v0);
        let d = sub(sub(vec3(&b[4..]), delta), c);
        let r = add(r0, mul(add(v0, mul(add(c, mul(d, x - 1.)), x)), x * h));
        let v = add(v0, mul(add(mul(c, 2.), mul(d, 3. * x - 2.)), x));
        let sun = add(mul(vec3(&a[7..]), 1. - x), mul(vec3(&b[7..]), x));
        (r, v, sun, a[10] + x * (b[10] - a[10]))
    }
}
impl Forcing<'_> {
    #[inline]
    pub fn torques(&self, m: &Model, t: f64, q: Q) -> Result<Torques, Error> {
        let mut out = [ZERO, ZERO, ZERO, m.bias_nm];
        let Some(orbit) = self.0 else { return Ok(out) };
        let (r, vel, sun, log_rho) = orbit.sample(t);
        let inv = conj(q);
        let distance = norm(r);
        if !distance.is_finite() || distance <= m.radius_km {
            return Err(Error::InvalidOrbit);
        }
        if m.gravity_gradient {
            let n = rotate(inv, mul(r, 1. / distance));
            out[0] = mul(
                cross(n, mv(m.inertia_kg_m2, n)),
                3. * m.mu_km3_s2 / distance.powi(3),
            );
        }
        let wind = if m.drag {
            let air = cross([0., 0., 7.292115e-5], r);
            mul(rotate(inv, sub(vel, air)), 1000.)
        } else {
            ZERO
        };
        let density = if m.drag { log_rho.exp() } else { 0. };
        let (ray, pressure) = if m.srp {
            let g = orbital_trajectory::geometry(r, sun, (695700., m.radius_km))
                .ok_or(Error::InvalidSolarGeometry)?;
            (
                rotate(inv, g.ray),
                1361. / 299792458. * (149597870.7 / g.range).powi(2) * g.visible(),
            )
        } else {
            (ZERO, 0.)
        };
        for p in m.plates {
            let n = p.normal_b;
            let arm = p.cop_b_m;
            let speed = dot(n, wind);
            if speed > 0. {
                out[1] = add(
                    out[1],
                    mul(cross(arm, wind), -0.5 * density * p.cd * p.area_m2 * speed),
                );
            }
            let cosine = dot(n, ray);
            if cosine > 0. {
                let force = add(
                    mul(ray, 1. - p.rho_spec),
                    mul(n, 2. * (p.rho_spec * cosine + p.rho_diff / 3.)),
                );
                out[2] = add(
                    out[2],
                    mul(cross(arm, force), -pressure * p.area_m2 * cosine),
                );
            }
        }
        Ok(out)
    }
}
