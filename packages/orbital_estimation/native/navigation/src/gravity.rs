//! Experimental static field for short host arcs. The caller owns the
//! immutable coefficient table and supplies the rotation at scenario zero.
use super::*;
use core::array::from_fn;
type V = [f64; 3];
type Axes = [V; 3];

#[derive(Clone, Copy, Default)]
pub struct Term {
    a: f64,
    b: f64,
    c: f64,
    s: f64,
}

pub struct Field<'a> {
    table: &'a [Term],
    degree: usize,
    mu: f64,
    radius: f64,
    origin: i64,
    axes: Axes,
}

fn dot(a: V, b: V) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

impl<'a> Field<'a> {
    /// Fully normalized C,S pairs in triangular degree order, starting
    /// with C00 = 1. Storage is packed by order and may be larger than needed.
    /// Supply GM in km³/s², radius in km and the J2000-to-body rotation
    /// at the origin in GPS nanoseconds. The tested horizon is 1800 s.
    #[allow(clippy::too_many_arguments)]
    pub fn prepare<S: Sqrt>(
        degree: usize,
        order: usize,
        mu: f64,
        radius: f64,
        origin: i64,
        axes: Axes,
        pairs: &[[f64; 2]],
        storage: &'a mut [Term],
    ) -> Option<Self> {
        if !(2..=20).contains(&degree)
            || order > degree
            || pairs.first() != Some(&[1., 0.])
            || !(mu > 0. && radius > 0. && mu.is_finite() && radius.is_finite())
        {
            return None;
        }
        for (i, row) in axes.iter().enumerate() {
            for (j, col) in axes.iter().enumerate() {
                let d = dot(*row, *col) - f64::from(i == j);
                if !d.is_finite() || d.abs() > 1e-10 {
                    return None;
                }
            }
        }
        // Orthonormal reflections have the wrong sense of rotation.
        let [[a, b, c], [d, e, f], z] = axes;
        if dot([b * f - c * e, c * d - a * f, a * e - b * d], z) < 0. {
            return None;
        }
        let count = (order + 1) * (2 * degree + 2 - order) / 2;
        let table = storage.get_mut(..count)?;
        let mut terms = table.iter_mut();
        for m in 0..=order {
            for n in m..=degree {
                let [c, s] = *pairs.get(n * (n + 1) / 2 + m)?;
                if !(c.is_finite() && s.is_finite()) {
                    return None;
                }
                let (x, y) = (n as f64, m as f64);
                let (a, b) = if n == m {
                    (
                        if n == 0 {
                            1.
                        } else if n == 1 {
                            S::sqrt(3.)
                        } else {
                            S::sqrt(1. + 0.5 / x)
                        },
                        0.,
                    )
                } else {
                    let d = (2. * x + 1.) / (x * x - y * y);
                    (
                        S::sqrt(d * (2. * x - 1.)),
                        S::sqrt(d * ((x - 1.) * (x - 1.) - y * y) / (2. * x - 3.)),
                    )
                };
                *terms.next()? = Term { a, b, c, s };
            }
        }
        Some(Self {
            table,
            degree,
            mu,
            radius,
            origin,
            axes,
        })
    }
    pub fn bytes(&self) -> usize {
        size_of::<Self>() + core::mem::size_of_val(self.table)
    }

    /// R3 of elapsed Earth rotation. Taylor remainder below 2e-16
    /// over the 30 minute study plus its last interpolation interval.
    pub fn rotation(&self, t: f64) -> Axes {
        let x = t * 7.29211514670698e-5;
        let q = x * x;
        let c =
            1. + q * (-0.5 + q * (1. / 24. + q * (-1. / 720. + q * (1. / 40320. - q / 3628800.))));
        let s = x
            * (1.
                + q * (-1. / 6.
                    + q * (1. / 120. + q * (-1. / 5040. + q * (1. / 362880. - q / 39916800.)))));
        let [a, b, z] = self.axes;
        [
            from_fn(|i| c * a[i] + s * b[i]),
            from_fn(|i| c * b[i] - s * a[i]),
            z,
        ]
    }

    /// Gradient of the positive potential. Separate the complex longitude
    /// power (x+iy)^m from the normalized Legendre recurrence so there is
    /// no division by distance to the pole. Differentiate in Cartesian
    /// direction cosines and project the gradient onto the tangent plane.
    pub fn acceleration<S: Sqrt>(&self, r: V, axes: Axes) -> V {
        let inv = 1. / S::sqrt(dot(r, r));
        let u = axes.map(|e| dot(e, r) * inv);
        let [x, y, z] = u;
        let q = self.radius * inv;
        let (mut re, mut im) = (1., 0.);
        let (mut gx, mut gy, mut gz, mut radial) = (0., 0., 0., 0.);
        let mut terms = self.table.iter();
        for m in 0..=self.degree {
            let Some(first) = terms.next() else { break };
            let (old_re, old_im) = (re, im);
            let mut power = 0.;
            if m > 0 {
                let d = first.a * q;
                power = m as f64 * d;
                (re, im) = (d * (x * re - y * im), d * (x * im + y * re));
            }
            let (mut p, mut prior, mut dp, mut prev_d) = (1., 0., 0., 0.);
            let (mut real, mut imag) = (first.c, first.s);
            radial -= (m + 1) as f64 * (re * real + im * imag);
            for (i, t) in terms.by_ref().take(self.degree - m).enumerate() {
                let a = q * t.a;
                let b = q * q * t.b;
                (dp, prev_d) = (a * (p + z * dp) - b * prev_d, dp);
                (p, prior) = (a * z * p - b * prior, p);
                let h = t.c * re + t.s * im;
                radial -= (i + m + 2) as f64 * p * h;
                gz += dp * h;
                real += p * t.c;
                imag += p * t.s;
            }
            gx += power * (old_re * real + old_im * imag);
            gy += power * (old_re * imag - old_im * real);
        }
        let g = [gx, gy, gz];
        let along = radial - dot(u, g);
        let a: V = from_fn(|i| self.mu * inv * inv * (g[i] + along * u[i]));
        from_fn(|i| dot(a, [axes[0][i], axes[1][i], axes[2][i]]))
    }
}

/// A caller-supplied field and the current minute's correction. Default
/// selects the inertial J₂ control in the paired research harness.
#[derive(Clone, Copy, Default)]
pub struct Cache<'a> {
    field: Option<&'a Field<'a>>,
    coefficients: [V; 3],
}

impl<'a> Cache<'a> {
    pub fn is_baseline(&self) -> bool {
        self.field.is_none()
    }

    pub fn new(field: &'a Field<'a>) -> Self {
        Self {
            field: Some(field),
            ..Self::default()
        }
    }
}

impl Perturbation for Cache<'_> {
    fn elapsed(&self, tag: i64) -> Option<i64> {
        let Some(f) = self.field else { return Some(0) };
        tag.checked_sub(f.origin)
            .filter(|t| (0..=30 * MINUTE).contains(t))
    }
    fn refresh<S: Sqrt>(&mut self, p: &Prior) -> bool {
        let Some(field) = self.field else { return true };
        let Some(t) = self.elapsed(p.tag) else {
            return false;
        };
        let base = Navigator::<S>::gnss_minute();
        let delta = |n: i64| -> Option<V> {
            let time = t as f64 / 1e9 + 30. * n as f64;
            let k = base
                .profile
                .query::<S>(p.state, (n * MINUTE / 2) as u64, base.tag(), &())
                .ok()?;
            let a = field.acceleration::<S>(k.r, field.rotation(time));
            Some(from_fn(|i| a[i] - k.a[i]))
        };
        let (Some(a), Some(b), Some(c)) = (delta(0), delta(1), delta(2)) else {
            return false;
        };
        // The second forward difference is 2 × (30 s)² times
        // the quadratic coefficient. Store ordinary powers of seconds.
        let d: V = from_fn(|i| ((c[i] - b[i]) - (b[i] - a[i])) / 1800.);
        self.coefficients = [a, from_fn(|i| (b[i] - a[i]) / 30. - 30. * d[i]), d];
        self.coefficients.iter().flatten().all(|x| x.is_finite())
    }
    #[inline(always)]
    fn add(&self, t: f64, a: V) -> V {
        let [x, y, z] = self.coefficients;
        from_fn(|i| a[i] + (x[i] + t * (y[i] + t * z[i])))
    }
    fn jerk(&self, t: f64, j: V) -> V {
        let [_, y, z] = self.coefficients;
        from_fn(|i| j[i] + (y[i] + 2. * t * z[i]))
    }
}
