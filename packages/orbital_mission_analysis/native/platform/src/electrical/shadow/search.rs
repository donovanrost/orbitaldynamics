//! Interior checks on a constant attitude. A position ball can prove
//! separation, never penetration. Eclipse and area snapping cannot turn
//! a separated rectangle into a shadowed one.
use super::{dot, overlap, project, rows, single, Frame, Polygon, Rect, Triple, V};
use crate::{decode, geometry, Binary, Handle};
use orbital_trajectory::ephemeris::{Ephemeris, Epoch};

type Receiver = (Frame, Vec<Vec<Triple>>, Vec<Rect>, Rect);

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

fn ball(row: &[u8; 48], t: f64, sun: V, radii: (f64, f64)) -> Option<(V, f64)> {
    let read = |i: usize| f64::from_ne_bytes(row[i * 8..i * 8 + 8].try_into().unwrap());
    if t < read(0) || t > read(1) {
        return None;
    }
    let center = [read(2), read(3), read(4)];
    let reach = read(5);
    let ray = std::array::from_fn(|i| sun[i] - center[i]);
    let range = dot(ray, ray).sqrt();
    let r = dot(center, center).sqrt();
    let (rs, rb) = radii;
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

#[rustler::nif(schedule = "DirtyCpu")]
fn shadow_grid(
    handle: Handle,
    grid: Binary,
    radii: (f64, f64),
    fixed: Frame,
    panels: Vec<Receiver>,
    cells: Binary,
) -> Option<(Vec<u64>, usize)> {
    let source = decode(handle).ok()?;
    let (times, tail) = grid.as_chunks::<8>();
    if !tail.is_empty() || times.len() > 8192 || panels.len() > 64 {
        return None;
    }
    let m = rows(fixed);
    let mut points = Vec::new();
    let mut polygon = Polygon::default();
    let mut masks = Vec::with_capacity(times.len());
    let mut skipped = 0;
    let (cells, tail) = cells.as_chunks::<48>();
    if !tail.is_empty() {
        return None;
    }
    // RefinedScreen.subinterval_balls encloses the same reconstruction
    // as this handle, including the next anchor at the right endpoint.
    // Gaps simply disable certification until the next containing row.
    let mut stack = [(0., 0.); 64];
    let mut cursor = 0;
    for bytes in times {
        let t = f64::from_ne_bytes(*bytes);
        let sun = source.sun_position(t)?;
        while cursor < cells.len()
            && f64::from_ne_bytes(cells[cursor][8..16].try_into().unwrap()) < t
        {
            cursor += 1;
        }
        if let Some((axis, pad)) = cells.get(cursor).and_then(|r| ball(r, t, sun, radii)) {
            #[cfg(debug_assertions)]
            {
                let row = &cells[cursor];
                let read = |i: usize| f64::from_ne_bytes(row[8 * i..8 * i + 8].try_into().unwrap());
                let r = source.position_at(Epoch::native(t).ok()?).ok()?.position_km;
                let delta = std::array::from_fn(|i| r[i] - read(i + 2));
                debug_assert!(dot(delta, delta).sqrt() <= read(5));
            }
            let center = body(m, axis);
            if panels.iter().all(|p| separated(p, center, pad)) {
                masks.push(0);
                skipped += 1;
                continue;
            }
        }
        let g = geometry(
            source.position_at(Epoch::native(t).ok()?).ok()?.position_km,
            sun,
            radii,
        )?;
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
