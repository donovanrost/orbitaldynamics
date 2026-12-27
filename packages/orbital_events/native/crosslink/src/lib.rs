mod fleet;
mod geometry;
mod grid;
mod model;
use grid::*;
use model::*;
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};

type Edge = (f64, bool, Vec<usize>);
type Output<'a> = (bool, Vec<Edge>, Vec<Binary<'a>>);

#[rustler::nif]
fn sample(
    model: Model,
    a: Track,
    b: Track,
    table: Table,
) -> NifResult<(Vec<f64>, Vec<Option<f64>>)> {
    if a.0.len() != 56 || b.0.len() != 56 {
        return Err(Error::BadArg);
    }
    let (t, x) = state(a, 0)?;
    let (u, y) = state(b, 0)?;
    if t != u {
        return Err(Error::BadArg);
    }
    let s = model.evaluate(t, x, y, sky(table, t)?, u64::MAX, false)?;
    Ok((
        s.data.to_vec(),
        s.margins.map(|v| v.is_finite().then_some(v)).to_vec(),
    ))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn scan<'a>(
    env: Env<'a>,
    model: Model,
    a: Track,
    b: Track,
    table: Table,
    columns: Vec<usize>,
    tol: f64,
) -> NifResult<Output<'a>> {
    let n = a.0.len() / 56;
    if n < 2
        || b.0.len() != a.0.len()
        || columns.len() > 44
        || columns.iter().any(|i| *i >= 44)
        || tol <= 0.
    {
        return Err(Error::BadArg);
    }
    sky(table, read(&a.0, 0))?;
    sky(table, read(&a.0, 7 * (n - 1)))?;
    let mut output = columns
        .iter()
        .map(|_| OwnedBinary::new(n * 8).ok_or(Error::BadArg))
        .collect::<NifResult<Vec<_>>>()?;
    let mask = columns.iter().fold(0u64, |m, i| m | (1 << i));
    let mut edges = Vec::new();
    let mut previous = None;
    let mut initial = false;
    for i in 0..n {
        let (t, x) = state(a, i)?;
        let (u, y) = state(b, i)?;
        if t != u {
            return Err(Error::BadArg);
        }
        let known = if columns.is_empty() {
            model.screen(x, y)?
        } else {
            None
        };
        let pass = if let Some(pass) = known {
            pass
        } else {
            let sample = model.evaluate(t, x, y, sky(table, t)?, mask, true)?;
            for (buffer, j) in output.iter_mut().zip(&columns) {
                buffer[8 * i..8 * i + 8].copy_from_slice(&sample.data[*j].to_ne_bytes());
            }
            sample.minimum() >= 0.
        };
        if let Some((start, p, q, was)) = previous {
            if t <= start {
                return Err(Error::BadArg);
            }
            if pass != was {
                let h = t - start;
                let states = |at: f64| {
                    if at == start {
                        (p, q)
                    } else if at == t {
                        (x, y)
                    } else {
                        let f = (at - start) / h;
                        (interpolate(p, x, h, f), interpolate(q, y, h, f))
                    }
                };
                let evaluate = |at: f64, (left, right)| {
                    model.evaluate(at, left, right, sky(table, at)?, 0, false)
                };
                let (mut lo, mut hi) = (start, t);
                for _ in 0..64 {
                    let mid = lo + (hi - lo) * 0.5;
                    if hi - lo <= tol || mid == lo || mid == hi {
                        break;
                    }
                    // Midpoints need only a sign. The final bracket below still
                    // evaluates all margins to identify simultaneous bindings.
                    let pair = states(mid);
                    let pass = match model.screen(pair.0, pair.1)? {
                        Some(value) => value,
                        None => evaluate(mid, pair)?.minimum() >= 0.,
                    };
                    if pass == was {
                        lo = mid
                    } else {
                        hi = mid
                    }
                }
                let at = lo + (hi - lo) * 0.5;
                // Compare the two bracket ends, never the smallest numeric
                // residual at the midpoint. Several margins may switch together.
                let left = evaluate(lo, states(lo))?.margins;
                let right = evaluate(hi, states(hi))?.margins;
                let ids = left
                    .iter()
                    .zip(right)
                    .enumerate()
                    .filter_map(|(i, (a, b))| ((*a >= 0.) != (b >= 0.)).then_some(i))
                    .collect();
                edges.push((at, pass, ids));
            }
        } else {
            initial = pass
        }
        previous = Some((t, x, y, pass));
    }
    Ok((
        initial,
        edges,
        output.into_iter().map(|x| x.release(env)).collect(),
    ))
}
rustler::init!("Elixir.Orbital.Events.Crosslink.Native");
