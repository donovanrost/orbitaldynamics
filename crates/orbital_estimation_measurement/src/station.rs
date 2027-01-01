use crate::{dual::*, finite, media, Error, Invalid, State};
use std::f64::consts::TAU;
const C: f64 = 299_792.458;

/// Coefficients and their time derivatives, height in km, zenith delays in m.
#[derive(Clone, Copy, Debug)]
pub struct Atmosphere {
    pub hydro: [[f64; 2]; 3],
    pub wet: [[f64; 2]; 3],
    pub height: f64,
    pub dry_delay: [f64; 2],
    pub wet_delay: [f64; 2],
}

/// Inertial coordinates at the tag. Drift is the terrestrial coordinate
/// derivative expressed in those axes, before applying the spin correction.
#[derive(Clone, Copy, Debug)]
pub struct Site {
    pub origin: [f64; 3],
    pub velocity: [f64; 3],
    pub drift: Option<[f64; 3]>,
    pub east: [f64; 3],
    pub north: [f64; 3],
    pub up: [f64; 3],
    pub omega: [f64; 3],
    pub axis: [f64; 3],
    pub spin: f64,
    pub min_sin: f64,
    pub mu: f64,
    pub j2: f64,
    pub radius: f64,
    pub height: f64,
    pub atmosphere: Option<Atmosphere>,
    pub refraction: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Tag {
    Receive,
    Transmit,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Range,
    RangeRate,
    AzEl,
    RaDec,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Scale {
    Half,
    RoundTrip,
}
#[derive(Clone, Copy, Debug)]
pub enum Path<'a> {
    Downlink,
    TwoWay(Scale),
    ThreeWay(Scale, &'a Site),
}
#[derive(Clone, Copy, Debug)]
pub struct Endpoint<'a> {
    pub receiver: &'a Site,
    pub path: Path<'a>,
    pub tag: Tag,
}

/// One row per component, with a second block for integrated rate only.
#[derive(Clone, Debug)]
pub struct Prediction {
    pub values: Vec<f64>,
    pub start: Vec<State>,
    pub end: Option<Vec<State>>,
    /// Downlink first, then uplink if present. One entry per epoch.
    pub light_times: Vec<[f64; 2]>,
}

type Motion = [V; 4];
fn motion(r: V, v: V, s: &Site) -> Result<Motion, Error> {
    let r2 = dot(r, r);
    let k = c(-s.mu) / (r2 * r2.sqrt());
    let jerk = scale(sub(v, scale(r, c(3.) * dot(r, v) / r2)), k);
    let [x, y, z] = r;
    let q = c(5.) * (z * z) / r2;
    let jscale = k * c(1.5 * s.j2 * s.radius * s.radius) / r2;
    let zonal = scale([x * (c(1.) - q), y * (c(1.) - q), z * (c(3.) - q)], jscale);
    let a = add(scale(r, k), zonal);
    check(a)?;
    check(jerk)?;
    Ok([r, v, a, jerk])
}
fn shift([r, v, a, j]: Motion, t: f64) -> Result<(V, V), Error> {
    let p = add(
        r,
        scale(
            add(
                v,
                scale(add(scale(a, c(0.5)), scale(j, c(t * (1. / 6.)))), c(t)),
            ),
            c(t),
        ),
    );
    let u = add(v, scale(add(a, scale(j, c(0.5 * t))), c(t)));
    check(p)?;
    check(u)?;
    Ok((p, u))
}

impl Site {
    fn validate(&self) -> Result<(), Error> {
        let scalars = [
            self.spin,
            self.min_sin,
            self.mu,
            self.j2,
            self.radius,
            self.height,
        ];
        let vectors = [
            self.origin,
            self.velocity,
            self.east,
            self.north,
            self.up,
            self.omega,
            self.axis,
        ];
        if !scalars
            .iter()
            .chain(vectors.iter().flatten())
            .chain(self.drift.iter().flatten())
            .all(|x| x.is_finite())
        {
            return Err(Error::Malformed);
        }
        if let Some(a) = self.atmosphere {
            if !a.height.is_finite()
                || !a
                    .hydro
                    .iter()
                    .chain(&a.wet)
                    .flatten()
                    .chain(&a.dry_delay)
                    .chain(&a.wet_delay)
                    .all(|x| x.is_finite())
            {
                return Err(Error::Malformed);
            }
        }
        Ok(())
    }

    fn rotate(&self, v: V, t: D) -> V {
        if self.spin == 0. {
            return v;
        }
        let angle = t * c(self.spin);
        let s = (c(0.5) * angle).sin();
        let axis = self.axis.map(c);
        let transverse = cross(axis, v);
        add(
            v,
            add(
                scale(transverse, angle.sin()),
                scale(cross(axis, transverse), c(2.) * (s * s)),
            ),
        )
    }
    fn transmit(&self, t: D) -> V {
        let origin = self.origin.map(c);
        self.rotate(
            self.drift
                .map_or(origin, |d| add(origin, scale(d.map(c), t))),
            t,
        )
    }
    fn speed(&self, p: V, t: D) -> V {
        let v = cross(self.omega.map(c), p);
        self.drift.map_or(v, |d| add(v, self.rotate(d.map(c), t)))
    }
}

fn solve(mut t: f64, mut step: impl FnMut(f64) -> Result<f64, Error>) -> Result<f64, Error> {
    for _ in 0..10 {
        let next = finite(step(t)?)?;
        if finite(next - t)?.abs() <= 2e-16 * t.abs().max(1.) {
            return Ok(next);
        }
        t = next;
    }
    Err(Error::Invalid(Invalid::LightTimeNotConverged))
}

struct Leg<'a> {
    site: &'a Site,
    ray: V,
    length: D,
    unit: V,
    up: V,
    sine: D,
    rate: D,
    relative: V,
    tag_rate: D,
}
impl<'a> Leg<'a> {
    fn new(site: &'a Site, ray: V, length: D, up: V) -> Result<Self, Error> {
        let unit = scale(ray, c(1.) / length);
        let sine = dot(unit, up).check()?;
        if sine.0 < site.min_sin {
            return Err(Error::Invalid(Invalid::BelowMask));
        }
        Ok(Self {
            site,
            ray,
            length,
            unit,
            up,
            sine,
            rate: c(0.),
            relative: [c(0.); 3],
            tag_rate: c(1.),
        })
    }
    fn correct(&self, rates: bool) -> Result<[D; 2], Error> {
        let atm = self.site.atmosphere;
        if atm.is_some() && self.sine.0 <= 0. {
            return Err(Error::Invalid(Invalid::TroposphereBelowHorizon));
        }
        if rates {
            let spin = scale(cross(self.site.omega.map(c), self.up), self.tag_rate);
            let ds = (dot(self.relative, self.up) - self.sine * self.rate) / self.length
                + dot(self.unit, spin);
            // With weather on one leg only, the ground still evaluates
            // the other leg's geometric sine rate before adding zero delay.
            ds.check()?;
            atm.map_or(Ok([c(0.); 2]), |a| a.delay([self.sine, ds]))
        } else {
            Ok([atm.map_or(c(0.), |a| a.slant(self.sine)).check()?, c(0.)])
        }
    }
    fn angles(&self, kind: Kind) -> Result<[D; 2], Error> {
        let s = self.site;
        let [x, y, z] = if kind == Kind::AzEl {
            [s.north, s.east, s.up].map(|axis| dot(axis.map(c), self.ray))
        } else {
            self.ray
        };
        z.check()?;
        let h2 = (x * x + y * y).check()?;
        if h2.0 <= 1e-28 * self.length.0 * self.length.0 {
            return Err(Error::Invalid(Invalid::SingularAngles));
        }
        let a = y.atan2(x).check()?;
        let mut e = z.atan2(h2.sqrt()).check()?;
        if kind == Kind::AzEl && s.refraction {
            if e.0 < 0. {
                return Err(Error::Invalid(Invalid::RefractionBelowHorizon));
            }
            e = media::apparent(e, s.height).check()?;
        }
        Ok([if a.0 < 0. { a + c(TAU) } else { a }, e])
    }
}

// Iterate plain event times. Differentiate the implicit root only after convergence.
fn spacecraft<'a>(
    r: V,
    v: V,
    s: &'a Site,
    other: Option<&'a Site>,
    sign: f64,
    rates: bool,
) -> Result<(Leg<'a>, Option<Leg<'a>>), Error> {
    let m = motion(r, v, s)?;
    let simple = m.map(plain);
    if r.map(|x| x.0) == s.origin {
        return Err(Error::Invalid(Invalid::CoincidentStation));
    }
    let origin = s.origin.map(c);
    let t = solve(0., |t| {
        Ok(sign * norm(sub(shift(simple, t)?.0, origin)).0 / C)
    })?;
    let (fixed, mut velocity) = shift(m, t)?;
    let ray = sub(fixed, origin);
    let len = norm(ray);
    let u = scale(plain(ray), c(1. / len.0));
    let speed = plain(velocity);
    let delta = (len - c(len.0)) / (c(sign * C) - dot(u, speed));
    let bounce = add(fixed, scale(speed, delta));
    let length = c(len.0) + c(sign * C) * delta;
    let mut leg = Leg::new(s, sub(bounce, origin), length, s.up.map(c))?;
    let mut factor = c(1.);
    if rates {
        velocity = add(
            velocity,
            scale(add(simple[2], scale(simple[3], c(t))), delta),
        );
        let vs = s.velocity.map(c);
        leg.rate = (dot(leg.unit, sub(velocity, vs))
            / (c(1.) - dot(leg.unit, velocity) / c(sign * C)))
        .check()?;
        factor = c(1.) + leg.rate / c(sign * C);
        leg.relative = sub(scale(velocity, factor), vs);
        check(leg.relative)?;
    }
    if let Some(other) = other {
        let next = ground(bounce, velocity, other, c(t) + delta, factor, sign, rates)?;
        if sign > 0. {
            Ok((next, Some(leg)))
        } else {
            Ok((leg, Some(next)))
        }
    } else {
        Ok((leg, None))
    }
}

fn ground(
    p: V,
    v: V,
    s: &Site,
    tb: D,
    factor: D,
    sign: f64,
    rates: bool,
) -> Result<Leg<'_>, Error> {
    let bounce = plain(p);
    let t = solve(tb.0, |t| {
        Ok(tb.0 + sign * norm(sub(bounce, s.transmit(c(t)))).0 / C)
    })?;
    let fixed = s.transmit(c(t));
    if bounce.map(|x| x.0) == fixed.map(|x| x.0) {
        return Err(Error::Invalid(Invalid::CoincidentStation));
    }
    let ray = sub(p, fixed);
    let len = norm(ray);
    let u = scale(plain(ray), c(1. / len.0));
    let v0 = s.speed(fixed, c(t));
    let rhs = tb + len / c(sign * C);
    let radial = dot(u, v0).check()?;
    let delta = (rhs - c(rhs.0)) / c(1. + radial.0 / (sign * C));
    let origin = add(fixed, scale(v0, delta));
    let te = c(t) + delta;
    let mut leg = Leg::new(
        s,
        sub(p, origin),
        len - radial * delta,
        s.rotate(s.up.map(c), te),
    )?;
    if rates {
        let vs = s.speed(origin, te);
        leg.rate = (dot(leg.unit, sub(v, vs)) * factor / (c(1.) + dot(leg.unit, vs) / c(sign * C)))
            .check()?;
        leg.tag_rate = factor + leg.rate / c(sign * C);
        leg.relative = sub(scale(v, factor), scale(vs, leg.tag_rate));
        check(leg.relative)?;
    }
    Ok(leg)
}

impl Endpoint<'_> {
    /// Evaluate one tagged event. Angle pairs always use the received downlink.
    pub fn evaluate(self, kind: Kind, state: State) -> Result<Prediction, Error> {
        let angles = matches!(kind, Kind::AzEl | Kind::RaDec);
        if (angles && self.tag == Tag::Transmit) || !state.iter().all(|x| x.is_finite()) {
            return Err(Error::Malformed);
        }
        let rates = kind == Kind::RangeRate;
        let path = if angles { Path::Downlink } else { self.path };
        let (other, scale) = match path {
            Path::Downlink => (None, Scale::RoundTrip),
            Path::TwoWay(k) => (Some(self.receiver), k),
            Path::ThreeWay(k, tx) => (Some(tx), k),
        };
        self.receiver.validate()?;
        if let Path::ThreeWay(_, tx) = path {
            tx.validate()?;
        }
        let r = vars(state, 0);
        let v = vars(state, 3);
        let s = self.receiver;
        let (down, up) = match (self.tag, other) {
            (Tag::Transmit, None) => (ground(r, v, s, c(0.), c(1.), 1., rates)?, None),
            (Tag::Transmit, Some(tx)) => spacecraft(r, v, tx, Some(s), 1., rates)?,
            (Tag::Receive, _) => spacecraft(r, v, s, other, -1., rates)?,
        };
        let times = [
            down.length.0 / C,
            up.as_ref().map_or(0., |l| l.length.0 / C),
        ];
        let rows = if angles {
            down.angles(kind)?.to_vec()
        } else {
            let mut l = down.length;
            let mut r = down.rate;
            if let Some(b) = &up {
                l = (l + b.length).check()?;
                r = (r + b.rate).check()?;
            }
            if down.site.atmosphere.is_some()
                || up.as_ref().is_some_and(|leg| leg.site.atmosphere.is_some())
            {
                for leg in std::iter::once(&down).chain(up.as_ref()) {
                    let [dl, dr] = leg.correct(rates)?;
                    l = (l + dl).check()?;
                    r = (r + dr).check()?;
                }
            }
            let value = if rates { r } else { l };
            vec![if scale == Scale::Half {
                value * c(0.5)
            } else {
                value
            }]
        };
        Ok(Prediction {
            values: rows.iter().map(|x| x.0).collect(),
            start: rows.into_iter().map(D::grad).collect(),
            end: None,
            light_times: vec![times],
        })
    }
}

/// Difference the two tagged ranges over the caller's split-epoch interval.
/// Keep independent Cartesian blocks even for a repeated state sample.
pub fn integrated_rate(
    start: (Endpoint<'_>, State),
    end: (Endpoint<'_>, State),
    dt: f64,
) -> Result<Prediction, Error> {
    if !dt.is_finite() || dt <= 0. {
        return Err(Error::Malformed);
    }
    let mut a = start.0.evaluate(Kind::Range, start.1)?;
    let b = end.0.evaluate(Kind::Range, end.1)?;
    a.values[0] = finite((b.values[0] - a.values[0]) / dt)?;
    a.start[0] = a.start[0].map(|x| -x / dt);
    let row = b.start[0].map(|x| x / dt);
    for &x in a.start[0].iter().chain(&row) {
        finite(x)?;
    }
    a.end = Some(vec![row]);
    a.light_times.extend(b.light_times);
    Ok(a)
}
