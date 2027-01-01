//! Specular reflection from a flat mirror, with cylindrical occultation.
//! Positions are Earth-centred. Directions are unit vectors in the indicated frame.
pub mod interval;
pub mod overlap;
pub mod search;
pub mod sizing;
use std::f64::consts::PI;

type V = [f64; 3];
fn dot(a: V, b: V) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
fn finite(v: V) -> bool {
    v[0].is_finite() & v[1].is_finite() & v[2].is_finite()
}
fn norm(a: V) -> f64 {
    dot(a, a).sqrt()
}
fn scale(a: V, k: f64) -> V {
    a.map(|x| x * k)
}
fn sub(a: V, b: V) -> V {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}
fn degrees(x: f64) -> f64 {
    x * 180.0 / PI
}

/// Fixed-frame projection of a trajectory ground report.
#[derive(Clone, Copy, Debug)]
pub struct Observation {
    pub fixed_km: V,
    pub fixed_sun_unit: V,
    pub time_s: f64,
    pub inertial_to_fixed: [V; 3],
}
impl From<&orbital_trajectory::GroundReport> for Observation {
    fn from(r: &orbital_trajectory::GroundReport) -> Self {
        Self {
            fixed_km: r.fixed_km,
            fixed_sun_unit: r.fixed_sun_unit,
            time_s: r.time_s,
            inertial_to_fixed: r.inertial_to_fixed,
        }
    }
}
/// Fixed site and reflector. The diameter factor is the tangent of the
/// solar half angle. Signed bias selects the axis of the projected ellipse.
#[derive(Clone, Copy, Debug)]
pub struct Optics {
    pub up: V,
    pub ground_km: V,
    pub radius_km: f64,
    pub diameter_factor: f64,
    pub flux_w_m2: f64,
    pub area_m2: f64,
    pub reflectivity: f64,
    pub transmission: f64,
    pub min_elevation_deg: f64,
    pub solar_half_deg: f64,
    pub bias_slope: f64,
}
#[derive(Clone, Copy, Debug)]
pub struct Site {
    pub optics: Optics,
    pub max_sun_deg: f64,
    pub max_incidence_deg: f64,
    pub max_rate_deg_s: f64,
    pub dimension_m: f64,
    pub target_radius_km: f64,
}
/// Mirror-to-site direction and bisector normal are inertial after evaluation.
/// A vanishing bisector has a zero normal and a negative normal margin.
#[derive(Clone, Copy, Debug, Default)]
pub struct Geometry {
    pub range_km: f64,
    pub elevation_deg: f64,
    pub target_sun_deg: f64,
    pub off_nadir_deg: f64,
    pub direction: V,
    pub normal: V,
    pub normal_margin: f64,
    pub shadow_km: f64,
    pub incidence_deg: f64,
    pub ground_cosine: f64,
    pub diameter_m: f64,
    pub power_w: f64,
    pub irradiance_w_m2: f64,
    pub elevation_margin_deg: f64,
    pub horizon_margin_deg: f64,
    pub offset_km: f64,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PointError {
    Site,
    Current,
    Prior,
}

impl core::fmt::Display for PointError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Site => f.write_str("invalid illumination site"),
            Self::Current => f.write_str("invalid current pointing"),
            Self::Prior => f.write_str("invalid prior pointing"),
        }
    }
}

impl core::error::Error for PointError {}

/// Order of the nine independent search functions. Horizon is strict.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Margin {
    Horizon,
    Elevation,
    Darkness,
    Shadow,
    Normal,
    Incidence,
    Tracking,
    Rate,
    Size,
}
#[derive(Clone, Copy, Debug, Default)]
pub struct Evaluation {
    pub geometry: Geometry,
    pub footprint_w_m2: f64,
    pub rate_deg_s: Option<f64>,
    pub margins: [f64; 9],
    pub known: u16,
    pub passed: u16,
}
impl Evaluation {
    pub fn margin(&self, id: Margin) -> Option<f64> {
        (self.known & (1 << id as usize) != 0).then(|| self.margins[id as usize])
    }
    pub fn feasible(&self) -> bool {
        self.passed == 511
    }
}
impl Optics {
    #[inline]
    fn finite(&self) -> bool {
        finite(self.up)
            && finite(self.ground_km)
            && [
                self.radius_km,
                self.diameter_factor,
                self.flux_w_m2,
                self.area_m2,
                self.reflectivity,
                self.transmission,
                self.min_elevation_deg,
                self.solar_half_deg,
                self.bias_slope,
            ]
            .iter()
            .all(|x| x.is_finite())
    }
    /// Fixed-frame geometry before inertial rotation and footprint averaging.
    fn geometry(&self, p: V, sun: V) -> Option<Geometry> {
        let Optics {
            up,
            ground_km,
            radius_km: radius,
            diameter_factor,
            flux_w_m2: flux,
            area_m2: area,
            reflectivity,
            transmission,
            min_elevation_deg: min_elev,
            solar_half_deg: solar_half,
            bias_slope: bias,
        } = *self;
        let v = sub(p, ground_km);
        let range = norm(v);
        if range <= 0.0 {
            return None;
        }
        let elevation = degrees((dot(v, up) / range).clamp(-1.0, 1.0).asin());
        let target_sun = degrees(dot(up, sun).clamp(-1.0, 1.0).asin());
        let direction = scale(v, -1.0 / range);
        let nadir = scale(scale(p, -1.0), 1.0 / norm(p));
        let off_nadir = degrees(dot(direction, nadir).clamp(-1.0, 1.0).acos());
        let axial = dot(p, sun);
        let shadow = axial.max(norm(sub(p, scale(sun, axial))) - radius);
        let vector = [
            sun[0] + direction[0],
            sun[1] + direction[1],
            sun[2] + direction[2],
        ];
        let n = norm(vector);
        let normal = if n < 1.0e-12 {
            [0.0; 3]
        } else {
            scale(vector, 1.0 / n)
        };
        let cosine = dot(normal, sun).max(0.0);
        let incidence = degrees(cosine.clamp(-1.0, 1.0).acos());
        let diameter = 2.0 * range * 1000.0 * diameter_factor;
        let power = if shadow >= 0.0 {
            flux * area * cosine * reflectivity * transmission
        } else {
            0.0
        };
        let ground_cosine = (elevation * PI / 180.0).sin().max(0.0);
        let irradiance = power * ground_cosine / (PI * (diameter / 2.0).powi(2));
        let output = [
            range,
            elevation,
            target_sun,
            off_nadir,
            direction[0],
            direction[1],
            direction[2],
            normal[0],
            normal[1],
            normal[2],
            n - 1.0e-12,
            shadow,
            incidence,
            ground_cosine,
            diameter,
            power,
            irradiance,
            elevation - min_elev,
            elevation - solar_half,
            range * bias,
        ];

        output.iter().all(|v| v.is_finite()).then_some(Geometry {
            range_km: range,
            elevation_deg: elevation,
            target_sun_deg: target_sun,
            off_nadir_deg: off_nadir,
            direction,
            normal,
            normal_margin: output[10],
            shadow_km: shadow,
            incidence_deg: incidence,
            ground_cosine,
            diameter_m: diameter,
            power_w: power,
            irradiance_w_m2: irradiance,
            elevation_margin_deg: output[17],
            horizon_margin_deg: output[18],
            offset_km: output[19],
        })
    }
    #[inline(never)]
    fn sample(&self, s: &Observation) -> Option<Geometry> {
        let pos = s.fixed_km;
        let sun = s.fixed_sun_unit;
        if !(finite(pos)
            & finite(sun)
            & s.time_s.is_finite()
            & s.inertial_to_fixed.into_iter().all(finite))
            || (dot(sun, sun) - 1.).abs() > 1e-10
            || norm(pos) <= self.radius_km
        {
            return None;
        }
        let mut g = self.geometry(pos, sun)?;
        let m = s.inertial_to_fixed;
        let inertial = |v| std::array::from_fn(|j| dot([m[0][j], m[1][j], m[2][j]], v));
        g.direction = inertial(g.direction);
        g.normal = inertial(g.normal);
        (finite(g.direction) & finite(g.normal)).then_some(g)
    }
}
fn tracking(a: &Geometry, b: &Geometry, dt: f64) -> Option<f64> {
    if dt <= 0.0 || a.normal_margin < 0.0 || b.normal_margin < 0.0 {
        return None;
    }
    let [x, y, z] = a.normal;
    let [u, v, w] = b.normal;
    Some(
        degrees(
            norm([y * w - z * v, z * u - x * w, x * v - y * u]).atan2(dot([x, y, z], [u, v, w])),
        ) / dt,
    )
}

impl Site {
    #[inline(always)]
    pub fn evaluate(
        &self,
        current: &Observation,
        prior: Option<&Observation>,
    ) -> Result<Evaluation, PointError> {
        let c = &self.optics;
        if !c.finite()
            || ![
                self.max_sun_deg,
                self.max_incidence_deg,
                self.max_rate_deg_s,
                self.dimension_m,
                self.target_radius_km,
            ]
            .iter()
            .all(|x| x.is_finite())
            || c.radius_km <= 0.
            || c.diameter_factor <= 0.
        {
            return Err(PointError::Site);
        }
        let g = c.sample(current).ok_or(PointError::Current)?;
        let rate = match prior {
            Some(p) => {
                let old = c.sample(p).ok_or(PointError::Prior)?;
                let dt = current.time_s - p.time_s;
                if dt <= 0. {
                    return Err(PointError::Prior);
                }
                tracking(&old, &g, dt)
            }
            None => None,
        };
        let radius = self.target_radius_km;
        let short = radius * g.ground_cosine;
        let (a, b) = if g.offset_km < 0. {
            (radius, short)
        } else {
            (short, radius)
        };
        let footprint_w_m2 =
            g.irradiance_w_m2 * overlap::fraction(a, b, g.diameter_m / 2000., g.offset_km.abs());
        let dimension = self.dimension_m;
        let limit = 0.05 * g.diameter_m;
        let mut ratio_margin = 0.05 - dimension / g.diameter_m;
        if (ratio_margin >= 0.0) != (dimension <= limit) {
            ratio_margin = (limit - dimension) / g.diameter_m;
        }
        let mut margins = [
            g.horizon_margin_deg,
            g.elevation_margin_deg,
            self.max_sun_deg - g.target_sun_deg,
            g.shadow_km,
            g.normal_margin,
            self.max_incidence_deg - g.incidence_deg,
            if rate.is_some() { 1.0 } else { 0.0 },
            rate.map_or(0.0, |v| self.max_rate_deg_s - v),
            ratio_margin,
        ];
        if !margins.iter().all(|n| n.is_finite()) || rate.is_some_and(|n| !n.is_finite()) {
            return Err(PointError::Current);
        }
        let mut known: u16 = 0x1ff;
        if rate.is_none() {
            known &= !(3 << 6);
        }
        for (i, margin) in margins.iter_mut().enumerate() {
            if known & (1 << i) == 0 {
                *margin = 0.0;
            }
        }
        let mut passed = 0u16;
        for (i, m) in margins.iter().enumerate() {
            if known & (1 << i) != 0 && (if i == 0 { *m > 0.0 } else { *m >= 0.0 }) {
                passed |= 1 << i;
            }
        }
        Ok(Evaluation {
            geometry: g,
            footprint_w_m2,
            rate_deg_s: rate,
            margins,
            known,
            passed,
        })
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<PointError>();
    check::<search::SearchError>();
    check::<search::Rejection>();
    check::<sizing::SizingError>();
};
