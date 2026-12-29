//! Geometric access from sampled inertial states. Times are coordinate seconds
//! from one declared origin. Root bounds apply only to the Hermite interpolant.
mod ground;
mod sampled;
pub use ground::*;
use orbital_orientation::{rotate, Rotation};
pub use orbital_orientation::{Instant, Scale, Table, V};
pub use sampled::*;
use std::f64::consts::PI;

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Error {
    InvalidInput,
    OrientationUnavailable(f64),
    Budget,
    Resolution,
    IterationLimit { width_s: f64, iterations: usize },
}
type Result<T> = std::result::Result<T, Error>;
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Frame {
    Eme2000,
    Gcrf,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Model {
    ConstantRotation,
    Eop(Scale),
}
pub enum Orientation<'a> {
    /// Passive z rotation at angle_at_zero_rad + rate_rad_s * t.
    ConstantRotation {
        rate_rad_s: f64,
        angle_at_zero_rad: f64,
    },
    /// J2000 coordinates and caller-prepared Earth orientation and leap tables.
    Eop {
        table: Box<Table<'a>>,
        scale: Scale,
        fixed: Option<[f64; 5]>,
        leaps: &'a [u8],
        reject_predicted: bool,
    },
}
#[derive(Clone, Copy, Debug)]
pub struct Anchor {
    pub epoch: Instant,
    pub position_km: V,
    pub velocity_km_s: V,
}
#[derive(Clone, Copy, Debug)]
pub struct Site {
    origin: V,
    up: V,
    mask: f64,
}
fn dot(a: V, b: V) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
fn sub(a: V, b: V) -> V {
    std::array::from_fn(|i| a[i] - b[i])
}
fn transpose(m: Rotation) -> Rotation {
    std::array::from_fn(|i| m.map(|r| r[i]))
}
impl Site {
    pub fn geodetic(
        latitude_deg: f64,
        longitude_deg: f64,
        height_km: f64,
        a_km: f64,
        f: f64,
        mask_deg: f64,
    ) -> Result<Self> {
        if latitude_deg.abs() > 90.
            || longitude_deg.abs() > 180.
            || !(0.0..1.).contains(&f)
            || !a_km.is_finite()
            || a_km <= 0.
        {
            return Err(Error::InvalidInput);
        }
        let p = latitude_deg * (PI / 180.);
        let l = longitude_deg * (PI / 180.);
        let up = [
            p.cos() * l.cos(),
            p.cos() * std::hint::black_box(l).sin(),
            std::hint::black_box(p).sin(),
        ];
        let e = f * (2. - f);
        let n = a_km / (1. - e * up[2] * up[2]).sqrt();
        Self::fixed(
            [
                (n + height_km) * up[0],
                (n + height_km) * up[1],
                (n * (1. - e) + height_km) * up[2],
            ],
            up,
            mask_deg,
        )
    }
    pub fn fixed(origin_km: V, unit_up: V, mask_deg: f64) -> Result<Self> {
        if !origin_km.iter().chain(&unit_up).all(|v| v.is_finite())
            || (dot(unit_up, unit_up) - 1.).abs() > 1e-12
            || !(-90. ..=90.).contains(&mask_deg)
        {
            return Err(Error::InvalidInput);
        }
        Ok(Self {
            origin: origin_km,
            up: unit_up,
            mask: mask_deg,
        })
    }
    fn elevation(self, r: V) -> Result<f64> {
        let d = sub(r, self.origin);
        let range = dot(d, d).sqrt();
        if !range.is_finite() {
            return Err(Error::InvalidInput);
        }
        Ok(if range == 0. {
            90.
        } else {
            (dot(d, self.up) / range).clamp(-1., 1.).asin() * 180. / PI
        })
    }
}
#[derive(Debug)]
pub struct Look {
    pub frame: Frame,
    pub model: Model,
    pub time_s: f64,
    pub spacecraft_inertial_km: V,
    pub spacecraft_fixed_km: V,
    pub site_inertial_km: V,
    pub site_fixed_km: V,
    /// Both sightlines point from the observer to the spacecraft.
    pub sightline_inertial_km: V,
    pub sightline_fixed_km: V,
    pub range_km: f64,
    pub elevation_deg: f64,
}
const FS: i64 = 1_000_000_000_000_000;
fn shifted(a: Instant, t: f64) -> Instant {
    let fs = a.fs + (t.fract() * FS as f64).round() as i64;
    Instant {
        sec: a.sec + t.trunc() as i64 + fs.div_euclid(FS),
        fs: fs.rem_euclid(FS),
    }
}
fn instant(t: f64) -> Instant {
    shifted(Instant { sec: 0, fs: 0 }, t)
}
fn gap(a: Instant, b: Instant) -> f64 {
    let s = b.sec - a.sec;
    let f = b.fs - a.fs;
    if s > 0 && f < 0 {
        (s - 1) as f64 + (f + FS) as f64 / FS as f64
    } else {
        s as f64 + f as f64 / FS as f64
    }
}
fn hermite(a: Anchor, b: Anchor, h: f64, u: f64) -> V {
    let u2 = u * u;
    let u3 = u2 * u;
    let w = [
        2. * u3 - 3. * u2 + 1.,
        (u3 - 2. * u2 + u) * h,
        -2. * u3 + 3. * u2,
        (u3 - u2) * h,
    ];
    std::array::from_fn(|i| {
        0. + a.position_km[i] * w[0]
            + a.velocity_km_s[i] * w[1]
            + b.position_km[i] * w[2]
            + b.velocity_km_s[i] * w[3]
    })
}
pub struct Arc<'a> {
    rows: &'a [Anchor],
    frame: Frame,
    orientation: Orientation<'a>,
}
impl<'a> Arc<'a> {
    pub fn new(rows: &'a [Anchor], frame: Frame, orientation: Orientation<'a>) -> Result<Self> {
        if !(2..=10000).contains(&rows.len())
            || rows.iter().any(|a| {
                a.epoch.sec.unsigned_abs() > 1 << 52
                    || !(0..FS).contains(&a.epoch.fs)
                    || !a
                        .position_km
                        .iter()
                        .chain(&a.velocity_km_s)
                        .all(|x| x.is_finite())
            })
            || rows
                .windows(2)
                .any(|w| w[0].epoch.project() >= w[1].epoch.project())
        {
            return Err(Error::InvalidInput);
        }
        Ok(Self {
            rows,
            frame,
            orientation,
        })
    }
    pub fn model(&self) -> Model {
        match self.orientation {
            Orientation::ConstantRotation { .. } => Model::ConstantRotation,
            Orientation::Eop { scale, .. } => Model::Eop(scale),
        }
    }
    fn factors(&self, e: Instant) -> Result<(Rotation, Rotation)> {
        let t = e.project();
        match &self.orientation {
            Orientation::ConstantRotation {
                rate_rad_s,
                angle_at_zero_rad,
            } => {
                let a = rate_rad_s * t + angle_at_zero_rad;
                if !a.is_finite() {
                    return Err(Error::InvalidInput);
                }
                let c = a.cos();
                let s = std::hint::black_box(a).sin();
                Ok((
                    [[c, s, 0.], [-s, c, 0.], [0., 0., 1.]],
                    [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]],
                ))
            }
            Orientation::Eop {
                table,
                scale,
                fixed,
                leaps,
                reject_predicted,
            } => table
                .resolve(e, *scale, *fixed, leaps, *reject_predicted)
                .and_then(|(tt, angle, p)| {
                    table.factors(tt, angle, p, self.frame == Frame::Eme2000)
                })
                .ok_or(Error::OrientationUnavailable(t)),
        }
    }
    fn at(&self, t: f64) -> Result<(Instant, V)> {
        let i = self.rows.partition_point(|a| a.epoch.project() <= t);
        if i == 0 {
            return Err(Error::InvalidInput);
        }
        let a = self.rows[i - 1];
        if a.epoch.project() == t {
            return Ok((a.epoch, a.position_km));
        }
        let b = *self.rows.get(i).ok_or(Error::InvalidInput)?;
        let h = gap(a.epoch, b.epoch);
        Ok((instant(t), hermite(a, b, h, (t - a.epoch.project()) / h)))
    }
    fn fixed(&self, e: Instant, r: V) -> Result<V> {
        let (q, w) = self.factors(e)?;
        Ok(rotate(w, rotate(q, r)))
    }
    pub fn look(&self, site: Site, t: f64) -> Result<Look> {
        let (e, r) = self.at(t)?;
        let (q, w) = self.factors(e)?;
        let fixed = rotate(w, rotate(q, r));
        let origin = rotate(transpose(q), rotate(transpose(w), site.origin));
        let d = sub(fixed, site.origin);
        Ok(Look {
            frame: self.frame,
            model: self.model(),
            time_s: t,
            site_fixed_km: site.origin,
            site_inertial_km: origin,
            spacecraft_inertial_km: r,
            spacecraft_fixed_km: fixed,
            sightline_fixed_km: d,
            sightline_inertial_km: sub(r, origin),
            range_km: dot(d, d).sqrt(),
            elevation_deg: site.elevation(fixed)?,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::Site;

    #[test]
    fn elevated_site_matches_ground_ellipsoid() {
        // Orbital.Foundation.Ellipsoid.site(wgs84(), 45.0, 30.0, 0.5)
        let site = Site::geodetic(45., 30., 0.5, 6378.137, 1. / 298.257223563, 10.).unwrap();
        let up = [0.6123724356957946, 0.35355339059327373, 0.7071067811865475];
        let origin = [3912.654651205891, 2258.972216119762, 4487.701962256512];
        assert_eq!(site.up.map(f64::to_bits), up.map(f64::to_bits));
        assert_eq!(site.origin.map(f64::to_bits), origin.map(f64::to_bits));
    }

    #[test]
    fn erfa_wgs84_geocentric_position() {
        // ERFA t_gd2gc, WGS84 case (radians and metres).
        // https://github.com/liberfa/erfa/blob/master/src/t_erfa_c.c#L4138-L4166
        let site = Site::geodetic(
            (-0.5_f64).to_degrees(),
            3.1_f64.to_degrees(),
            2.5,
            6378.137,
            1. / 298.257223563,
            0.,
        )
        .unwrap();
        let metres = [
            -5_599_000.557_704_995,
            233_011.672_234_792_03,
            -3_040_909.470_698_336_3,
        ];
        for (km, expected) in site.origin.into_iter().zip(metres) {
            assert!((km * 1000. - expected).abs() < 1e-7);
        }
    }
}
