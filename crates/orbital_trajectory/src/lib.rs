//! Inertial geometry shared by finite-Sun contact search and power replay.
//!
//! Use [foreground] with [DiskRadii] in place of the former geometry
//! function. Callers decide whether [Depth::Behind] means full sunlight
//! or an unsupported configuration. [contacts] requires foreground geometry.
pub use orbital_j2::{Coast, Zonal};
pub type V = [f64; 3];
pub fn dot(a: V, b: V) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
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
mod timeline;
pub use timeline::{
    rotate, AnchorError, GroundReport, OrbitSample, Reconstruction, ReportError, Sample,
    SampleError, Samples, Source, SourceError, Stencil, SunError, SunSample,
};
pub mod contacts;
mod disk_radii;
pub mod ephemeris;
pub mod force_shadow;
pub mod reference_arc;
pub use disk_radii::DiskRadii;

pub struct Geometry {
    pub ray: V,
    pub range: f64,
    body: V,
    a: f64,
    b: f64,
    d: f64,
}
#[inline]
fn geometry(
    r: V,
    sun: V,
    DiskRadii {
        source_km: rs,
        occulter_km: rb,
    }: DiskRadii,
) -> Option<Geometry> {
    let l = sub(sun, r);
    let c = sub([0.; 3], r);
    let dl = norm(l);
    let dc = norm(c);
    if !(dl.is_finite()
        && dc.is_finite()
        && dl > rs
        && dc > rb
        && norm(sun) > rs + rb
        && dc + rb < dl - rs)
    {
        return None;
    }
    let d = dot(scale(l, 1. / dl), scale(c, 1. / dc)).clamp(-1., 1.);
    let (a, b) = (rs / dl, rb / dc);
    Some(Geometry {
        ray: scale(l, 1. / dl),
        range: dl,
        body: scale(c, 1. / dc),
        a,
        b,
        d,
    })
}
/// Signed external, total and annular contact margins in that order.
#[inline]
pub fn margins(r: V, sun: V, radii: DiskRadii) -> Result<V, Depth> {
    let Geometry { a, b, d, .. } = foreground(r, sun, radii)?;
    let product = ((1. - a * a) * (1. - b * b)).sqrt();
    let inner = product + a * b - d;
    let delta = a.asin() - b.asin();
    Ok([product - a * b - d, delta.max(inner), (-delta).max(inner)])
}

/// Apparent disk classification, including cases where the area rounds to zero or one.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Regime {
    None,
    Umbra,
    Antumbra,
    Penumbra,
}

/// Depth cases excluded from the foreground-only contact kernel.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Depth {
    Behind,
    Unresolved,
    Inside,
    Overlap,
    Invalid,
}

impl core::fmt::Display for Depth {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Behind => f.write_str("occulter behind source"),
            Self::Unresolved => f.write_str("unresolved depth order"),
            Self::Inside => f.write_str("observer inside a body"),
            Self::Overlap => f.write_str("overlapping bodies"),
            Self::Invalid => f.write_str("invalid disk geometry"),
        }
    }
}

impl core::error::Error for Depth {}

/// Body-centred spacecraft and source positions in km, with positive disk radii.
/// The caller can treat a body wholly behind the source as unobscured.
#[inline]
pub fn foreground(r: V, sun: V, radii: DiskRadii) -> Result<Geometry, Depth> {
    let DiskRadii {
        source_km: rs,
        occulter_km: rb,
    } = radii;
    if !(rs > 0. && rb > 0. && rs.is_finite() && rb.is_finite()) {
        return Err(Depth::Invalid);
    }
    geometry(r, sun, radii).ok_or_else(|| {
        let dl = norm(sub(sun, r));
        let dc = norm(r);
        if !dl.is_finite() || !dc.is_finite() {
            Depth::Invalid
        } else if dl <= rs || dc <= rb {
            Depth::Inside
        } else if norm(sun) <= rs + rb {
            Depth::Overlap
        } else if dc - rb > dl + rs {
            Depth::Behind
        } else {
            Depth::Unresolved
        }
    })
}

impl Geometry {
    /// Shadow.visible_fraction uses angular circles with a uniform solar disk.
    pub fn visible(&self) -> f64 {
        self.lighting().0
    }

    /// Uniform visible area fraction and exact angular regime.
    pub fn lighting(&self) -> (f64, Regime) {
        let [x, y, z] = self.ray;
        let [u, v, w] = self.body;
        let d = norm([y * w - z * v, z * u - x * w, x * v - y * u]).atan2(self.d);
        let (a, b) = (self.a.asin(), self.b.asin());
        if d >= a + b {
            return (1., Regime::None);
        }
        if d <= b - a {
            return (0., Regime::Umbra);
        }
        if d <= a - b {
            return (1. - b * b / (a * a), Regime::Antumbra);
        }
        (lens(a, b, d).0, Regime::Penumbra)
    }
}

fn lens(a: f64, b: f64, d: f64) -> (f64, [f64; 2], f64) {
    let h = ((a + b - d) * (d + a - b) * (d - a + b) * (d + a + b))
        .max(0.)
        .sqrt()
        / (2. * d);
    let x = ((d - b) * (d + b) + a * a) / (2. * d);
    let y = ((d - a) * (d + a) + b * b) / (2. * d);
    let angles = [h.atan2(x), h.atan2(y)];
    let masked = (segment(angles[0]) + b / a * (b / a) * segment(angles[1])) / std::f64::consts::PI;
    ((1. - masked).clamp(0., 1.), angles, h)
}
fn segment(t: f64) -> f64 {
    if t < 0.01 {
        t * t * t * (2. / 3. - t * t * (2. / 15. - t * t * 4. / 315.))
    } else {
        t - t.sin() * std::hint::black_box(t).cos()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn disks_and_depth() {
        let sun = [100., 0., 0.];
        let radii = DiskRadii {
            source_km: 5.,
            occulter_km: 1.,
        };
        let fraction = |r| foreground(r, sun, radii).unwrap().visible();
        assert_eq!(fraction([5., 0., 0.]), 1.);
        assert_eq!(fraction([-5., 0., 0.]), 0.);
        assert!((0. ..1.).contains(&fraction([-5., 1., 0.])));
        assert!(matches!(
            foreground([1., 0., 0.], sun, radii),
            Err(Depth::Inside)
        ));
        assert!(matches!(
            foreground([50., 0., 0.], sun, radii),
            Err(Depth::Unresolved)
        ));
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<contacts::ContactError>();
    check::<ephemeris::TimeError>();
    check::<ephemeris::OrbitError>();
    check::<Depth>();
    check::<reference_arc::ArcError>();
    check::<SampleError>();
    check::<Stencil>();
    check::<SourceError>();
    check::<AnchorError>();
    check::<SunError>();
    check::<ReportError>();
};
