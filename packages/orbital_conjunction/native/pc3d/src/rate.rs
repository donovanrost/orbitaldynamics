// Hall (2021), peak overlap iteration and inward flux through the hard body.
use crate::{orbit::*, rules::*, Stats};
use std::sync::OnceLock;
use std::time::Instant;

pub const SURFACE_CUTOFF: f64 = 1491.;
// Antipodal nodes share all quadratic terms. Store one hemisphere.
#[derive(Default)]
pub struct Nodes {
    x: Vec<f64>,
    y: Vec<f64>,
    z: Vec<f64>,
    weight: Vec<f64>,
}

pub fn rule(order: usize) -> &'static Nodes {
    static RULES: [OnceLock<Nodes>; 3] = [const { OnceLock::new() }; 3];
    let (slot, rows) = match order {
        1202 => (0, RULE_1202),
        2702 => (1, RULE_2702),
        _ => (2, RULE_5810),
    };
    RULES[slot].get_or_init(|| {
        let mut out = Vec::new();
        for &[a, b, c, w] in rows {
            let start = out.len();
            for [x, y, z] in [
                [a, b, c],
                [b, c, a],
                [c, a, b],
                [a, c, b],
                [c, b, a],
                [b, a, c],
            ] {
                for i in [-x, x] {
                    for j in [-y, y] {
                        for k in [-z, z] {
                            let node = (V::new(i, j, k), w);
                            if !out[start..].contains(&node) {
                                out.push(node)
                            }
                        }
                    }
                }
            }
        }
        assert_eq!(out.len(), order);
        let mut nodes = Nodes::default();
        for (v, w) in out {
            if v.x > 0. || (v.x == 0. && (v.y > 0. || (v.y == 0. && v.z > 0.))) {
                nodes.x.push(v.x);
                nodes.y.push(v.y);
                nodes.z.push(v.z);
                nodes.weight.push(w);
            }
        }
        assert_eq!(nodes.x.len() * 2, order);
        nodes
    })
}

// Signed shortest arc, preserving the precision of small offsets.
fn wrap(angle: f64) -> f64 {
    use std::f64::consts::{PI, TAU};
    let d = angle % TAU;
    if d > PI {
        d - TAU
    } else if d <= -PI {
        d + TAU
    } else {
        d
    }
}

struct Local {
    mean: X,
    cov: P,
    center: V,
}
impl Local {
    fn new(o: &Orbit, t: f64, point: Option<X>) -> Option<Self> {
        let mut e = o.mean;
        if let Some(x) = point {
            e = elements(&x)?;
            e[5] -= e[0] * t;
        }
        let (x, j) = at(&e, t)?;
        let mut de = o.mean - e;
        de[5] = wrap(de[5]);
        let l = j * o.root;
        Some(Self {
            mean: x + j * de,
            cov: l * l.transpose(),
            center: pos(&x),
        })
    }
    fn update(&self, r: V, inv: M) -> Option<X> {
        let beta = self.cov.fixed_view::<3, 3>(3, 0) * inv;
        let conditional = |p: V| state(p, vel(&self.mean) + beta * (p - pos(&self.mean)));
        let energy = |x: X| vel(&x).norm_squared() * 0.5 - MU / pos(&x).norm();
        let initial = energy(conditional(self.center));
        if initial >= 0. {
            return None;
        }
        let mut step = r - self.center;
        for _ in 0..32 {
            let x = conditional(self.center + step);
            if (energy(x) / initial - 1.).abs() <= 0.1 {
                return Some(x);
            }
            step *= 0.5;
        }
        None
    }
}

// Use the sum-covariance form of the Gaussian product, avoiding subtraction
// of two Earth-centred positions after multiplication by large precisions.
pub fn overlap(pair: &[Orbit; 2], t: f64, radius: f64, stats: &mut Stats) -> Option<(X, P)> {
    let mut points = [None, None];
    let mut last = V::zeros();
    for i in 0..100 {
        stats.iterations += 1;
        let a = Local::new(&pair[0], t, points[0])?;
        let b = Local::new(&pair[1], t, points[1])?;
        let aa = a.cov.fixed_view::<3, 3>(0, 0).into_owned();
        let ab = b.cov.fixed_view::<3, 3>(0, 0).into_owned();
        let gain = aa * (aa + ab).cholesky()?.inverse();
        let mut r = pos(&a.mean) + gain * pos(&(b.mean - a.mean));
        if i > 35 {
            r = (r + last) * 0.5
        }
        if i > 0 {
            let delta = r - last;
            let spread = gain * ab + M::identity() * radius.powi(2);
            let distance = delta.dot(&spread.cholesky()?.solve(&delta));
            if distance <= if i > 35 { 1e-6 } else { 1e-12 } {
                return Some((b.mean - a.mean, a.cov + b.cov));
            }
        }
        last = r;
        points = [
            Some(a.update(r, aa.cholesky()?.inverse())?),
            Some(b.update(r, ab.cholesky()?.inverse())?),
        ];
    }
    None
}

#[derive(Clone, Copy)]
pub struct Sample {
    pub time: f64,
    pub rate: f64,
    pub active: usize,
    pub md2: f64,
    pub ms2: f64,
    pub failed: bool,
}

pub fn sample(
    pair: &[Orbit; 2],
    time: f64,
    radius: f64,
    nodes: &Nodes,
    stats: &mut Stats,
) -> Sample {
    let mut s = Sample {
        time,
        rate: 0.,
        active: 0,
        md2: f64::INFINITY,
        ms2: f64::NAN,
        failed: false,
    };
    let start = stats.profile.then(Instant::now);
    let pop = overlap(pair, time, radius, stats);
    if let Some(t) = start {
        stats.pop_ns += t.elapsed().as_nanos() as u64
    }
    let Some((x, p)) = pop else {
        stats.failures += 1;
        s.failed = true;
        return s;
    };
    let a = p.fixed_view::<3, 3>(0, 0);
    let b = p.fixed_view::<3, 3>(3, 0);
    let c = p.fixed_view::<3, 3>(3, 3);
    let Some(chol) = a.into_owned().cholesky() else {
        stats.failures += 1;
        s.failed = true;
        return s;
    };
    let inv = chol.inverse();
    let r = pos(&x);
    let v = vel(&x);
    let ir = inv * r;
    s.md2 = r.dot(&ir);
    s.ms2 = s.md2 - 2. * radius * ir.norm();
    if s.ms2 > SURFACE_CUTOFF {
        return s;
    }
    let start = stats.profile.then(Instant::now);
    let beta = b * inv;
    let conditional = c - beta * b.transpose();
    let normalization =
        radius.powi(2) / ((std::f64::consts::TAU).powi(3) * chol.determinant()).sqrt();
    let mut peak: f64 = 0.;
    let flux = &mut stats.flux;
    flux.clear();
    let linear_v = v - beta * r;

    let quad = |a: M| {
        let (xx, yy, zz) = (a[(0, 0)], a[(1, 1)], a[(2, 2)]);
        let (xy, yz, xz) = (
            a[(0, 1)] + a[(1, 0)],
            a[(1, 2)] + a[(2, 1)],
            a[(0, 2)] + a[(2, 0)],
        );
        move |x: f64, y: f64, z: f64| {
            x * (xx * x + xy * y + xz * z) + y * (yy * y + yz * z) + zz * z * z
        }
    };

    let radial = quad(beta * radius);
    let variance = quad(conditional);
    // The Frobenius norm bounds the standard deviation squared in every
    // direction. Far from the grazing band only one antipode contributes.
    let band = 38. * conditional.norm().sqrt() + radius * beta.norm();
    flux.reserve(nodes.x.len());
    for i in 0..nodes.x.len() {
        let (x, y, z) = (nodes.x[i], nodes.y[i], nodes.z[i]);
        let n = V::new(x, y, z);
        let speed = radial(x, y, z);
        let projection = n.dot(&linear_v);
        if projection.abs() > band {
            let d = (-radius.copysign(projection)) * n - r;
            let f = (projection.abs() - speed) * (-0.5 * d.dot(&(inv * d))).exp();
            peak = peak.max(f);
            flux.push(f);
            s.rate += nodes.weight[i] * f;
            continue;
        }
        let sigma = variance(x, y, z).max(0.).sqrt();
        for (mean, sign) in [(speed + projection, radius), (speed - projection, -radius)] {
            let inward = if mean <= -8. * sigma {
                -mean
            } else if mean >= 38. * sigma {
                continue;
            } else {
                let z = mean / sigma;
                sigma * 0.3989422804014327 * (-0.5 * z * z).exp()
                    - 0.5 * mean * libm::erfc(z * std::f64::consts::FRAC_1_SQRT_2)
            };
            // Keep the displacement intact in the density quadratic. Expanding
            // it loses digits for highly elongated position covariances.
            let d = sign * n - r;
            let f = inward.max(0.) * (-0.5 * d.dot(&(inv * d))).exp();
            peak = peak.max(f);
            flux.push(f);
            s.rate += nodes.weight[i] * f;
        }
    }
    s.rate *= normalization;
    s.active = flux.iter().filter(|&&f| f > peak * 1e-3).count();
    if let Some(t) = start {
        stats.sphere_ns += t.elapsed().as_nanos() as u64
    }
    s
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn shortest_arc() {
        use std::f64::consts::{PI, TAU};
        assert_eq!(wrap(-PI), PI);
        assert_eq!(wrap(2.5), 2.5);
        assert_eq!(wrap(TAU - 2.5), -2.5);
        assert_eq!(wrap(-TAU + 2.5), 2.5);
        assert_eq!(wrap(-1e-16), -1e-16);
    }
    #[test]
    fn sphere_moments() {
        for order in [1202, 2702, 5810] {
            let nodes = rule(order);
            for power in [0, 2, 4, 10] {
                let actual: f64 = nodes
                    .x
                    .iter()
                    .zip(&nodes.weight)
                    .map(|(x, w)| 2. * w * x.powi(power))
                    .sum();
                let expected = 4. * std::f64::consts::PI / (power + 1) as f64;
                assert!((actual - expected).abs() < 1e-12);
            }
        }
    }
}
