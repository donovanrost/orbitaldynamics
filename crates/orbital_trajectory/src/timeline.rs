use crate::ephemeris::{Ephemeris, Epoch};
mod source_ephemeris;
use super::{norm, scale, V};
pub use orbital_orientation::rotate;
use orbital_orientation::{Rotation as Matrix, Table};
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Stencil {
    MissingNext,
    InvalidWidth,
    OutsideInterval,
}

impl core::fmt::Display for Stencil {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::MissingNext => f.write_str("missing next sample"),
            Self::InvalidWidth => f.write_str("invalid stencil width"),
            Self::OutsideInterval => f.write_str("outside interpolation interval"),
        }
    }
}

impl core::error::Error for Stencil {}

#[derive(Clone, Copy)]
pub struct Reconstruction(Model);
#[derive(Clone, Copy)]
enum Model {
    Zonal(crate::Coast),
    Cubic,
}
impl Reconstruction {
    #[inline]
    pub fn zonal(coast: crate::Coast) -> Self {
        Self(Model::Zonal(coast))
    }
    pub fn cubic() -> Self {
        Self(Model::Cubic)
    }

    /// Reconstruct from a selected anchor. The caller checks the result's
    /// range and the forward-time precondition for a zonal coast.
    #[inline]
    pub fn position(
        self,
        a: OrbitSample,
        t: f64,
        next: impl FnOnce() -> Option<OrbitSample>,
    ) -> Result<V, Stencil> {
        self.reconstruct::<false>(a, t, next).map(|(r, _)| r)
    }

    #[inline(always)]
    fn reconstruct<const FULL: bool>(
        self,
        a: OrbitSample,
        t: f64,
        next: impl FnOnce() -> Option<OrbitSample>,
    ) -> Result<(V, Option<V>), Stencil> {
        let dt = t - a.utc_s;
        let r = a.position_km;
        let v = a.velocity_km_s;
        match self.0 {
            Model::Zonal(coast) if FULL => {
                let (p, w) = orbital_j2::state(r, v, dt, coast);
                Ok((p, Some(w)))
            }
            Model::Zonal(coast) => Ok((orbital_j2::position(r, v, dt, coast), None)),
            Model::Cubic if dt == 0. => Ok((r, FULL.then_some(v))),
            Model::Cubic => {
                let b = next().ok_or(Stencil::MissingNext)?;
                let h = b.utc_s - a.utc_s;
                if !h.is_finite() || h <= 0. {
                    return Err(Stencil::InvalidWidth);
                }
                if !(dt > 0. && dt <= h) {
                    return Err(Stencil::OutsideInterval);
                }
                let u = dt / h;
                let f = 1. - u;
                // Keep the three scalar evaluations together in position-only loops.
                #[inline]
                fn axis(a: &OrbitSample, b: &OrbitSample, u: f64, f: f64, h: f64, i: usize) -> f64 {
                    a.position_km[i]
                        + (b.position_km[i] - a.position_km[i]) * u * u * (3. - 2. * u)
                        + h * u * f * (f * a.velocity_km_s[i] - u * b.velocity_km_s[i])
                }
                let position = [
                    axis(&a, &b, u, f, h, 0),
                    axis(&a, &b, u, f, h, 1),
                    axis(&a, &b, u, f, h, 2),
                ];
                // Derivative in seconds, using this segment's projected width.
                let velocity = FULL.then(|| {
                    std::array::from_fn(|i| {
                        (b.position_km[i] - a.position_km[i]) * 6. * u * f / h
                            + f * (1. - 3. * u) * a.velocity_km_s[i]
                            + u * (3. * u - 2.) * b.velocity_km_s[i]
                    })
                });
                Ok((position, velocity))
            }
        }
    }
}

mod samples;
pub use samples::*;

/// Ground observation at one J2000 UTC coordinate. No velocity is needed.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct GroundReport {
    pub inertial_km: V,
    pub fixed_km: V,
    pub fixed_sun_unit: V,
    pub time_s: f64,
    pub inertial_to_fixed: Matrix,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SourceError {
    MissingDays,
    InvalidGap,
}

impl core::fmt::Display for SourceError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::MissingDays => f.write_str("missing orientation days"),
            Self::InvalidGap => f.write_str("invalid source gap"),
        }
    }
}

impl core::error::Error for SourceError {}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AnchorError {
    OutsideTable(usize),
    InvalidRow(usize),
    Gap(usize),
}

impl core::fmt::Display for AnchorError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::OutsideTable(i) => write!(f, "anchor {i} outside table"),
            Self::InvalidRow(i) => write!(f, "invalid anchor row {i}"),
            Self::Gap(i) => write!(f, "gap at anchor {i}"),
        }
    }
}

impl core::error::Error for AnchorError {}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum SunError {
    InvalidEpoch,
    OutsideSpan(f64),
    InvalidRow { utc_s: f64, index: usize },
    NumericalRange(f64),
}

impl core::fmt::Display for SunError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidEpoch => f.write_str("invalid solar epoch"),
            Self::OutsideSpan(t) => write!(f, "outside solar span at {t} s UTC"),
            Self::InvalidRow { utc_s, index } => {
                write!(f, "invalid solar row {index} at {utc_s} s UTC")
            }
            Self::NumericalRange(t) => write!(f, "solar arithmetic out of range at {t} s UTC"),
        }
    }
}

impl core::error::Error for SunError {}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum ReportError {
    Orbit(crate::ephemeris::OrbitError),
    Orientation(orbital_orientation::OrientationError),
    Sun(SunError),
    NumericalRange,
}

impl core::fmt::Display for ReportError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Orbit(_) => f.write_str("orbit query failed"),
            Self::Orientation(_) => f.write_str("orientation query failed"),
            Self::Sun(_) => f.write_str("solar query failed"),
            Self::NumericalRange => f.write_str("report arithmetic out of range"),
        }
    }
}

impl core::error::Error for ReportError {
    fn source(&self) -> Option<&(dyn core::error::Error + 'static)> {
        match self {
            Self::Orbit(cause) => Some(cause),
            Self::Orientation(cause) => Some(cause),
            Self::Sun(cause) => Some(cause),
            Self::NumericalRange => None,
        }
    }
}

pub struct Source<'a> {
    table: Table<'a>,
    sun: Samples<'a, SunSample>,
    anchors: Samples<'a, OrbitSample>,
    step: f64,
    model: Reconstruction,
}
impl<'a> Source<'a> {
    /// Bind a daily orientation table and two independently ordered series.
    /// Only the selected anchor interval is checked against max_gap_s.
    #[inline]
    pub fn new(
        table: Table<'a>,
        sun: Samples<'a, SunSample>,
        anchors: Samples<'a, OrbitSample>,
        max_gap_s: f64,
        model: Reconstruction,
    ) -> Result<Self, SourceError> {
        if !table.has_days() {
            return Err(SourceError::MissingDays);
        }
        if !max_gap_s.is_finite() || max_gap_s <= 0. {
            return Err(SourceError::InvalidGap);
        }
        Ok(Self {
            table,
            sun,
            anchors,
            step: max_gap_s,
            model,
        })
    }
    #[inline]
    pub fn anchor_count(&self) -> usize {
        self.anchors.count()
    }
    pub fn anchor(&self, i: usize) -> Result<OrbitSample, AnchorError> {
        if i >= self.anchor_count() {
            return Err(AnchorError::OutsideTable(i));
        }
        let row = self.anchors.row(i).ok_or(AnchorError::InvalidRow(i))?;
        self.valid_gap(i, row.utc_s)
            .then_some(row)
            .ok_or(AnchorError::Gap(i))
    }
    #[inline]
    fn valid_gap(&self, i: usize, start: f64) -> bool {
        if i + 1 == self.anchor_count() {
            return true;
        }
        let gap = self.anchors.time(i + 1) - start;
        gap > 0. && gap <= self.step
    }
}
impl Source<'_> {
    #[inline]
    pub fn first(&self) -> f64 {
        self.anchors.time(0)
    }
    #[inline]
    pub fn last(&self) -> f64 {
        self.anchors.time(self.anchor_count() - 1)
    }
    #[inline]
    pub fn sun_position(&self, t: f64) -> Result<V, SunError> {
        if !t.is_finite() {
            return Err(SunError::InvalidEpoch);
        }
        let i = self.sun.preceding(t).ok_or(SunError::OutsideSpan(t))?;
        let sample = |index| {
            self.sun
                .row(index)
                .ok_or(SunError::InvalidRow { utc_s: t, index })
        };
        let a = sample(i)?;
        if t == a.utc_s {
            return Ok(a.position_km);
        }
        let b = sample(i + 1)?;
        let f = (t - a.utc_s) / (b.utc_s - a.utc_s);
        let p = std::array::from_fn(|k| a.position_km[k] * (1. - f) + b.position_km[k] * f);
        finite(p).then_some(p).ok_or(SunError::NumericalRange(t))
    }
    #[inline]
    pub fn sun_at(&self, t: f64) -> Result<V, SunError> {
        let v = self.sun_position(t)?;
        let unit = scale(v, 1. / norm(v));
        let result = scale(unit, 1. / norm(unit));
        finite(result)
            .then_some(result)
            .ok_or(SunError::NumericalRange(t))
    }
    #[inline]
    pub fn orientation(&self, t: f64) -> Result<Matrix, orbital_orientation::OrientationError> {
        self.table.orientation(t)
    }
    /// Inertial position and the corresponding fixed-frame observation.
    #[inline]
    pub fn ground_report(&self, t: f64) -> Result<GroundReport, ReportError> {
        let r = Epoch::native(t)
            .and_then(|at| self.position_at(at))
            .map_err(ReportError::Orbit)?
            .position_km;
        let m = self.orientation(t).map_err(ReportError::Orientation)?;
        let sun = self.sun_at(t).map_err(ReportError::Sun)?;
        let fixed_km = rotate(m, r);
        let fixed_sun_unit = rotate(m, sun);
        // Epoch::native and Table::matrix have checked the time and all
        // nine matrix entries. Only the two rotated vectors are new.
        (finite(fixed_km) & finite(fixed_sun_unit))
            .then_some(GroundReport {
                inertial_km: r,
                fixed_km,
                fixed_sun_unit,
                time_s: t,
                inertial_to_fixed: m,
            })
            .ok_or(ReportError::NumericalRange)
    }
}

#[inline]
fn finite([x, y, z]: V) -> bool {
    x.is_finite() & y.is_finite() & z.is_finite()
}
