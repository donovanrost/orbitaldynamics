// Write log density as b·n - nᵀAn/2 plus a constant. At its maximum p,
// (A - mu I)p = b and K = A - mu I is positive semidefinite. The exact
// drop to any other unit n is (n-p)ᵀK(n-p)/2.
use super::*;

const MIN_CURVATURE: f64 = 10.;

pub(super) struct Cap {
    axis: V,
    x: V,
    y: V,
    det: f64,
}

impl Cap {
    pub(super) fn new(s: &Sphere, b: V) -> Option<Self> {
        // The smallest eigenvalue of K cannot exceed |b|. Exclude
        // broad ridges and the singular (possibly two-peak) hard case.
        if b.norm() < MIN_CURVATURE {
            return None;
        }
        let a = s.inv * s.radius.powi(2);
        let eig = a.try_symmetric_eigen(f64::EPSILON, 32)?;
        let d = eig.eigenvalues.add_scalar(-eig.eigenvalues.min());
        let h = eig.eigenvectors.transpose() * b;
        // Newton on 1/||(A-mu I)^-1 b|| - 1, increasing in
        // u = lambda_min(A) - mu. Accept only a verified unit vector.
        let mut u = MIN_CURVATURE;
        let mut peak = None;
        for _ in 0..12 {
            let l = d.add_scalar(u);
            let direction = h.component_div(&l);
            let norm = direction.norm();
            if (norm - 1.).abs() < 1e-12 {
                peak = Some((eig.eigenvectors * direction).normalize());
                break;
            }
            if norm < 1. {
                return None;
            }
            u += (norm - 1.) * norm * norm / direction.dot(&direction.component_div(&l));
        }
        let axis = peak?;
        // An outgoing peak can put most of the flux outside the cap.
        let mean = axis.dot(&s.linear_v) + s.radius * axis.dot(&(s.beta * axis));
        if mean >= 0. {
            return None;
        }
        // Orthonormalize the tangent basis in the K metric. Its unit
        // circle maps to the ellipse of local one-sigma displacements.
        let x = perpendicular(axis);
        let y = axis.cross(&x);
        let k = a - M::identity() * (eig.eigenvalues.min() - u);
        let x = x / x.dot(&(k * x)).sqrt();
        let y = y - x * x.dot(&(k * y));
        let y = y / y.dot(&(k * y)).sqrt();
        let det = x.cross(&y).norm();
        Some(Self { axis, x, y, det })
    }

    pub(super) fn integrate(
        &self,
        s: &Sphere,
        stats: &mut Stats,
        cost: &mut usize,
    ) -> Option<(f64, usize)> {
        let mut last = [0.; 2];
        for stage in stages() {
            let mut parts = [0.; 2];
            stats.flux.clear();
            for &(sn, cs) in &stage.azimuth {
                let t = self.x * cs + self.y * sn;
                let width = t.norm();
                let t = t / width;
                // Angular Jacobian of the normalized ellipse. The chord
                // radius r = 2 sin(theta/2) gives surface area r dr dphi.
                let jac = TAU * self.det / (width * width * stage.azimuth.len() as f64);
                // Split at eight local widths, always integrating the
                // remaining annulus through the antipode (r = 2).
                let edge = (8. * width).min(1.8);
                for (part, (lo, hi, rule)) in parts
                    .iter_mut()
                    .zip([(0., edge, &stage.inner), (edge, 2., &stage.outer)])
                {
                    *cost += rule.len();
                    for &(z, w) in rule {
                        let r = lo + z * (hi - lo);
                        let n =
                            self.axis * (1. - 0.5 * r * r) + t * (r * (1. - 0.25 * r * r).sqrt());
                        let m = n.dot(&s.linear_v) + s.radius * n.dot(&(s.beta * n));
                        let sigma = n.dot(&(s.conditional * n)).max(0.).sqrt();
                        let Some(g) = inward(m, sigma) else { continue };
                        let d = n * s.radius - s.r;
                        let f = g * (-0.5 * d.dot(&(s.inv * d))).exp();
                        let weight = jac * w * r * (hi - lo);
                        *part += weight * f;
                        stats.flux.extend_from_slice(&[f, weight]);
                    }
                }
            }
            if let Some(result) = accept(stats, parts, last) {
                stats.work.cap += 1;
                return Some(result);
            }
            last = parts;
        }
        None
    }
}

type Pairs = Vec<(f64, f64)>;
struct Stage {
    inner: Pairs,
    outer: Pairs,
    azimuth: Pairs,
}

fn stages() -> &'static [Stage] {
    static STAGES: OnceLock<Vec<Stage>> = OnceLock::new();
    STAGES.get_or_init(|| {
        [(14, 8, 16), (20, 12, 24)]
            .into_iter()
            .map(|(n, k, m)| Stage {
                inner: polar(n),
                outer: polar(k),
                azimuth: azimuth(m),
            })
            .collect()
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn inward_polar_peak() {
        // Isotropic precision k gives exp(k(z-1)). Integrate z times
        // that density over the incoming hemisphere, 0 <= z <= 1.
        for k in [100., 1000., 10000.] {
            let sphere = Sphere {
                radius: 1.,
                r: V::z(),
                inv: M::identity() * k,
                linear_v: -V::z(),
                beta: M::zeros(),
                conditional: M::zeros(),
            };
            let mut stats = Stats {
                adaptive: true,
                ..Stats::default()
            };
            let (rate, _) = sphere.integrate(rule(), &mut stats);
            let exact = TAU * (k - 1. + (-k).exp()) / (k * k);
            assert_eq!(stats.work.cap, 1);
            assert_eq!(stats.work.total_nodes, 1120);
            assert!((rate / exact - 1.).abs() < TOL);
        }
    }

    #[test]
    fn tilted_elliptic_peak() {
        let axis = V::new(1., 2., 3.).normalize();
        let inv = M::from_diagonal(&V::new(150., 300., 600.));
        let sphere = Sphere {
            radius: 1.,
            r: axis,
            inv,
            linear_v: -axis,
            beta: M::zeros(),
            conditional: M::zeros(),
        };
        let cap = Cap::new(&sphere, inv * axis).unwrap();
        assert!((cap.axis - axis).norm() < 1e-12);
        for t in [cap.x, cap.y] {
            assert!(axis.dot(&t).abs() < 1e-13);
            assert!((t.dot(&(inv * t)) - 1.).abs() < 1e-12);
        }
        assert!(cap.x.dot(&(inv * cap.y)).abs() < 1e-12);
        let mut stats = Stats {
            adaptive: true,
            ..Stats::default()
        };
        let (rate, _) = sphere.integrate(rule(), &mut stats);
        // Independent product in unscaled polar cosine, resolving the
        // incoming hemisphere without a cap or an angular transform.
        let x = perpendicular(axis);
        let y = axis.cross(&x);
        let mut expected = 0.;
        for (z, w) in polar(128) {
            for (sn, cs) in azimuth(128) {
                let d = axis * (z - 1.) + (x * cs + y * sn) * (1. - z * z).sqrt();
                expected += w * z * (-0.5 * d.dot(&(inv * d))).exp() * TAU / 128.;
            }
        }
        assert_eq!(stats.work.cap, 1);
        assert!((rate / expected - 1.).abs() < TOL);
    }
}
