use crate::{math::*, read, Failure, Model};
pub type Torques = [V; 4];
pub fn total([g, d, s, b]: Torques) -> V {
    add(add(g, d), add(s, b))
}

#[derive(rustler::NifMap)]
#[rustler(decode)]
pub struct Plate {
    normal_b: Triple,
    cop_b_m: Triple,
    area_m2: f64,
    cd: f64,
    rho_spec: f64,
    rho_diff: f64,
}

pub struct Orbit<'a> {
    pub tape: &'a [u8],
    pub interval: f64,
}
impl Orbit<'_> {
    fn sample(&self, t: f64) -> (V, V, V, f64) {
        let i = ((t / self.interval) as usize).min(self.tape.len() / 88 - 2);
        let a = read::<11>(self.tape, i);
        let b = read::<11>(self.tape, i + 1);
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

    pub fn torques(&self, m: &Model, t: f64, q: Q) -> Result<Torques, Failure> {
        let mut out = [ZERO, ZERO, ZERO, v(m.bias_nm)];
        if self.tape.is_empty() {
            return Ok(out);
        }
        let (r, vel, sun, log_rho) = self.sample(t);
        let inv = conj(q);
        let distance = norm(r);
        if !distance.is_finite() || distance <= m.radius_km {
            return Err(Failure::InvalidOrbit);
        }
        if m.gravity_gradient {
            let n = rotate(inv, mul(r, 1. / distance));
            out[0] = mul(
                cross(n, mv(m.inertia(), n)),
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
                .ok_or(Failure::InvalidSolarGeometry)?;
            (
                rotate(inv, g.ray),
                1361. / 299792458. * (149597870.7 / g.range).powi(2) * g.visible(),
            )
        } else {
            (ZERO, 0.)
        };
        for p in &m.plates {
            let n = v(p.normal_b);
            let arm = v(p.cop_b_m);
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
