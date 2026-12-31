//! Translate one complete physical evaluation per transition.
use orbital_maneuver_design_targeting::{
    self as targeting, Action, Control, Coordinate, Error, Pending, Row, Status, Step, Trial,
};
use rustler::{Encoder, Env, ResourceArc, Term};
rustler::atoms! {lower,upper,evaluate,converged,max_iterations,rank_deficient,bound_stall,line_search_stalled,infeasible_trial,arithmetic,invalid}

struct Request(Box<Pending>);
#[rustler::resource_impl]
impl rustler::Resource for Request {}

type Setup = (Vec<(f64, f64, f64, f64)>, Vec<f64>, u64, Vec<f64>);
type Rows = Vec<(f64, Vec<f64>)>;
fn rows(input: Rows) -> Vec<Row> {
    input
        .into_iter()
        .map(|(residual, gradient)| Row { residual, gradient })
        .collect()
}

#[rustler::nif]
fn start_small(env: Env<'_>, setup: Setup, initial: Rows) -> Term<'_> {
    begin(env, setup, initial)
}
#[rustler::nif(schedule = "DirtyCpu")]
fn start(env: Env<'_>, setup: Setup, initial: Rows) -> Term<'_> {
    begin(env, setup, initial)
}
fn begin(env: Env<'_>, (controls, tolerances, limit, x): Setup, initial: Rows) -> Term<'_> {
    let controls = controls
        .into_iter()
        .map(|(lower, upper, scale, max_step)| Control {
            lower,
            upper,
            scale,
            max_step,
        })
        .collect();
    encode(
        env,
        targeting::start(
            controls,
            tolerances,
            usize::try_from(limit).unwrap_or(usize::MAX),
            x,
            rows(initial),
        ),
    )
}

#[rustler::nif]
fn supply_small(
    env: Env<'_>,
    request: ResourceArc<Request>,
    input: Option<Rows>,
    reportable: bool,
) -> Term<'_> {
    supply_rows(env, request, input, reportable)
}
#[rustler::nif(schedule = "DirtyCpu")]
fn supply(
    env: Env<'_>,
    request: ResourceArc<Request>,
    input: Option<Rows>,
    reportable: bool,
) -> Term<'_> {
    supply_rows(env, request, input, reportable)
}
fn supply_rows(
    env: Env<'_>,
    request: ResourceArc<Request>,
    input: Option<Rows>,
    reportable: bool,
) -> Term<'_> {
    let trial = match input {
        Some(data) => Trial::Evaluated(rows(data)),
        None => Trial::Failed { reportable },
    };
    encode(env, request.0.supply(trial))
}

fn encode(env: Env<'_>, result: Result<Step, Error>) -> Term<'_> {
    let step = match result {
        Ok(s) => s,
        Err(Error::NonFinite) => return arithmetic().encode(env),
        Err(_) => return invalid().encode(env),
    };
    let accepted = step.accepted.map(|a| {
        (
            a.merit,
            a.alpha,
            a.step_norm,
            a.rank,
            a.pivot_ratio,
            a.active,
        )
    });
    let action = match step.action {
        Action::Evaluate(p) => {
            let point: Vec<_> = p
                .coordinates()
                .map(|c| match c {
                    Coordinate::Lower => lower().encode(env),
                    Coordinate::Upper => upper().encode(env),
                    Coordinate::Interior(x) => x.encode(env),
                })
                .collect();
            (evaluate(), ResourceArc::new(Request(p)), point).encode(env)
        }
        Action::Done(status) => match status {
            Status::Converged => converged().encode(env),
            Status::MaxIterations => max_iterations().encode(env),
            Status::RankDeficient { rank, controls } => {
                (rank_deficient(), rank, controls).encode(env)
            }
            Status::BoundStall(active) => (bound_stall(), active).encode(env),
            Status::LineSearchStalled => line_search_stalled().encode(env),
            Status::InfeasibleTrial => infeasible_trial().encode(env),
        },
    };
    (accepted, step.merit, step.counts.evaluations, action).encode(env)
}
rustler::init!("Elixir.Orbital.ManeuverDesign.Native");
