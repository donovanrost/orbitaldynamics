//! Geometric access for geocentric ephemerides. Times use the source clock.
//! Brackets bound crossings of the queried model only. Short passes may be missed.
mod anchors;
pub use anchors::Anchors;
pub use orbital_trajectory::ephemeris::Frame;
use orbital_trajectory::ephemeris::{valid_label, Domain, Ephemeris};
pub use orbital_trajectory::ephemeris::{Clock, Epoch, OrbitError};
mod ground;
mod sampled;
pub use ground::*;
pub use orbital_orientation::Predicted;
use orbital_orientation::{rotate, Axes, OrientationError, Rotation};
pub use orbital_orientation::{Earth, Fixed, Instant, Leaps, Rates, Scale, Table, V};
use orbital_trajectory::ephemeris::{gap, instant, shifted};
pub use sampled::*;
use std::f64::consts::PI;

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Error {
    InvalidInput,
    Orbit(OrbitError),
    Orientation {
        time_s: f64,
        error: OrientationError,
    },
    Budget,
    Resolution,
    IterationLimit {
        width_s: f64,
        iterations: usize,
    },
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidInput => f.write_str("invalid access input"),
            Self::Orbit(_) => f.write_str("access orbit query failed"),
            Self::Orientation { time_s, .. } => {
                write!(f, "access orientation failed at {time_s} s")
            }
            Self::Budget => f.write_str("access budget exhausted"),
            Self::Resolution => f.write_str("insufficient access resolution"),
            Self::IterationLimit {
                width_s,
                iterations,
            } => write!(
                f,
                "access iteration limit reached after {iterations} iterations at width {width_s} s"
            ),
        }
    }
}

impl core::error::Error for Error {
    fn source(&self) -> Option<&(dyn core::error::Error + 'static)> {
        match self {
            Self::Orbit(cause) => Some(cause),
            Self::Orientation { error, .. } => Some(error),
            Self::InvalidInput | Self::Budget | Self::Resolution | Self::IterationLimit { .. } => {
                None
            }
        }
    }
}

impl From<OrbitError> for Error {
    fn from(error: OrbitError) -> Self {
        Self::Orbit(error)
    }
}
type Result<T> = std::result::Result<T, Error>;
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
    /// Dated J2000 or relative coordinates with a shared Earth publication.
    Eop { earth: &'a Earth<'a>, scale: Scale },
}
impl Orientation<'_> {
    /// Clock for anchors encoded with this rotation's coordinate origin.
    pub fn clock(&self) -> Clock {
        match self {
            Self::ConstantRotation { .. } => Clock::Local,
            Self::Eop { scale, .. } => Clock::J2000(*scale),
        }
    }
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
#[inline]
fn dot(a: V, b: V) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
#[inline]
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
    #[inline]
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
#[inline]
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
/// An orbit and a compatible station rotation, bound once per batch.
pub struct Access<'a, E> {
    orbit: &'a E,
    orientation: Orientation<'a>,
    domain: Domain,
}
impl<'a, E: Ephemeris> Access<'a, E> {
    pub fn new(orbit: &'a E, orientation: Orientation<'a>) -> Result<Self> {
        let domain = orbit.domain();
        let compatible = match (&orientation, domain.clock) {
            (Orientation::ConstantRotation { .. }, Clock::Local) => true,
            (Orientation::Eop { scale, .. }, Clock::J2000(s)) => *scale == s,
            (Orientation::Eop { scale, .. }, Clock::Relative { zero, scale: s }) => {
                *scale == s && valid_label(zero)
            }
            _ => false,
        };
        if !compatible || !matches!(domain.frame, Frame::Gcrf | Frame::Eme2000) {
            return Err(OrbitError::Mismatch.into());
        }
        Ok(Self {
            orbit,
            orientation,
            domain,
        })
    }
    #[inline]
    fn at(&self, at: Epoch) -> Result<(Instant, V)> {
        let p = self.orbit.position_at(at)?;
        let label = match self.domain.clock {
            Clock::Local => p
                .epoch
                .original(Clock::Local)?
                .or_else(|| instant(p.epoch.coordinate_s()).ok())
                .ok_or(Error::Resolution)?,
            clock => p.epoch.dated(clock)?,
        };
        Ok((label, p.position_km))
    }
    pub fn model(&self) -> Model {
        match self.orientation {
            Orientation::ConstantRotation { .. } => Model::ConstantRotation,
            Orientation::Eop { scale, .. } => Model::Eop(scale),
        }
    }
    #[inline]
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
            Orientation::Eop { earth, scale } => earth
                .resolve(orbital_orientation::Epoch {
                    label: e,
                    scale: *scale,
                })
                .and_then(|r| {
                    earth.table.factors(
                        r,
                        if self.domain.frame == Frame::Eme2000 {
                            Axes::Eme2000
                        } else {
                            Axes::Gcrf
                        },
                    )
                })
                .map_err(|error| Error::Orientation { time_s: t, error }),
        }
    }
    #[inline]
    fn fixed(&self, e: Instant, r: V) -> Result<V> {
        let (q, w) = self.factors(e)?;
        Ok(rotate(w, rotate(q, r)))
    }
    pub fn look(&self, site: Site, t: f64) -> Result<Look> {
        let (e, r) = self.at(Epoch::native(t)?)?;
        let (q, w) = self.factors(e)?;
        let fixed = rotate(w, rotate(q, r));
        let origin = rotate(transpose(q), rotate(transpose(w), site.origin));
        let d = sub(fixed, site.origin);
        Ok(Look {
            frame: self.domain.frame,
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
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};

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
            -3_040_909.470_698_336,
        ];
        for (km, expected) in site.origin.into_iter().zip(metres) {
            assert!((km * 1000. - expected).abs() < 1e-7);
        }
    }
}
