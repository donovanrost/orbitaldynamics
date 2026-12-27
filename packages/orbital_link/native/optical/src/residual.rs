// With incomplete compensation both the beam and the offset depend on
// point ahead. Tabulate along that one-dimensional path. Each smooth
// piece has its own endpoints so no stencil crosses a tracking kink.
use super::{weights, Curve, Grid, Law, Lookup, BRACKET, ELEVATIONS, MAX_PAA};
use crate::pointing::Pointing;
use std::sync::OnceLock;

struct Node {
    angle: f64,
    cache: [OnceLock<Option<Curve>>; ELEVATIONS + 1],
}

pub(super) struct Piece {
    lo: f64,
    hi: f64,
    linear: f64,
    log: f64,
    scale: f64,
    nodes: Box<[Node]>,
}

impl Piece {
    // Resolve changes in log angle for the beam and in linear offset
    // for the Rice law. Below the last beam node the beam is constant.
    fn coordinate(&self, angle: f64) -> f64 {
        let t = angle - self.lo;
        self.scale * (self.linear * t + self.log * (t / (self.lo + 5e-11)).ln_1p())
    }

    fn new(p: &Pointing, corrected: bool) -> Vec<Self> {
        let (limit, scale) = p.compensation;
        // Untracked point ahead spans the full packed evaluator domain.
        let end = if corrected { MAX_PAA } else { 0.1 };
        let mut cuts = vec![0., end];
        // Fixed compensation turns at the preset. Tracking can also
        // cross zero beyond the limit when the commanded scale exceeds one.
        for a in [limit, if limit < 0. { scale } else { limit * scale }] {
            if a > 0. && a < end {
                cuts.push(a);
            }
        }
        cuts.sort_by(f64::total_cmp);
        let d = p.beam.divergence;
        let mut pieces = Vec::new();
        for pair in cuts.windows(2) {
            let (mut lo, mut hi) = (pair[0], pair[1]);
            let a = p.residual(lo);
            let b = p.residual(hi);
            // Constant bias uses the ordinary grid. Larger offsets
            // exceed the prepared law's normalized bias range.
            let max = std::f64::consts::SQRT_2 * d - p.bias;
            if a == b || a.min(b) >= max {
                continue;
            }
            let slope = (b - a) / (hi - lo);
            if a > max {
                lo = hi + (max - b) / slope;
            }
            if b > max {
                hi = lo + (max - a) / slope;
            }
            if hi - lo <= 1e-14 * hi {
                continue;
            }
            let mut piece = Piece {
                lo,
                hi,
                linear: slope.abs() / (0.04 * d),
                log: if corrected { 9. } else { 0. },
                scale: 1.,
                nodes: Box::new([]),
            };
            let length = piece.coordinate(hi);
            // Across all pieces, log span contributes at most
            // 9 ln(1 + MAX_PAA / 5e-11) and each linear span at most
            // sqrt(2) / 0.04. With endpoints and cubic padding the
            // three pieces together have fewer than 265 nodes.
            let n = (length.ceil() as usize).clamp(3, 192);
            piece.scale = n as f64 / length;
            piece.nodes = (0..=n)
                .map(|i| {
                    let mut left = lo;
                    let mut right = hi;
                    // Invert the monotone coordinate only at preparation.
                    for _ in 0..58 {
                        let mid = (left + right) * 0.5;
                        if piece.coordinate(mid) < i as f64 {
                            left = mid;
                        } else {
                            right = mid;
                        }
                    }
                    Node {
                        angle: if i == n { hi } else { left },
                        cache: std::array::from_fn(|_| OnceLock::new()),
                    }
                })
                .collect();
            pieces.push(piece);
        }
        pieces
    }
}

impl Grid {
    pub fn residual_lookup(&self, p: &Pointing, x: f64, paa: f64) -> Option<Lookup<'_>> {
        if self.empty || (self.adaptive && paa == 0.) || (p.policy > 0. && p.policy < 1e-4) {
            return None;
        }
        let pieces = self.pieces.get_or_init(|| Piece::new(p, self.corrected()));
        let piece = pieces.iter().find(|s| paa >= s.lo && paa <= s.hi)?;
        let u = piece.coordinate(paa);
        let j = (u as usize).clamp(1, piece.nodes.len() - 3) - 1;
        let y = x * ELEVATIONS as f64 / (-BRACKET.sin().ln());
        let i = (y as usize).clamp(1, ELEVATIONS - 2) - 1;
        let mut lookup = Lookup::new();
        let d = p.beam.divergence;
        for (node, wx) in piece.nodes[j..].iter().zip(weights(u - j as f64 - 1.)) {
            for (r, wy) in weights(y - i as f64 - 1.).into_iter().enumerate() {
                let e = i + r;
                let curve = node.cache[e]
                    .get_or_init(|| {
                        let a = node.angle;
                        let (beam, _) = self.sample(
                            -BRACKET.sin().ln() * e as f64 / ELEVATIONS as f64,
                            a,
                            0.,
                            0.,
                            None,
                        )?;
                        let bias = 2. * ((p.bias + p.residual(a)) / d).powi(2);
                        Curve::new(
                            Law::new(
                                beam,
                                beam.jitter + 4. * (p.sigma / d).powi(2),
                                bias.min(4.),
                                self.variances[e],
                            ),
                            p.policy,
                        )
                    })
                    .as_ref()?;
                lookup.push(curve, wx * wy);
            }
        }
        Some(lookup)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        channel::Input,
        pointing::{Pattern, Survival},
        prepared::Tables,
    };

    #[test]
    fn prepared_offsets_resolve_both_sides_of_tracking_turns() {
        let d = 15e-6;
        for (mode, compensation) in [(1, (-1., 43e-6)), (2, (43e-6, 0.985)), (3, (43e-6, 1.015))] {
            let input = Input {
                mode,
                unity: false,
                scintillation: 0,
                diameter: 0.1,
                obscuration: 0.,
                phase: 0.,
                wavelength: 1.55e-6,
                radius: 6371000.,
                turbulence: vec![(198., 2.06e-12), (9050., 5.49e-14)],
                extinction: vec![],
                background: None,
            };
            let grid = Grid::new(&input, d);
            let beam = Pattern::new((d, 0., 0., 0.)).unwrap();
            let p = Pointing {
                tables: Tables::new(&beam, 0., 0.),
                survival: Survival::new(0., 0., false),
                beam,
                bias: 0.05 * d,
                sigma: 0.,
                policy: 0.01,
                compensation,
            };
            let x = -21.8_f64.to_radians().sin().ln();
            for a in [42.998e-6, 43.002e-6, 43.644e-6, 43.646e-6, 45e-6] {
                let (b, _) = grid.sample(x, a, 0., p.policy, None).unwrap();
                let t = grid.residual_lookup(&p, x, a).unwrap();
                let l = Law::new(
                    b,
                    b.jitter,
                    2. * ((p.bias + p.residual(a)) / d).powi(2),
                    grid.variance(x),
                );
                let q = t.reserve(l);
                assert!((10. * (q / l.reserve(p.policy)).log10()).abs() < 0.05);
                let power = q * l.mean;
                assert!((t.cdf(l, power) - l.cdf(power.ln())).abs() < 0.0005);
            }
        }
    }
}
