// Full-sphere quadrature graded towards both the density lobe and the
// grazing curve. Latitude, unlike its sine, is regular at the two poles.
use super::*;
use std::f64::consts::FRAC_PI_2;

pub(super) struct Local {
    axis: V,
    x: V,
    y: V,
    warp: f64,
    speed: f64,
    split: Split,
}

enum Split {
    Transverse(f64),
    Cone,
    Pole,
}

impl Local {
    pub(super) fn new(s: &Sphere, speed: f64, gradient: V) -> Option<Self> {
        let (axis, split) = if s.linear_v == V::zeros() {
            if s.beta == M::zeros() {
                // With no shift there is no kink. Grade from the density pole.
                (gradient.try_normalize(0.).unwrap_or_else(V::z), Split::Pole)
            } else {
                // The odd-sign eigenvector is the axis of the zero-mean cone.
                let eig =
                    ((s.beta + s.beta.transpose()) * 0.5).try_symmetric_eigen(f64::EPSILON, 32)?;
                let values = eig.eigenvalues;
                let positive = values.iter().filter(|&&l| l > 0.).count();
                if !(1..=2).contains(&positive) || values.iter().any(|&l| l == 0.) {
                    return None;
                }
                let j = values.iter().position(|&l| (l > 0.) == (positive == 1))?;
                (eig.eigenvectors.column(j).into_owned(), Split::Cone)
            }
        } else {
            if !speed.is_finite() || speed < 1e-12 {
                return None;
            }
            let ratio = s.radius * s.beta.norm() / speed;
            // Every root lies in |sin(latitude)| <= ratio. In that strip,
            // dm/dlatitude >= speed * (sqrt(1-ratio²) - 2 ratio).
            if !(0. ..1. / 5_f64.sqrt()).contains(&ratio) {
                return None;
            }
            (s.linear_v / speed, Split::Transverse(ratio))
        };
        let projected = gradient - axis * axis.dot(&gradient);
        let (x, warp) = if projected.norm() > 1. {
            (projected.normalize(), (projected.norm() / 40.).min(0.5))
        } else {
            (perpendicular(axis), 0.)
        };
        Some(Self {
            axis,
            x,
            y: axis.cross(&x),
            warp,
            speed,
            split,
        })
    }

    fn root(&self, shift: &Quadratic) -> f64 {
        match self.split {
            Split::Pole => FRAC_PI_2,
            // No cross term in the cone frame. Use the northern hemisphere
            // and evaluate its antipodes with the same conditional speed.
            Split::Cone => (-shift.xx / shift.zz).sqrt().atan(),
            Split::Transverse(bound) => {
                let mut z: f64 = 0.;
                let (mut lo, mut hi) = (-bound, bound);
                // Restrict Newton to the sign bracket. After the fast
                // iterations, bisection alone guarantees a bounded finish.
                for step in 0..52 {
                    let c = (1. - z * z).sqrt();
                    let m = self.speed * z + shift.at(c, z);
                    if m.abs() <= 1e-13 * self.speed {
                        return z.asin();
                    }
                    let slope =
                        self.speed + 2. * z * (shift.zz - shift.xx) + shift.xz * (c - z * z / c);
                    if m > 0. {
                        hi = z
                    } else {
                        lo = z
                    }
                    let next = z - m / slope;
                    z = if step < 6 && next > lo && next < hi {
                        next
                    } else {
                        0.5 * (lo + hi)
                    };
                }
                z.asin()
            }
        }
    }

    pub(super) fn integrate(
        &self,
        s: &Sphere,
        stats: &mut Stats,
        cost: &mut usize,
    ) -> Option<(f64, usize)> {
        let paired = self.speed == 0.;
        let mut last = [0.; 2];
        for (index, stage) in stages().iter().enumerate() {
            let mut parts = [0.; 2];
            stats.flux.clear();
            let step = TAU / stage.azimuth.len() as f64;
            for &(sin, cos) in &stage.azimuth {
                // phi = psi - warp sin(psi) concentrates meridians towards
                // the projected linear term of log density, with no clipping.
                let jac = step * (1. - self.warp * cos);
                let (sw, cw) = (self.warp * sin).sin_cos();
                let t = self.x * (cos * cw + sin * sw) + self.y * (sin * cw - cos * sw);
                let shift = Quadratic::new(s.beta * s.radius, t, self.axis);
                let variance = Quadratic::new(s.conditional, t, self.axis);
                let root = self.root(&shift);
                let lo = if paired { 0. } else { -FRAC_PI_2 };
                for (part, end) in parts.iter_mut().zip([lo, FRAC_PI_2]) {
                    let len = end - root;
                    if len == 0. {
                        continue;
                    }
                    *cost += stage.polar.len() * if paired { 2 } else { 1 };
                    for &(u, w) in &stage.polar {
                        // Quadratic spacing resolves the smoothed positive
                        // part on both sides even for small directional sigma.
                        let (z, c) = (root + len * u * u).sin_cos();
                        let mean = self.speed * z + shift.at(c, z);
                        let sigma = variance.at(c, z).max(0.).sqrt();
                        let Some(g) = inward(mean, sigma) else {
                            continue;
                        };
                        let weight = jac * 2. * len.abs() * u * w * c;
                        let n = t * c + self.axis * z;
                        let mut add = |radius: f64| {
                            let d = n * radius - s.r;
                            let f = g * (-0.5 * d.dot(&(s.inv * d))).exp();
                            *part += weight * f;
                            stats.flux.extend_from_slice(&[f, weight]);
                        };
                        add(s.radius);
                        if paired {
                            add(-s.radius)
                        }
                    }
                }
            }
            if let Some(result) = accept(stats, parts, last) {
                if paired {
                    stats.work.zero_speed += 1
                } else {
                    stats.work.meridian += 1
                }
                return Some(result);
            }
            // Only near misses justify a third stage. In particular, an
            // underflowed estimate cannot establish relative convergence.
            if index == 1 && !(0. ..=10. * TOL).contains(&relative_change(parts, last)) {
                return None;
            }
            last = parts;
        }
        None
    }
}

// Restrict a quadratic form to one meridian, n = x cos(theta) + axis sin(theta).
struct Quadratic {
    xx: f64,
    xz: f64,
    zz: f64,
}
impl Quadratic {
    fn new(a: M, x: V, axis: V) -> Self {
        let ax = a * x;
        let az = a * axis;
        Self {
            xx: x.dot(&ax),
            xz: x.dot(&az) + axis.dot(&ax),
            zz: axis.dot(&az),
        }
    }
    fn at(&self, c: f64, z: f64) -> f64 {
        c * (c * self.xx + z * self.xz) + z * z * self.zz
    }
}

struct Stage {
    polar: Vec<(f64, f64)>,
    azimuth: Vec<(f64, f64)>,
}
fn stages() -> &'static [Stage] {
    static RULES: OnceLock<Vec<Stage>> = OnceLock::new();
    RULES.get_or_init(|| {
        [(16, 20), (20, 24), (23, 28)]
            .into_iter()
            .map(|(n, m)| Stage {
                polar: polar(n),
                azimuth: azimuth(m),
            })
            .collect()
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn transverse_guard_and_root() {
        let edge = 1. / 5_f64.sqrt();
        let mut s = Sphere {
            r: V::zeros(),
            inv: M::identity(),
            beta: M::zeros(),
            linear_v: V::z(),
            radius: 1.,
            conditional: M::identity(),
        };
        s.beta[(0, 0)] = edge * (1. + 1e-10);
        assert!(Local::new(&s, 1., V::zeros()).is_none());
        s.beta[(0, 0)] = edge * (1. - 1e-10);
        let frame = Local::new(&s, 1., V::zeros()).unwrap();
        let shift = Quadratic::new(s.beta, V::x(), V::z());
        let z = frame.root(&shift).sin();
        assert!(z.abs() <= edge);
        assert!((z + s.beta[(0, 0)] * (1. - z * z)).abs() < 1e-13);
    }

    #[test]
    fn polynomial_moments() {
        for stage in stages() {
            for k in 0..2 * stage.polar.len() {
                let moment: f64 = stage.polar.iter().map(|(u, w)| u.powi(k as i32) * w).sum();
                assert!((moment - 1. / (k + 1) as f64).abs() < 1e-14);
            }
        }
    }
}
