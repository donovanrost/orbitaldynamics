//! Immutable local continuations let OTP settle a prefix before a custom callback.
use orbital_estimation_fit::*;
use rustler::{Atom, Encoder, Env, ListIterator, ResourceArc, Term};
use std::sync::Arc;

rustler::atoms! { ok, disabled, invalid, edited, accepted, arithmetic, malformed, invalid_partials, rank_deficient, converged, max_iterations, diverged, next }

struct Prepared(Arc<Problem>);
struct Snapshot(Iteration);
#[rustler::resource_impl]
impl rustler::Resource for Prepared {}
#[rustler::resource_impl]
impl rustler::Resource for Snapshot {}

type Rows = Vec<Vec<f64>>;
type PackedNoise = (
    Rows,
    Option<Vec<f64>>,
    Option<f64>,
    Option<Rows>,
    Option<Rows>,
);
#[derive(rustler::NifTuple)]
struct Setup {
    scales: Vec<f64>,
    force_count: usize,
    prior: Option<(Vec<f64>, Rows, Rows)>,
    observations: Vec<PackedNoise>,
    editing: bool,
    warmup: u64,
    tolerance: f64,
    divergence_limit: u64,
    max_iterations: u64,
}
#[rustler::nif(schedule = "DirtyCpu")]
fn fit_problem(s: Setup) -> ResourceArc<Prepared> {
    let prior = s.prior.map(|(mean, l, r)| Prior {
        mean,
        lower: l.concat(),
        rows: r.concat(),
    });
    let observations = s
        .observations
        .into_iter()
        .map(|(l, d, threshold, t, r)| Noise {
            lower: l.concat(),
            whitening: d.map_or(Whitening::Lower, Whitening::Diagonal),
            threshold,
            raw_transform: t.map(|m| m.concat()),
            raw_lower: r.map(|m| m.concat()),
        })
        .collect();
    ResourceArc::new(Prepared(Arc::new(Problem {
        prior,
        observations,
        scales: s.scales,
        force_count: s.force_count,
        editing: s.editing,
        warmup: s.warmup,
        tolerance: s.tolerance,
        divergence_limit: s.divergence_limit,
        max_iterations: s.max_iterations,
    })))
}

type Start = (
    ResourceArc<Prepared>,
    Vec<f64>,
    Rows,
    Vec<usize>,
    u64,
    Option<(Vec<usize>, f64, f64, u64)>,
);
fn begin(input: Term) -> Result<Iteration, Failure> {
    if let Ok(snapshot) = input.decode::<ResourceArc<Snapshot>>() {
        return Ok(snapshot.0.clone());
    }
    let (p, x, stm, reports, updates, previous): Start =
        input.decode().map_err(|_| Cause::Malformed)?;
    Iteration::begin(
        p.0.clone(),
        Trial {
            x,
            transitions: stm.concat(),
            reports,
            updates,
            previous: previous.map(|(accepted, cost, norm, increases)| Previous {
                accepted,
                cost,
                norm,
                increases,
            }),
        },
    )
}

type Blocks = (Vec<(usize, Rows)>, Rows);
fn push(it: &mut Iteration, input: Term) -> Result<RowOutcome, Failure> {
    if let Ok(a) = input.decode::<Atom>() {
        if a == disabled() {
            return it.push(Evaluation::Disabled);
        }
        if a == invalid() {
            return it.push(Evaluation::Invalid);
        }
        return Err(Cause::Malformed.into());
    }
    let (residual, partials): (Vec<f64>, Term) = input.decode().map_err(|_| Cause::Malformed)?;
    let (blocks, direct);
    let design = if let Ok(slot) = partials.decode::<usize>() {
        Design::Cartesian(slot)
    } else if let Ok((b, d)) = partials.decode::<Blocks>() {
        blocks = b
            .into_iter()
            .map(|(slot, h)| (slot, h.concat()))
            .collect::<Vec<_>>();
        direct = d.concat();
        Design::Blocks {
            blocks: &blocks,
            direct: &direct,
        }
    } else {
        Design::Invalid
    };
    it.push(Evaluation::Measured {
        residual: &residual,
        design,
    })
}
fn failure(env: Env<'_>, e: Failure) -> Term<'_> {
    match e.cause {
        Cause::Overflow(_) => arithmetic().encode(env),
        Cause::RankDeficient => rank_deficient().encode(env),
        Cause::InvalidPartials => (invalid_partials(), e.index).encode(env),
        Cause::Malformed => malformed().encode(env),
    }
}
fn outcome(env: Env<'_>, o: Outcome) -> Term<'_> {
    let decision = match o.decision {
        Decision::Continue => next(),
        Decision::Diverged => diverged(),
        Decision::MaxIterations => max_iterations(),
        Decision::Converged => converged(),
    };
    let u = o
        .uncertainty
        .map(|u| (u.covariance, u.correlation, u.mapped));
    let summary = (
        o.cost,
        o.prior_cost,
        o.wrms,
        o.norm,
        o.accepted,
        o.edited,
        o.invalid,
    );
    (decision, o.state, o.increases, summary, u).encode(env)
}
#[rustler::nif(schedule = "DirtyCpu")]
fn fit_chunk<'a>(env: Env<'a>, start: Term<'a>, rows: ListIterator<'a>, finish: bool) -> Term<'a> {
    let mut it = match begin(start) {
        Ok(i) => i,
        Err(e) => return failure(env, e),
    };
    let mut records = Vec::new();
    for row in rows {
        records.push(match push(&mut it, row) {
            Err(e) => return failure(env, e),
            Ok(RowOutcome::Disabled) => disabled().encode(env),
            Ok(RowOutcome::Invalid) => invalid().encode(env),
            Ok(RowOutcome::Measured {
                edited: is_edited,
                distance,
                raw,
                whitened,
            }) => (
                if is_edited { edited() } else { accepted() },
                distance,
                raw,
                whitened,
            )
                .encode(env),
        });
    }
    let result = if finish {
        match it.finish() {
            Ok(o) => outcome(env, o),
            Err(e) => return failure(env, e),
        }
    } else {
        ResourceArc::new(Snapshot(it)).encode(env)
    };
    (ok(), records, result).encode(env)
}
