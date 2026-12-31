use orbital_estimation_filter::{
    Decision, Error, Innovation, Input, Projection, Update, Workspace,
};
use rustler::{Atom, Encoder, Env, ListIterator, Term};

rustler::atoms! { design, projected, accepted, edited, arithmetic, dimensions, error }

type Rows = Vec<Vec<f64>>;
#[derive(rustler::NifTuple)]
struct Request {
    mode: Atom,
    state: Vec<f64>,
    factor: Rows,
    h: Rows,
    residual: Vec<f64>,
    noise: Rows,
    threshold: Option<f64>,
    transform: Option<Rows>,
}

fn rectangular(rows: Rows, n: usize, width: usize) -> Result<Vec<f64>, Atom> {
    if rows.len() != n || rows.iter().any(|row| row.len() != width) {
        return Err(dimensions());
    }
    Ok(rows.into_iter().flatten().collect())
}

fn run(work: &mut Workspace, term: Term) -> Result<Update, Atom> {
    let Request {
        mode,
        state,
        factor,
        h,
        residual,
        noise,
        threshold,
        transform,
    } = term.decode().map_err(|_| dimensions())?;
    let n = state.len();
    let m = residual.len();
    let p = factor.first().ok_or_else(dimensions)?.len();
    let factor = rectangular(factor, n, p)?;
    let raw = transform
        .map(|rows| {
            let k = rows.len();
            rectangular(rows, k, m)
        })
        .transpose()?;
    let columns;
    let values;
    let projection = if mode == design() {
        if noise.len() != m || noise.iter().enumerate().any(|(i, row)| row.len() != i + 1) {
            return Err(dimensions());
        }
        columns = rectangular(h, m, n)?;
        values = noise.into_iter().flatten().collect::<Vec<_>>();
        Projection::Design {
            h: &columns,
            noise_lower: &values,
        }
    } else if mode == projected() {
        let q = noise.first().ok_or_else(dimensions)?.len();
        columns = rectangular(h, m, p)?;
        values = rectangular(noise, m, q)?;
        Projection::Projected {
            projected: &columns,
            noise: &values,
        }
    } else {
        return Err(dimensions());
    };
    work.update(Input {
        state: &state,
        factor: &factor,
        columns: p,
        residual: &residual,
        projection,
        raw_transform: raw.as_deref(),
        threshold,
    })
    .map_err(|e| match e {
        Error::Dimensions | Error::NonFinite => dimensions(),
        Error::SingularInnovation | Error::Overflow(_) => arithmetic(),
    })
}

fn rows<'a>(env: Env<'a>, data: &[f64], width: usize) -> Term<'a> {
    data.chunks_exact(width)
        .map(|row| row.encode(env))
        .collect::<Vec<_>>()
        .encode(env)
}

fn diagnostics<'a>(env: Env<'a>, d: &Innovation) -> Term<'a> {
    let m = d.white.len();
    let packed = (0..m)
        .map(|i| {
            let start = i * (i + 1) / 2;
            d.lower[start..=start + i].encode(env)
        })
        .collect::<Vec<_>>();
    (rows(env, &d.covariance, m), packed, &d.white).encode(env)
}

fn output<'a>(env: Env<'a>, update: Update) -> Term<'a> {
    let decision = match update.decision {
        Decision::Edited => edited().encode(env),
        Decision::Accepted { state, factor } => {
            (accepted(), &state, rows(env, &factor, state.len())).encode(env)
        }
    };
    let raw = update
        .raw
        .map(|d| (d.residual.encode(env), diagnostics(env, &d)));
    (
        decision,
        update.nis,
        diagnostics(env, &update.innovation),
        raw,
    )
        .encode(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn filter_update<'a>(env: Env<'a>, item: Term<'a>) -> Term<'a> {
    match run(&mut Workspace::default(), item) {
        Ok(u) => output(env, u),
        Err(reason) => reason.encode(env),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn filter_replay<'a>(env: Env<'a>, items: ListIterator<'a>) -> Term<'a> {
    let mut work = Workspace::default();
    let mut results = Vec::new();
    // Decode lazily so a later malformed item cannot hide an earlier arithmetic failure.
    for (index, item) in items.enumerate() {
        match run(&mut work, item) {
            Ok(u) => results.push(output(env, u)),
            Err(reason) => return (error(), index, reason).encode(env),
        }
    }
    results.encode(env)
}
