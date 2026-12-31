//! Interior checks on a constant attitude. A position ball can prove
//! separation, never penetration. Eclipse and area snapping cannot turn
//! a separated rectangle into a shadowed one.
use super::{dot, overlap, project, rows, single, Frame, Polygon, Rect, Triple, V};
use crate::orbit::orbit_position;
use orbital_trajectory::{foreground, DiskRadii, Source};

pub type Receiver = (Frame, Vec<Vec<Triple>>, Vec<Rect>, Rect);

fn body(m: [V; 3], ray: V) -> V {
    std::array::from_fn(|i| dot([m[0][i], m[1][i], m[2][i]], ray))
}

fn separated((axes, solids, _, (a, b, c, d)): &Receiver, sun: V, pad: f64) -> bool {
    let [x, y, z] = rows(*axes).map(|axis| dot(axis, sun));
    if z + pad <= 1e-12 {
        return true;
    }
    if z - pad <= 1e-12 {
        return false;
    }
    // Positive denominator. Endpoint division and projection are monotone
    // even after rounding. All front-clipped vertices have nonnegative z.
    let slopes = |x: f64| {
        let l = x - pad;
        let h = x + pad;
        (
            l / if l < 0. { z - pad } else { z + pad },
            h / if h < 0. { z + pad } else { z - pad },
        )
    };
    let (u, v) = slopes(x);
    let (w, h) = slopes(y);
    solids.iter().all(|solid| {
        let mut mask = 15u8;
        for &(x, y, z) in solid {
            mask &= (x - z * u <= *a) as u8
                | (((x - z * v >= *c) as u8) << 1)
                | (((y - z * w <= *b) as u8) << 2)
                | (((y - z * h >= *d) as u8) << 3);
            if mask == 0 {
                return false;
            }
        }
        true
    })
}

/// A caller-certified enclosure of the same reconstruction, inclusive
/// of both endpoints. Gaps simply disable clearance certification.
#[derive(Clone, Copy, Debug)]
pub struct Ball {
    pub start_s: f64,
    pub end_s: f64,
    pub center_km: V,
    pub reach_km: f64,
}
fn ball(row: &Ball, t: f64, sun: V, radii: DiskRadii) -> Option<(V, f64)> {
    if t < row.start_s || t > row.end_s {
        return None;
    }
    let center = row.center_km;
    let reach = row.reach_km;
    let ray = std::array::from_fn(|i| sun[i] - center[i]);
    let range = dot(ray, ray).sqrt();
    let r = dot(center, center).sqrt();
    let (rs, rb) = (radii.source_km, radii.occulter_km);
    // Stay inside geometry()'s domain for every position in the ball.
    if !(reach >= 0.
        && r - reach > rb + 1.
        && range - reach - rs > r + reach + rb + 1.
        && dot(sun, sun).sqrt() > rs + rb + 1.
        && range < 1e12)
    {
        return None;
    }
    // Normalizing a perturbed vector moves it by <= 2*reach/range.
    // Two rotations preserve the norm to frame tolerance. The factor
    // 3 leaves 50% slack over 2 for their combined norm error.
    // 1e-10 absorbs rounding in subtraction, normalization and dot products.
    Some((ray.map(|v| v * (1. / range)), 3. * reach / range + 1e-10))
}

/// One receiver bit per mask, plus the number of certified clear samples.
/// Supply increasing times and ordered enclosures in the source UTC clock.
pub fn grid(
    source: &Source<'_>,
    times: impl ExactSizeIterator<Item = f64>,
    radii: DiskRadii,
    fixed: Frame,
    panels: &[Receiver],
    cells: impl Iterator<Item = Ball>,
) -> Option<(Vec<u64>, usize)> {
    if panels.len() > 64 {
        return None;
    }
    let m = rows(fixed);
    let mut points = Vec::new();
    let mut polygon = Polygon::default();
    let mut masks = Vec::with_capacity(times.len());
    let mut skipped = 0;
    let mut cells = cells.peekable();
    let mut stack = [(0., 0.); 64];
    for t in times {
        let sun = source.sun_position(t).ok()?;
        while cells.peek().is_some_and(|cell| cell.end_s < t) {
            cells.next();
        }
        if let Some((axis, pad)) = cells.peek().and_then(|row| ball(row, t, sun, radii)) {
            #[cfg(debug_assertions)]
            {
                let row = cells.peek()?;
                let r = orbit_position(source, t)?;
                let delta = std::array::from_fn(|i| r[i] - row.center_km[i]);
                debug_assert!(dot(delta, delta).sqrt() <= row.reach_km);
            }
            let center = body(m, axis);
            if panels.iter().all(|p| separated(p, center, pad)) {
                masks.push(0);
                skipped += 1;
                continue;
            }
        }
        let g = foreground(orbit_position(source, t)?, sun, radii).ok()?;
        let mut mask = 0;
        if g.visible() > 0. {
            let ray = body(m, g.ray);
            for (i, (axes, solids, rects, bounds)) in panels.iter().enumerate() {
                let s = rows(*axes).map(|a| dot(a, ray));
                // Match Shadow.flags: test individual silhouettes, not their
                // union. Separation from the enclosing bounds excludes every
                // active rectangle, including disconnected strings.
                if s[2] > 1e-12
                    && solids.iter().any(|v| {
                        project(v, s, *bounds, &mut points, &mut polygon)
                            && rects.iter().any(|&r| {
                                overlap(r, polygon.bounds) && single(r, &polygon, &mut stack) < 1.
                            })
                    })
                {
                    mask |= 1u64 << i;
                }
            }
        }
        masks.push(mask);
    }
    Some((masks, skipped))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn clearance_requires_the_whole_cone_to_miss() {
        let axes = ((1., 0., 0.), (0., 1., 0.), (0., 0., 1.));
        let plate = vec![(1.1, 0., 1.), (1.2, 0., 1.), (1.2, 1., 1.), (1.1, 1., 1.)];
        let rect = (0., 0., 1., 1.);
        let receiver = (axes, vec![plate], vec![rect], rect);
        assert!(separated(&receiver, [0.099, 0., 1.], 1e-5));
        assert!(!separated(&receiver, [0.1, 0., 1.], 1e-5));
        let mut p = Polygon::default();
        assert!(project(
            &receiver.1[0],
            [0.101, 0., 1.],
            rect,
            &mut vec![],
            &mut p
        ));
        assert!(single(rect, &p, &mut [(0., 0.); 64]) < 1.);
        assert!(separated(&receiver, [1., 0., -1.], 1e-5));
        assert!(!separated(&receiver, [1., 0., 1e-12], 1e-10));
    }
}
