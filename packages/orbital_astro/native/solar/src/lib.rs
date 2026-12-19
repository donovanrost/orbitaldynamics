//! Inertial geometry shared by finite-Sun contact search and power replay.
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
fn preceding<const N: usize>(table: &[[f64; N]], t: f64) -> Option<usize> {
    if t > table.last()?[0] {
        return None;
    }
    table.partition_point(|r| r[0] <= t).checked_sub(1)
}
pub fn sun_position(sun: &[[f64; 4]], t: f64) -> Option<V> {
    let i = preceding(sun, t)?;
    let a = sun[i];
    let v = if t == a[0] {
        [a[1], a[2], a[3]]
    } else {
        let b = sun.get(i + 1)?;
        let f = (t - a[0]) / (b[0] - a[0]);
        std::array::from_fn(|k| a[k + 1] * (1. - f) + b[k + 1] * f)
    };
    Some(v)
}
pub fn position(anchors: &[[f64; 7]], gravity: (f64, f64), t: f64) -> Option<V> {
    let a = anchors[preceding(anchors, t)?];
    Some(orbital_j2::position(
        [a[1], a[2], a[3]],
        [a[4], a[5], a[6]],
        t - a[0],
        gravity.0,
        gravity.1,
    ))
}
pub struct Geometry {
    pub ray: V,
    pub range: f64,
    body: V,
    a: f64,
    b: f64,
    d: f64,
}
pub fn geometry(r: V, sun: V, (rs, rb): (f64, f64)) -> Option<Geometry> {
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
pub fn margins(r: V, sun: V, radii: (f64, f64)) -> Option<V> {
    let Geometry { a, b, d, .. } = geometry(r, sun, radii)?;
    let product = ((1. - a * a) * (1. - b * b)).sqrt();
    let inner = product + a * b - d;
    let delta = a.asin() - b.asin();
    Some([product - a * b - d, delta.max(inner), (-delta).max(inner)])
}

impl Geometry {
    /// Shadow.visible_fraction uses angular circles with a uniform solar disk.
    pub fn visible(&self) -> f64 {
        let [x, y, z] = self.ray;
        let [u, v, w] = self.body;
        let d = norm([y * w - z * v, z * u - x * w, x * v - y * u]).atan2(self.d);
        let (a, b) = (self.a.asin(), self.b.asin());
        if d >= a + b {
            return 1.;
        }
        if d <= b - a {
            return 0.;
        }
        if d <= a - b {
            return 1. - b * b / (a * a);
        }
        let h = ((a + b - d) * (d + a - b) * (d - a + b) * (d + a + b))
            .max(0.)
            .sqrt()
            / (2. * d);
        let x = ((d - b) * (d + b) + a * a) / (2. * d);
        let y = ((d - a) * (d + a) + b * b) / (2. * d);
        let masked =
            (segment(h.atan2(x)) + b / a * (b / a) * segment(h.atan2(y))) / std::f64::consts::PI;
        (1. - masked).clamp(0., 1.)
    }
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
        let fraction = |r| geometry(r, sun, (5., 1.)).unwrap().visible();
        assert_eq!(fraction([5., 0., 0.]), 1.);
        assert_eq!(fraction([-5., 0., 0.]), 0.);
        assert!((0. ..1.).contains(&fraction([-5., 1., 0.])));
        assert!(geometry([1., 0., 0.], sun, (5., 1.)).is_none());
        assert!(geometry([50., 0., 0.], sun, (5., 1.)).is_none());
    }
}
