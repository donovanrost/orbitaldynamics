// Hall (2021), peak overlap iteration and inward flux through the hard body.
use crate::{orbit::*, rules::*, Stats};
use std::sync::OnceLock;
use std::time::Instant;

type Node = (V, f64);
pub fn rule(order: usize) -> &'static [Node] {
    static RULES: [OnceLock<Vec<Node>>; 3] = [const { OnceLock::new() }; 3];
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
        out
    })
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
        de[5] = de[5].sin().asin();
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
fn overlap(pair: &[Orbit; 2], t: f64, radius: f64, stats: &mut Stats) -> Option<(X, P)> {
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
    pub failed: bool,
}

pub fn sample(
    pair: &[Orbit; 2],
    time: f64,
    radius: f64,
    nodes: &[Node],
    stats: &mut Stats,
) -> Sample {
    let mut s = Sample {
        time,
        rate: 0.,
        active: 0,
        md2: f64::INFINITY,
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
    if s.md2 - 2. * radius * ir.norm() > 1491. {
        return s;
    }
    let start = stats.profile.then(Instant::now);
    let beta = b * inv;
    let conditional = c - beta * b.transpose();
    let normalization =
        radius.powi(2) / ((std::f64::consts::TAU).powi(3) * chol.determinant()).sqrt();
    let mut peak: f64 = 0.;
    let mut flux = [0.; 5810];
    for (i, (n, w)) in nodes.iter().enumerate() {
        let d = radius * n - r;
        let mean = n.dot(&(v + beta * d));
        let sigma = n.dot(&(conditional * n)).max(0.).sqrt();
        // Beyond eight sigmas the correction to inward speed is below roundoff.
        let inward = if mean <= -8. * sigma {
            -mean
        } else if mean >= 38. * sigma {
            continue;
        } else {
            let z = mean / sigma;
            sigma * 0.3989422804014327 * (-0.5 * z * z).exp()
                - 0.5 * mean * libm::erfc(z * std::f64::consts::FRAC_1_SQRT_2)
        };
        let f = inward.max(0.) * (-0.5 * d.dot(&(inv * d))).exp();
        peak = peak.max(f);
        flux[i] = f;
        s.rate += w * f;
    }
    s.rate *= normalization;
    s.active = flux[..nodes.len()]
        .iter()
        .filter(|&&f| f > peak * 1e-3)
        .count();
    if let Some(t) = start {
        stats.sphere_ns += t.elapsed().as_nanos() as u64
    }
    s
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn sphere_moments() {
        for order in [1202, 2702, 5810] {
            let nodes = rule(order);
            for power in [0, 2, 4, 10] {
                let actual: f64 = nodes.iter().map(|(v, w)| w * v.x.powi(power)).sum();
                let expected = 4. * std::f64::consts::PI / (power + 1) as f64;
                assert!((actual - expected).abs() < 1e-12);
            }
        }
    }
}
