use crate::ephemeris::{Ephemeris, Epoch};
mod source_ephemeris;
use super::{norm, scale, V};
pub use orbital_orientation::rotate;
use orbital_orientation::{Rotation as Matrix, Table};
#[derive(Clone, Copy)]
pub struct Reconstruction(Model);
#[derive(Clone, Copy)]
enum Model {
    Zonal(f64, f64),
    Cubic,
}
impl Reconstruction {
    #[inline]
    pub fn zonal(mu: f64, zonal: f64) -> Option<Self> {
        (mu.is_finite() && mu > 0. && zonal.is_finite()).then_some(Self(Model::Zonal(mu, zonal)))
    }
    pub fn cubic() -> Self {
        Self(Model::Cubic)
    }

    #[inline]
    pub fn position(
        self,
        a: [f64; 7],
        t: f64,
        next: impl FnOnce() -> Option<[f64; 7]>,
    ) -> Option<V> {
        self.reconstruct::<false>(a.into(), t, || next().map(Into::into))
            .map(|(r, _)| r)
    }

    #[inline(always)]
    fn reconstruct<const FULL: bool>(
        self,
        a: OrbitSample,
        t: f64,
        next: impl FnOnce() -> Option<OrbitSample>,
    ) -> Option<(V, Option<V>)> {
        let dt = t - a.utc_s;
        let r = a.position_km;
        let v = a.velocity_km_s;
        match self.0 {
            Model::Zonal(mu, zonal) if FULL => {
                let (p, w) = orbital_j2::state(r, v, dt, mu, zonal);
                Some((p, Some(w)))
            }
            Model::Zonal(mu, zonal) => Some((orbital_j2::position(r, v, dt, mu, zonal), None)),
            Model::Cubic if dt == 0. => Some((r, FULL.then_some(v))),
            Model::Cubic => {
                let b = next()?;
                let h = b.utc_s - a.utc_s;
                if !(dt > 0. && dt <= h && h.is_finite()) {
                    return None;
                }
                let u = dt / h;
                let f = 1. - u;
                // Keep the three scalar evaluations together in position-only loops.
                #[inline(always)]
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
                Some((position, velocity))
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
    ) -> Option<Self> {
        if !table.has_days() || !max_gap_s.is_finite() || max_gap_s <= 0. {
            return None;
        }
        Some(Self {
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
    pub fn anchor(&self, i: usize) -> Option<OrbitSample> {
        let row = self.anchors.row(i)?;
        self.valid_gap(i, row.utc_s).then_some(row)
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
    pub fn sun_position(&self, t: f64) -> Option<V> {
        let i = self.sun.preceding(t)?;
        let a = self.sun.row(i)?;
        if t == a.utc_s {
            return Some(a.position_km);
        }
        let b = self.sun.row(i + 1)?;
        let f = (t - a.utc_s) / (b.utc_s - a.utc_s);
        Some(std::array::from_fn(|k| {
            a.position_km[k] * (1. - f) + b.position_km[k] * f
        }))
    }
    #[inline]
    pub fn sun_at(&self, t: f64) -> Option<V> {
        let v = self.sun_position(t)?;
        let unit = scale(v, 1. / norm(v));
        Some(scale(unit, 1. / norm(unit)))
    }
    pub fn orientation(&self, t: f64) -> Option<Matrix> {
        self.table.orientation(t)
    }
    /// Inertial position and the corresponding fixed-frame observation.
    #[inline]
    pub fn ground_report(&self, t: f64) -> Option<GroundReport> {
        let r = self.position_at(Epoch::native(t).ok()?).ok()?.position_km;
        let m = self.orientation(t)?;
        let sun = self.sun_at(t)?;
        let fixed_km = rotate(m, r);
        let fixed_sun_unit = rotate(m, sun);
        // Epoch::native and Table::matrix have checked the time and all
        // nine matrix entries. Only the two rotated vectors are new.
        (finite(fixed_km) & finite(fixed_sun_unit)).then_some(GroundReport {
            inertial_km: r,
            fixed_km,
            fixed_sun_unit,
            time_s: t,
            inertial_to_fixed: m,
        })
    }
}

#[inline(always)]
fn finite([x, y, z]: V) -> bool {
    x.is_finite() & y.is_finite() & z.is_finite()
}
