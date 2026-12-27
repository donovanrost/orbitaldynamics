use crate::{geometry::*, grid::*, model::Model};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};

// Bound every sampled position, even when the velocity samples do not describe
// the trajectory between rows. Epoch alignment is checked once per track.
#[rustler::nif(schedule = "DirtyCpu")]
fn bounds<'a>(
    env: Env<'a>,
    track: Track,
    reference: Binary,
    block: usize,
) -> NifResult<Binary<'a>> {
    let n = track.0.len() / 56;
    if block == 0 || n < 2 || reference.len() != track.0.len() {
        return Err(Error::BadArg);
    }
    let mut out = OwnedBinary::new(n.div_ceil(block) * 32).ok_or(Error::BadArg)?;
    let mut last = f64::NEG_INFINITY;
    for (j, start) in (0..n).step_by(block).enumerate() {
        let end = start.saturating_add(block).min(n);
        let center = state(track, (start + end) / 2)?.1.r;
        let mut radius = 0f64;
        for i in start..end {
            let (t, x) = state(track, i)?;
            if t <= last || t != read(&reference, i * 7) {
                return Err(Error::BadArg);
            }
            last = t;
            radius = radius.max(norm(sub(x.r, center)));
        }
        for (dst, v) in out[32 * j..]
            .as_chunks_mut::<8>()
            .0
            .iter_mut()
            .zip(center.into_iter().chain([radius]))
        {
            dst.copy_from_slice(&v.to_ne_bytes());
        }
    }
    Ok(out.release(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn candidates(
    model: Model,
    pairs: Vec<(Binary, Binary)>,
    n: usize,
    block: usize,
) -> NifResult<Vec<Vec<(usize, usize)>>> {
    pairs
        .into_iter()
        .map(|(a, b)| runs(&model, a, b, n, block))
        .collect()
}

fn runs(
    model: &Model,
    left: Binary,
    right: Binary,
    n: usize,
    block: usize,
) -> NifResult<Vec<(usize, usize)>> {
    if block == 0
        || n < 2
        || left.len() != right.len()
        || !left.len().is_multiple_of(32)
        || left.len() / 32 != n.div_ceil(block)
    {
        return Err(Error::BadArg);
    }
    let mut runs: Vec<(usize, usize)> = Vec::new();
    for j in 0..left.len() / 32 {
        let center = |buf: &[u8]| std::array::from_fn(|k| read(buf, 4 * j + k));
        let a = center(&left);
        let d = sub(center(&right), a);
        let r = read(&left, 4 * j + 3);
        let s = read(&right, 4 * j + 3);
        let d2 = dot(d, d);
        if model
            .maximum
            .is_some_and(|m| d2 > (m + r + s + 1e-8).powi(2))
        {
            continue;
        }
        // A convex combination of the two endpoints moves by at most
        // max(r,s). Test the closest point on the representative segment.
        if let Some(h) = model.height {
            let limit = model.b + h - r.max(s) - 1e-8;
            if limit > 0. && d2 > 0. {
                let q = add(a, mul(d, (-dot(a, d) / d2).clamp(0., 1.)));
                if dot(q, q) < limit * limit {
                    continue;
                }
            }
        }
        let start = (j * block).saturating_sub(1);
        let end = (j * block).saturating_add(block).saturating_add(1).min(n);
        if let Some(run) = runs.last_mut().filter(|x| x.1 >= start) {
            run.1 = end
        } else {
            runs.push((start, end))
        }
    }
    Ok(runs)
}

// The budget linearly interpolates at both edges. Preserve the exterior
// bracket samples as well as the interior, without duplicating shared rows.
#[rustler::nif(schedule = "DirtyCpu")]
fn gather<'a>(
    env: Env<'a>,
    model: Model,
    a: Track,
    b: Track,
    sky_table: Table,
    columns: Vec<usize>,
    windows: Vec<(f64, f64)>,
) -> NifResult<(usize, Vec<Binary<'a>>)> {
    let n = a.0.len() / 56;
    if n < 2 || columns.len() > 47 || columns.iter().any(|&i| i >= 47) {
        return Err(Error::BadArg);
    }
    let mask = columns.iter().fold(0u64, |m, i| m | (1 << i));
    // The sign pass already applied the height constraint. Only an
    // explicit clearance or blockage column needs the geodetic solve here.
    let model = Model {
        height: None,
        ..model
    };
    let mut ranges = Vec::new();
    let mut cursor = 0;
    let mut count = 0;
    for (start, stop) in windows {
        let bound = |t: f64| {
            let (mut lo, mut hi) = (0, n);
            while lo < hi {
                let mid = (lo + hi) / 2;
                if read(&a.0, 7 * mid) < t {
                    lo = mid + 1
                } else {
                    hi = mid
                }
            }
            lo
        };
        let lo = bound(start).saturating_sub(1).max(cursor);
        let hi = (bound(stop) + 1).min(n);
        if hi > lo {
            ranges.push(lo..hi);
            count += hi - lo;
            cursor = hi
        }
    }
    let mut output = columns
        .iter()
        .map(|_| OwnedBinary::new(count * 8).ok_or(Error::BadArg))
        .collect::<NifResult<Vec<_>>>()?;
    for (k, i) in ranges.into_iter().flatten().enumerate() {
        let (t, x) = state(a, i)?;
        let (_, y) = state(b, i)?;
        let sample = model.evaluate(t, x, y, sky(sky_table, t)?, mask, true)?;
        for (buf, j) in output.iter_mut().zip(&columns) {
            buf[8 * k..8 * k + 8].copy_from_slice(&sample.data[*j].to_ne_bytes())
        }
    }
    Ok((count, output.into_iter().map(|b| b.release(env)).collect()))
}
