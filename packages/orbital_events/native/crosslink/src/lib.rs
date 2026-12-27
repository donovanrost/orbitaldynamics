mod fleet;
mod geometry;
mod grid;
mod model;
mod station;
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
    a: Track<'a>,
    b: Track<'a>,
    table: Table<'a>,
    columns: Vec<usize>,
    tol: f64,
) -> NifResult<Output<'a>> {
    let n = a.0.len() / 56;
    if n < 2
        || b.0.len() != a.0.len()
        || columns.len() > 47
        || columns.iter().any(|i| *i >= 47)
        || tol <= 0.
    {
        return Err(Error::BadArg);
    }
    let mut output = columns
        .iter()
        .map(|_| OwnedBinary::new(n * 8).ok_or(Error::BadArg))
        .collect::<NifResult<Vec<_>>>()?;
    let search = Search {
        model,
        a,
        b,
        table,
        tol,
    };
    let (initial, edges) = search.run(0..n, &columns, &mut output, true)?;
    Ok((
        initial,
        edges,
        output.into_iter().map(|x| x.release(env)).collect(),
    ))
}

struct Search<'a> {
    model: Model,
    a: Track<'a>,
    b: Track<'a>,
    table: Table<'a>,
    tol: f64,
}

impl Search<'_> {
    fn run(
        &self,
        range: std::ops::Range<usize>,
        columns: &[usize],
        output: &mut [OwnedBinary],
        bindings: bool,
    ) -> NifResult<(bool, Vec<Edge>)> {
        let (model, a, b, table, tol) = (&self.model, self.a, self.b, self.table, self.tol);
        sky(table, read(&a.0, 7 * range.start))?;
        sky(table, read(&a.0, 7 * (range.end - 1)))?;
        let mask = columns.iter().fold(0u64, |m, i| m | (1 << i));
        let mut edges = Vec::new();
        let mut previous = None;
        let mut initial = false;
        for i in range {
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
                for (buffer, j) in output.iter_mut().zip(columns) {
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
                    let ids = if bindings {
                        let left = evaluate(lo, states(lo))?.margins;
                        let right = evaluate(hi, states(hi))?.margins;
                        left.iter()
                            .zip(right)
                            .enumerate()
                            .filter_map(|(i, (a, b))| ((*a >= 0.) != (b >= 0.)).then_some(i))
                            .collect()
                    } else {
                        Vec::new()
                    };
                    edges.push((at, pass, ids));
                }
            } else {
                initial = pass
            }
            previous = Some((t, x, y, pass));
        }
        Ok((initial, edges))
    }
}

// A single dirty call handles all the padded runs of a pair. Assignment
// needs exactly the same sign changes, but no boundary attribution.
#[rustler::nif(schedule = "DirtyCpu")]
fn intervals<'a>(
    env: Env<'a>,
    model: Model,
    a: Track<'a>,
    b: Track<'a>,
    table: Table<'a>,
    runs: Vec<(usize, usize)>,
    tol: f64,
) -> NifResult<Binary<'a>> {
    let n = a.0.len() / 56;
    if b.0.len() != a.0.len() || tol <= 0. {
        return Err(Error::BadArg);
    }
    let search = Search {
        model,
        a,
        b,
        table,
        tol,
    };
    let mut times = Vec::new();
    for (start, end) in runs {
        if end > n || end.saturating_sub(start) < 2 {
            return Err(Error::BadArg);
        }
        let (initial, edges) = search.run(start..end, &[], &mut [], false)?;
        if initial {
            times.push(read(&a.0, start * 7))
        }
        times.extend(edges.into_iter().map(|e| e.0));
        if times.len() % 2 == 1 {
            times.push(read(&a.0, (end - 1) * 7))
        }
    }
    let mut buf = OwnedBinary::new(times.len() * 8).ok_or(Error::BadArg)?;
    for (dst, time) in buf.as_chunks_mut::<8>().0.iter_mut().zip(times) {
        dst.copy_from_slice(&time.to_ne_bytes())
    }
    Ok(buf.release(env))
}
rustler::init!("Elixir.Orbital.Events.Crosslink.Native");
