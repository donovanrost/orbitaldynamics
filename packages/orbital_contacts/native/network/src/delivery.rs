use super::*;
use network::{Bookings, Status};

type Hop = (usize, usize, f64, f64, f64);
type Flow = (usize, Vec<usize>, f64, u64, u64, f64);
type Bundle = (u64, f64, Vec<Hop>);

fn evidence(hops: Vec<network::Hop>) -> Vec<Hop> {
    hops.into_iter()
        .map(|h| {
            (
                h.link,
                h.direction as usize,
                h.start_s,
                h.end_s,
                h.arrival_s,
            )
        })
        .collect()
}

#[rustler::nif(schedule = "DirtyCpu")]
fn deliver(
    plan: ResourceArc<Plan>,
    flows: Vec<Flow>,
    processing: f64,
) -> NifResult<Vec<Vec<Bundle>>> {
    let flows: Vec<_> = flows
        .into_iter()
        .map(
            |(source, sinks, release_s, bits, bundle_bits, deadline_s)| network::Flow {
                source,
                sinks,
                release_s,
                bits,
                bundle_bits,
                deadline_s,
            },
        )
        .collect();
    let rows = Bookings::new(&plan.0)
        .deliver(&flows, processing)
        .map_err(bad_arg)?;
    Ok(rows
        .into_iter()
        .map(|bundles| {
            bundles
                .into_iter()
                .map(|b| (b.bits, b.arrival_s, evidence(b.hops)))
                .collect()
        })
        .collect())
}
#[rustler::nif(schedule = "DirtyCpu")]
fn chain(
    plan: ResourceArc<Plan>,
    nodes: Vec<usize>,
    ground: usize,
    release: f64,
    bits: u64,
    processing: f64,
) -> NifResult<(u8, Vec<Hop>)> {
    let ground = (ground < plan.0.links().len()).then_some(ground);
    let result = plan
        .0
        .chain(&nodes, ground, release, bits, processing)
        .map_err(bad_arg)?;
    let code = match result.status {
        Status::Delivered => 0,
        Status::MissingService => 1,
        Status::Unassigned => 2,
        Status::InsufficientCapacity => 3,
    };
    Ok((code, evidence(result.hops)))
}
