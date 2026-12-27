use crate::{geometry::*, grid::*};
use rustler::{Error, NifMap, NifResult};
use std::f64::consts::{FRAC_PI_2, PI};
const C: f64 = 299792.458;
pub const MISSING: f64 = -1e300;
type BoxLimits = (f64, f64, f64, f64);
#[derive(NifMap)]
pub struct Terminal {
    pub attitude: u8,
    pub body: Q,
    pub mount: Q,
    pub cone: Option<f64>,
    pub field: Option<BoxLimits>,
    pub travel: Option<BoxLimits>,
    pub keyhole: Option<f64>,
    pub rates: Option<(f64, f64)>,
    pub accelerations: Option<(f64, f64)>,
    pub sun: Option<f64>,
    pub moon: Option<f64>,
    pub limb: Option<f64>,
    pub paa: Option<f64>,
}
#[derive(NifMap)]
pub struct Model {
    pub ground: bool,
    pub a: f64,
    pub b: f64,
    pub mu: f64,
    pub height: Option<f64>,
    pub bright: f64,
    pub minimum: Option<f64>,
    pub maximum: Option<f64>,
    pub left: Option<Terminal>,
    pub right: Option<Terminal>,
}
pub struct Sample {
    pub data: [f64; 47],
    pub margins: [f64; 25],
}
impl Sample {
    pub fn minimum(&self) -> f64 {
        self.margins.iter().copied().fold(f64::INFINITY, f64::min)
    }
}
fn gravity(s: State, mu: f64) -> V {
    s.acc.unwrap_or_else(|| mul(s.r, -mu / norm(s.r).powi(3)))
}
fn box_margin((center, half, lo, hi): BoxLimits, az: f64, el: f64) -> f64 {
    let horizontal = if half >= PI {
        f64::INFINITY
    } else {
        half - ((az - center + PI).rem_euclid(2. * PI) - PI).abs()
    };
    horizontal.min(el - lo).min(hi - el)
}
struct Ray {
    u: V,
    du: V,
    ddu: V,
    paa: V,
}
impl Terminal {
    fn evaluate(&self, s: State, ray: &Ray, data: &mut [f64], m: &mut [f64]) -> NifResult<()> {
        let Ray { u, du, ddu, paa } = *ray;
        let (mut w, mut alpha) = ([0.; 3], [0.; 3]);
        let mut basis = None;
        let mut q = self.body;
        match self.attitude {
            1 | 2 => {
                let h = cross(s.r, s.v);
                let z = unit(h);
                let x = unit(s.r);
                let y = cross(z, x);
                if !norm(z).is_finite() {
                    return Err(Error::BadArg);
                }
                let n = norm(h) / dot(s.r, s.r);
                let dn = -2. * n * dot(s.r, s.v) / dot(s.r, s.r);
                basis = Some(if self.attitude == 1 {
                    [x, y, z]
                } else {
                    [y, mul(z, -1.), mul(x, -1.)]
                });
                w = if self.attitude == 1 {
                    [0., 0., n]
                } else {
                    [0., -n, 0.]
                };
                alpha = mul(w, dn / n);
            }
            3 => {
                (q, w, alpha) = s.pose.ok_or(Error::BadArg)?;
            }
            0 => (),
            _ => return Err(Error::BadArg),
        }
        let body = |v| {
            if let Some(axes) = basis {
                axes.map(|a| dot(a, v))
            } else {
                rotate((q.0, -q.1, -q.2, -q.3), v)
            }
        };
        let mount = |v| rotate(self.mount, v);
        let b = body(u);
        let dir = mount(b);
        let [x, y, z] = dir;
        let h2 = x * x + y * y;
        let h = h2.sqrt();
        let off = (y * y + z * z).sqrt().atan2(x);
        data[..3].copy_from_slice(&dir);
        data[3] = off;
        data[4..7].copy_from_slice(&mount(body(paa)));
        if let Some(limit) = self.cone {
            m[0] = limit - off
        }
        if let Some(limit) = self.paa {
            m[7] = limit - norm(paa)
        }
        if let Some(key) = self.keyhole {
            let el = z.atan2(h);
            data[8] = el;
            m[2] = FRAC_PI_2 - el.abs() - key;
            if h > 1e-14 {
                let az = y.atan2(x);
                data[7] = az;
                if let Some(l) = self.field {
                    m[0] = box_margin(l, az, el)
                }
                if let Some(l) = self.travel {
                    m[1] = box_margin(l, az, el)
                }
                let db = sub(body(du), cross(w, b));
                let ddb = sub(
                    sub(sub(body(ddu), cross(alpha, b)), mul(cross(w, db), 2.)),
                    cross(w, cross(w, b)),
                );
                let [dx, dy, dz] = mount(db);
                let [ddx, ddy, ddz] = mount(ddb);
                let dh = (x * dx + y * dy) / h;
                let da = (x * dy - y * dx) / h2;
                let de = dz / h;
                let dda = (x * ddy - y * ddx) / h2 - 2. * da * dh / h;
                let dde = (ddz - de * dh) / h;
                data[9..13].copy_from_slice(&[da, de, dda, dde]);
                if let Some((a, b)) = self.rates {
                    m[3] = a - da.abs();
                    m[4] = b - de.abs()
                }
                if let Some((a, b)) = self.accelerations {
                    m[5] = a - dda.abs();
                    m[6] = b - dde.abs()
                }
                // Fade undefined coordinates inside the forbidden cone. This keeps
                // the minimum continuous and strictly negative at either pole.
                if h < key.sin() {
                    for i in [0, 1, 3, 4, 5, 6] {
                        if m[i].is_finite() {
                            m[i] = m[i].max(-h)
                        }
                    }
                }
            } else {
                for (i, on) in [
                    self.field.is_some(),
                    self.travel.is_some(),
                    false,
                    self.rates.is_some(),
                    self.rates.is_some(),
                    self.accelerations.is_some(),
                    self.accelerations.is_some(),
                ]
                .into_iter()
                .enumerate()
                {
                    if on {
                        m[i] = 0.
                    }
                }
            }
        }
        Ok(())
    }
}
#[allow(clippy::too_many_arguments)]
fn bodies(
    term: Option<&Terminal>,
    s: State,
    u: V,
    sky: Sky,
    bright: f64,
    data: &mut [f64],
    m: &mut [f64],
    products: u64,
    screening: bool,
) -> NifResult<()> {
    for (j, (body, limit)) in [
        (sky.sun, term.and_then(|t| t.sun)),
        (sky.moon, term.and_then(|t| t.moon)),
    ]
    .into_iter()
    .enumerate()
    {
        if products & (1 << (13 + j)) != 0 || limit.is_some() {
            let d = sub(body, s.r);
            if norm(d) == 0. {
                return Err(Error::BadArg);
            }
            data[13 + j] = angle(u, d);
            if let Some(limit) = limit {
                m[8 + j] = data[13 + j] - limit
            }
        }
    }
    if products & (3 << 15) != 0 || term.and_then(|t| t.limb).is_some() {
        if norm(s.r) <= bright || norm(sky.sun) <= bright {
            return Err(Error::BadArg);
        }
        let (arc, surface, lit) = sunlight(
            s.r,
            u,
            sky.sun,
            bright,
            if screening {
                term.and_then(|t| t.limb)
            } else {
                None
            },
        );
        if lit >= 0. {
            data[15] = arc;
            data[16] = surface
        }
        if let Some(limit) = term.and_then(|t| t.limb) {
            m[10] = (surface - limit).max(-lit)
        }
    }
    Ok(())
}
impl Model {
    // The height-offset surface lies between spheres b+h and a+h.
    // Outside this narrow annulus the grid needs only a sign, never a
    // geodetic solve or ephemeris interpolation. Refine with full margins.
    pub fn screen(&self, a: State, b: State) -> NifResult<Option<bool>> {
        if dot(a.r, a.r) <= self.a * self.a || dot(b.r, b.r) <= self.a * self.a {
            return Ok(None);
        }
        let d = sub(b.r, a.r);
        let d2 = dot(d, d);
        if d2 == 0. || !d2.is_finite() {
            return Err(Error::BadArg);
        }
        if self.maximum.is_some_and(|x| d2 > x * x) || self.minimum.is_some_and(|x| d2 < x * x) {
            return Ok(Some(false));
        }
        if let Some(h) = self.height {
            let q = add(a.r, mul(d, (-dot(d, a.r) / d2).clamp(0., 1.)));
            let r2 = dot(q, q);
            if r2 < (self.b + h).powi(2) {
                return Ok(Some(false));
            }
            if r2 <= (self.a + h).powi(2) {
                return Ok(None);
            }
        }
        Ok((self.left.is_none() && self.right.is_none()).then_some(true))
    }
    pub fn evaluate(
        &self,
        t: f64,
        a: State,
        b: State,
        sky: Sky,
        products: u64,
        screen: bool,
    ) -> NifResult<Sample> {
        let mut s = Sample {
            data: [MISSING; 47],
            margins: [f64::INFINITY; 25],
        };
        let d = sub(b.r, a.r);
        let r = norm(d);
        if r == 0. || !r.is_finite() {
            return Err(Error::BadArg);
        }
        let u = mul(d, 1. / r);
        if self.height.is_some() || (!self.ground && products & (3 << 42) != 0) {
            let height =
                clearance(a.r, b.r, u, r, sky.pole, self.a, self.b).ok_or(Error::BadArg)?;
            s.data[42] = height;
            s.data[43] = if height < 0. { 1. } else { 0. };
            if let Some(h) = self.height {
                s.margins[0] = height - h
            }
        }
        if let Some(v) = self.minimum {
            s.margins[1] = r - v
        }
        if let Some(v) = self.maximum {
            s.margins[2] = v - r
        }
        if products == 0
            && ((screen && s.margins[..3].iter().any(|v| *v < 0.))
                || (self.left.is_none() && self.right.is_none()))
        {
            return Ok(s);
        }
        let dv = sub(b.v, a.v);
        let dr = dot(u, dv);
        let transverse = sub(dv, mul(u, dr));
        let paa = mul(transverse, 2. / C);
        let va = dot(u, a.v);
        let vb = dot(u, b.v);
        s.data[..8].copy_from_slice(&[
            t,
            r,
            dr,
            r / (C - vb),
            r / (C + va),
            (C - vb) / (C - va),
            (C + va) / (C + vb),
            norm(paa),
        ]);
        let du = mul(transverse, 1. / r);
        let da = sub(gravity(b, self.mu), gravity(a, self.mu));
        let ddu = mul(
            sub(sub(da, mul(u, dot(u, da) + dot(du, dv))), mul(du, 2. * dr)),
            1. / r,
        );
        for (i, (terminal, state, k)) in [(&self.left, a, 1.), (&self.right, b, -1.)]
            .into_iter()
            .enumerate()
        {
            if let Some(term) = terminal {
                let ray = Ray {
                    u: mul(u, k),
                    du: mul(du, k),
                    ddu: mul(ddu, k),
                    paa: mul(paa, k),
                };
                term.evaluate(
                    state,
                    &ray,
                    &mut s.data[8 + 17 * i..][..17],
                    &mut s.margins[3 + 11 * i..][..11],
                )?;
            }
            bodies(
                terminal.as_ref(),
                state,
                mul(u, k),
                sky,
                self.a + self.bright,
                &mut s.data[8 + 17 * i..][..17],
                &mut s.margins[3 + 11 * i..][..11],
                if self.ground && i == 1 {
                    (products >> 25) & 0x7fff
                } else {
                    products >> (8 + 17 * i)
                },
                screen && products == 0,
            )?;
        }
        if self.ground && products >> 44 != 0 {
            // The station mount maps ENU to up, east, north.
            let [east, north] = [s.data[26], s.data[27]];
            s.data[44] = FRAC_PI_2 - s.data[28];
            if east.hypot(north) > 1e-14 {
                s.data[45] = east.atan2(north).rem_euclid(2. * PI)
            }
            if products & (1 << 46) != 0 {
                let q = b.pose.ok_or(Error::BadArg)?.0;
                s.data[46] = FRAC_PI_2 - angle(rotate(q, [0., 0., 1.]), sub(sky.sun, b.r));
            }
        }
        if s.data.iter().any(|x| !x.is_finite())
            || s.margins
                .iter()
                .any(|x| x.is_nan() || *x == f64::NEG_INFINITY)
        {
            return Err(Error::BadArg);
        }
        Ok(s)
    }
}
