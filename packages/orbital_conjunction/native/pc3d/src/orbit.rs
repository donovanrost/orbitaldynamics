// Equinoctial coordinates [mean motion, e_f, e_g, chi, psi, mean longitude].
// Differentiate the generalized Kepler equation implicitly. The last column
// is the time derivative divided by mean motion.
use nalgebra::{Matrix3, Matrix6, Vector3, Vector6};
pub type V = Vector3<f64>;
pub type X = Vector6<f64>;
pub type M = Matrix3<f64>;
pub type P = Matrix6<f64>;
pub const MU: f64 = 398600.4418;

pub fn pos(x: &X) -> V {
    x.fixed_rows::<3>(0).into_owned()
}
pub fn vel(x: &X) -> V {
    x.fixed_rows::<3>(3).into_owned()
}
pub fn state(r: V, v: V) -> X {
    X::new(r.x, r.y, r.z, v.x, v.y, v.z)
}
fn normal(x: &X) -> V {
    pos(x).cross(&vel(x)).normalize()
}
pub fn retro(x: &X) -> bool {
    1. + normal(x).z < 1e-6
}

fn basis(h: f64, k: f64) -> (V, V) {
    let d = 1. + h * h + k * k;
    (
        V::new(1. - h * h + k * k, 2. * h * k, -2. * h) / d,
        V::new(2. * h * k, 1. + h * h - k * k, 2. * k) / d,
    )
}

pub fn elements(x: &X) -> Option<X> {
    let r = pos(x);
    let v = vel(x);
    let w = normal(x);
    let h = w.x / (1. + w.z);
    let k = -w.y / (1. + w.z);
    let (u, b) = basis(h, k);
    let inv_a = 2. / r.norm() - v.norm_squared() / MU;
    let n = (MU * inv_a.powi(3)).sqrt();
    let e = v.cross(&r.cross(&v)) / MU - r.normalize();
    let f = e.dot(&u);
    let g = e.dot(&b);
    let q = (1. - f * f - g * g).sqrt();
    // Invert the in-plane eccentric-longitude ellipse map.
    let a = r.dot(&u) * inv_a + f;
    let d = r.dot(&b) * inv_a + g;
    let l = (g * a - f * d) / (q * (1. + q));
    let c = a + g * l;
    let s = d - f * l;
    let mean = s.atan2(c) - f * s + g * c;
    (mean.is_finite() && n > 0.).then(|| X::new(n, f, g, h, k, mean))
}

pub fn at(e: &X, t: f64) -> Option<(X, P)> {
    let [n, f, g, h, k, m]: [f64; 6] = (*e).into();
    let a = (MU / (n * n)).cbrt();
    let mean = (m + n * t) % std::f64::consts::TAU;
    let mut angle = mean;
    let mut bounds = (mean - 1., mean + 1.);
    for _ in 0..50 {
        let (s, c) = angle.sin_cos();
        let residual = angle - f * s + g * c - mean;
        let d = 1. - f * c - g * s;
        if residual.abs() <= 2e-15 {
            let (u, v) = basis(h, k);
            let q = (1. - f * f - g * g).sqrt();
            let b = 1. / (1. + q);
            let l = b * (f * s - g * c);
            let z = b * (f * c + g * s);
            let r = a * ((c + g * l - f) * u + (s - f * l - g) * v);
            let speed = a * n / d;
            let w = speed * ((-s + g * z) * u + (c - f * z) * v);
            let dl = state(w / n, -MU / (n * r.norm().powi(3)) * r);
            let mut j = P::zeros();
            j.set_column(0, &(state((-2. / (3. * n)) * r, w / (3. * n)) + dl * t));
            j.set_column(5, &dl);
            for (i, df, dg) in [(1, 1., 0.), (2, 0., 1.)] {
                let db = b * (f * df + g * dg) / q;
                let dl_fixed = l * db + b * (df * s - dg * c);
                let dz = z * db + b * (df * c + dg * s);
                let dr = a * ((dg * l + g * dl_fixed - df) * u - (df * l + f * dl_fixed + dg) * v);
                let dv = speed * ((dg * z + g * dz) * u - (df * z + f * dz) * v)
                    + w * ((df * c + dg * s) / d);
                j.set_column(i, &(state(dr, dv) + dl * (df * s - dg * c)));
            }
            let den = 1. + h * h + k * k;
            for (i, du, dv, dd) in [
                (3, V::new(-h, k, -1.), V::new(k, h, 0.), h),
                (4, V::new(k, h, 0.), V::new(h, -k, 1.), k),
            ] {
                let rotate = |x: V| (du * u.dot(&x) + dv * v.dot(&x) - dd * x) * (2. / den);
                j.set_column(i, &state(rotate(r), rotate(w)));
            }
            return Some((state(r, w), j));
        }
        if residual > 0. {
            bounds.1 = angle
        } else {
            bounds.0 = angle
        }
        let next = angle - residual / d;
        angle = if next > bounds.0 && next < bounds.1 {
            next
        } else {
            (bounds.0 + bounds.1) * 0.5
        };
    }
    None
}

pub struct Orbit {
    pub mean: X,
    pub root: P,
}
impl Orbit {
    pub fn new(x: X, root: P) -> Option<Self> {
        let mean = elements(&x)?;
        let (_, j) = at(&mean, 0.)?;
        Some(Self {
            mean,
            root: j.lu().solve(&root)?,
        })
    }
    pub fn period(&self) -> f64 {
        std::f64::consts::TAU / self.mean[0]
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn round_trip_and_variations() {
        for e in [
            X::new(0.001, 0., 0., 0., 0., 0.),
            X::new(0.0008, -0.25, 0.4, 1.2, -0.7, 2.),
        ] {
            let (x, _) = at(&e, 0.).unwrap();
            assert!((elements(&x).unwrap() - e).norm() < 1e-12);
            let (_, j) = at(&e, 700.).unwrap();
            for i in 0..6 {
                let mut de = X::zeros();
                de[i] = if i == 0 { 1e-10 } else { 1e-6 };
                let dx = at(&(e + de), 700.).unwrap().0 - at(&(e - de), 700.).unwrap().0;
                assert!((dx - 2. * j * de).norm() < 1e-8);
            }
        }
    }
}
