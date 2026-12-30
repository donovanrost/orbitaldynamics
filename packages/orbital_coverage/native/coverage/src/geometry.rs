use orbital_trajectory::{
    dot,
    ephemeris::{Ephemeris, Epoch, StateEphemeris},
    reference_arc::ReferenceArc,
    rotate, V,
};
use std::f64::consts::{PI, TAU};

fn sub(a: V, b: V) -> V {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}
fn scale(a: V, s: f64) -> V {
    a.map(|v| v * s)
}
fn unit(a: V) -> V {
    scale(a, 1. / dot(a, a).sqrt())
}
fn cross([x, y, z]: V, [a, b, c]: V) -> V {
    [y * c - z * b, z * a - x * c, x * b - y * a]
}

pub struct Sensor {
    cos: f64,
    along: f64,
    across: f64,
    elev: f64,
    range: f64,
    lo: f64,
    hi: f64,
    bound: f64,
}
impl Sensor {
    pub fn new([cone, x, y, elev, range, lo, hi]: [f64; 7]) -> Self {
        let along = x.to_radians().tan();
        let across = y.to_radians().tan();
        let bound = cone.to_radians().min(along.hypot(across).atan());
        Self {
            cos: cone.to_radians().cos(),
            along,
            across,
            elev: elev.to_radians().sin(),
            range,
            lo: lo.to_radians().sin(),
            hi: hi.to_radians().sin(),
            bound,
        }
    }
    pub fn rect(&self) -> bool {
        self.along < 1e15
    }
    fn lit(&self) -> bool {
        self.lo > -1. || self.hi < 1.
    }
}

pub struct Member<'a> {
    pub arc: ReferenceArc<'a>,
    pub frames: &'a [[f64; 12]],
    pub sensor: &'a Sensor,
}
#[derive(Clone, Copy)]
pub struct Pose {
    r: V,
    z: V,
    x: V,
    y: V,
    sun: V,
    radius: f64,
}

// Passive ERA increment over at most 10 seconds. The other orientation
// factors vary slowly. Sun directions are interpolated in inertial axes.
fn spin([x, y, z]: V, dt: f64) -> V {
    let a = 7.29211514670698e-5 * dt;
    let s = a * (1. - a * a / 6.);
    let c = 1. - a * a * 0.5;
    [x * c + y * s, y * c - x * s, z]
}
impl Member<'_> {
    #[inline]
    pub fn pose(&self, t: f64) -> Option<Pose> {
        let at = Epoch::native(t).ok()?;
        let (r, v) = if self.sensor.rect() {
            let state = self.arc.state_at(at).ok()?;
            (state.position.position_km, Some(state.velocity_km_s))
        } else {
            (self.arc.position_at(at).ok()?.position_km, None)
        };
        let i = (t / 10.) as usize;
        let dt = t - i as f64 * 10.;
        let f = self.frames[i];
        let m = [[f[0], f[1], f[2]], [f[3], f[4], f[5]], [f[6], f[7], f[8]]];
        let r = spin(rotate(m, r), dt);
        let radius = dot(r, r).sqrt();
        let z = scale(r, -1. / radius);
        let (x, y) = if let Some(v) = v {
            let y = unit(cross(z, spin(rotate(m, v), dt)));
            (cross(y, z), y)
        } else {
            ([0.; 3], [0.; 3])
        };
        let sun = if self.sensor.lit() {
            let next = self.frames[i + 1];
            let d = std::array::from_fn(|j| f[j + 9] + dt * 0.1 * (next[j + 9] - f[j + 9]));
            unit(spin(rotate(m, d), dt))
        } else {
            [0.; 3]
        };
        Some(Pose {
            r,
            z,
            x,
            y,
            sun,
            radius,
        })
    }
}

pub struct Site {
    p: V,
    up: V,
    lon: f64,
    pub weight: f64,
    pub band: usize,
}
impl Site {
    pub fn new([lon, x, y, z, a, b, c, w, band]: [f64; 9]) -> Self {
        Self {
            p: [x, y, z],
            up: [a, b, c],
            lon: lon.to_radians(),
            weight: w,
            band: band as usize,
        }
    }
    #[inline]
    pub fn margin(&self, p: &Pose, s: &Sensor) -> f64 {
        let d = sub(self.p, p.r);
        let l = dot(d, d).sqrt();
        let h = dot(d, p.z);
        let mut g = (h - l * s.cos)
            .min(-dot(d, self.up) - l * s.elev)
            .min(s.range - l);
        if s.rect() {
            g = g
                .min(h * s.along - dot(d, p.x).abs())
                .min(h * s.across - dot(d, p.y).abs());
        }
        if s.lit() {
            let a = dot(p.sun, self.up);
            g = g.min((a - s.lo) * l).min((s.hi - a) * l);
        }
        g
    }
}

pub struct Ring {
    start: usize,
    end: usize,
    lat: f64,
    sin: f64,
    cos: f64,
}
pub fn rings(sites: &[Site]) -> Vec<Ring> {
    let mut rings = Vec::new();
    let mut start = 0;
    for row in sites.chunk_by(|a, b| a.up[2] == b.up[2]) {
        let p = row[0].p;
        let lat = p[2].atan2(p[0].hypot(p[1]));
        rings.push(Ring {
            start,
            end: start + row.len(),
            lat,
            sin: lat.sin(),
            cos: lat.cos(),
        });
        start += row.len();
    }
    rings
}
impl Pose {
    pub fn candidates(
        &self,
        s: &Sensor,
        sites: &[Site],
        rings: &[Ring],
        mut visit: impl FnMut(usize) -> Option<()>,
    ) -> Option<()> {
        // A ray intersecting the inscribed sphere enters the ellipsoid
        // first. Outside its tangent use the horizon plus the maximum
        // geodetic/geocentric latitude difference on WGS 84, rounded
        // outward (the surface support distance is at least the polar radius).
        let ratio = 6356.752314245 / self.radius;
        let k = s.bound.sin() / ratio;
        let cap = if k < 1. {
            k.asin() - s.bound
        } else {
            ratio.acos() + 0.0034
        } + 1e-9;
        let sin = -self.z[2];
        let cos = self.z[0].hypot(self.z[1]);
        let lat = sin.atan2(cos);
        if lat + cap < rings[0].lat || lat - cap > rings.last().unwrap().lat {
            return Some(());
        }
        let lon = self.r[1].atan2(self.r[0]);
        let limit = cap.cos() - 1e-13;
        let first = rings.partition_point(|r| r.lat < lat - cap);
        for r in &rings[first..] {
            if r.lat > lat + cap {
                break;
            }
            let a = limit - r.sin * sin;
            let b = r.cos * cos;
            if a > b {
                continue;
            }
            if a <= -b || b < 1e-14 {
                (r.start..r.end).try_for_each(&mut visit)?;
                continue;
            }
            let delta = (a / b).acos();
            let row = &sites[r.start..r.end];
            let mut window = |lo, hi| {
                let i = row.partition_point(|p| p.lon < lo);
                let j = row.partition_point(|p| p.lon <= hi);
                (r.start + i..r.start + j).try_for_each(&mut visit)
            };
            window(lon - delta, lon + delta)?;
            if lon - delta <= -PI {
                window(lon - delta + TAU, PI)?
            }
            if lon + delta >= PI {
                window(-PI, lon + delta - TAU)?
            }
        }
        Some(())
    }
}
