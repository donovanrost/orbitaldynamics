use super::*;
use network::{LinkInput, Policy, Service, Step};
use std::num::NonZeroUsize;
use std::sync::Mutex;

type Bounds<'a> = (Binary<'a>, f64, f64);
type Supply<'a> = (Columns<'a>, Columns<'a>);
type Request = (usize, Vec<(f64, f64)>);
type ResultPlan = (ResourceArc<Plan>, usize, usize);
type Input<'a> = (
    (usize, usize),
    (usize, usize),
    bool,
    Columns<'a>,
    Columns<'a>,
    f64,
    Bounds<'a>,
);

struct Session(Mutex<Option<network::Session>>);
#[rustler::resource_impl]
impl rustler::Resource for Session {}

fn decode(((a, b), (left, right), rf, ab, ba, weight, (buf, x, y)): Input) -> NifResult<LinkInput> {
    let rows = [segments(ab)?, segments(ba)?];
    if !buf.len().is_multiple_of(16) || ![x, y].iter().all(|r| r.is_finite() && *r >= 0.) {
        return Err(Error::BadArg);
    }
    let service = if buf.is_empty() {
        Service::Known(rows)
    } else {
        if rows.iter().any(|r| !r.is_empty()) {
            return Err(Error::BadArg);
        }
        let windows = (0..buf.len() / 16)
            .map(|j| (value(&buf, 2 * j), value(&buf, 2 * j + 1)))
            .collect();
        Service::Deferred {
            windows,
            ceilings_bps: [x, y],
        }
    };
    Ok(LinkInput {
        nodes: [a, b],
        pools: [left, right],
        rf,
        weight,
        service,
    })
}

#[rustler::nif(schedule = "DirtyCpu")]
fn assign(
    inputs: Vec<Input>,
    capacities: (usize, Vec<usize>),
    policy: (f64, f64, f64, f64, f64),
) -> NifResult<ResourceArc<Session>> {
    let (acquisition_s, rf_acquisition_s, bonus_ratio, bonus_bps, switch_penalty_bps) = policy;
    // The ground layout has at least one terminal class per node.
    if capacities.0 > capacities.1.len() {
        return Err(Error::BadArg);
    }
    let policy = Policy {
        acquisition_s,
        rf_acquisition_s,
        bonus_ratio,
        bonus_bps,
        switch_penalty_bps,
    };
    let inputs = inputs.into_iter().map(decode).collect::<NifResult<_>>()?;
    let session =
        network::Session::new(capacities.0, capacities.1, inputs, policy).map_err(bad_arg)?;
    Ok(ResourceArc::new(Session(Mutex::new(Some(session)))))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn advance(
    session: ResourceArc<Session>,
    rows: Vec<Supply>,
    batch: usize,
) -> NifResult<(Vec<Request>, Option<ResultPlan>)> {
    let batch = NonZeroUsize::new(batch).ok_or(Error::BadArg)?;
    let mut slot = session.0.lock().map_err(|_| Error::BadArg)?;
    // Column errors consume the session, just like invalid supplied spans.
    let sweep = slot.take().ok_or(Error::BadArg)?;
    let supply = rows
        .into_iter()
        .map(|(ab, ba)| Ok([segments(ab)?, segments(ba)?]))
        .collect::<NifResult<_>>()?;
    match sweep.advance(supply, batch).map_err(bad_arg)? {
        Step::Pending(next) => {
            let requests = next
                .requests()
                .iter()
                .map(|r| (r.link, r.windows.clone()))
                .collect();
            *slot = Some(next);
            Ok((requests, None))
        }
        Step::Complete(plan) => {
            let events = plan.events().len();
            let count = plan.segment_count();
            Ok((vec![], Some((ResourceArc::new(Plan(plan)), events, count))))
        }
    }
}
#[rustler::nif(schedule = "DirtyCpu")]
fn unresolved(
    plan: ResourceArc<Plan>,
    a: usize,
    b: usize,
    time: f64,
) -> NifResult<Vec<(usize, usize, f64, f64)>> {
    Ok(plan
        .0
        .unresolved(a, b, time)
        .map_err(bad_arg)?
        .into_iter()
        .map(|r| (r.link, r.direction as usize, r.start_s, r.end_s))
        .collect())
}
