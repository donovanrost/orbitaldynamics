use super::*;
use std::cmp::Reverse;
use std::collections::{BTreeMap, BTreeSet, BinaryHeap};

type Graph = Vec<BTreeMap<(usize, usize), (usize, f64, f64)>>;
#[derive(Clone, Copy)]
struct Label {
    cost: f64,
    via: usize,
    hops: usize,
    sink: usize,
    link: usize,
}

// Run backwards from all sinks. Negating width makes both objectives
// label-setting minimizations. A settled node never changes its parent.
fn search(graph: &Graph, sinks: &[usize], width: bool, floor: f64, processing: f64) -> Vec<Label> {
    let mut labels = vec![
        Label {
            cost: f64::INFINITY,
            via: 0,
            hops: 0,
            sink: 0,
            link: 0
        };
        graph.len()
    ];
    let mut queue = BinaryHeap::new();
    for &i in sinks {
        let cost = if width { -f64::INFINITY } else { 0. };
        labels[i] = Label {
            cost,
            via: i,
            hops: 0,
            sink: i,
            link: 0,
        };
        queue.push(Reverse((Key(cost), i)));
    }
    while let Some(Reverse((Key(cost), v))) = queue.pop() {
        if cost != labels[v].cost {
            continue;
        }
        for (&(link, _), &(u, rate, light)) in &graph[v] {
            if rate < floor {
                continue;
            }
            let next = if width {
                cost.max(-rate)
            } else {
                cost + light + processing
            };
            if next < labels[u].cost {
                labels[u] = Label {
                    cost: next,
                    via: v,
                    hops: labels[v].hops + 1,
                    sink: labels[v].sink,
                    link,
                };
                queue.push(Reverse((Key(next), u)));
            }
        }
    }
    labels
}

type Output<'a> = (Binary<'a>, Vec<usize>);
#[rustler::nif(schedule = "DirtyCpu")]
fn snapshots<'a>(
    env: Env<'a>,
    plan: ResourceArc<Plan>,
    epochs: Binary,
    sinks: Vec<usize>,
    sources: Vec<usize>,
    options: (bool, f64, bool),
) -> NifResult<Output<'a>> {
    let (widest, processing, path) = options;
    let n = plan.0.node_count();
    let count = epochs.len() / 8;
    if count == 0
        || epochs.len() != count * 8
        || sinks.is_empty()
        || sources.is_empty()
        || sources.iter().chain(&sinks).any(|&i| i >= n)
        || processing < 0.
        || !processing.is_finite()
        || (path && (count != 1 || sources.len() != 1))
    {
        return Err(Error::BadArg);
    }
    let size = count
        .checked_mul(sources.len())
        .and_then(|k| k.checked_mul(32))
        .ok_or(Error::BadArg)?;
    let mut out = OwnedBinary::new(size).ok_or(Error::BadArg)?;
    let mut route = Vec::new();
    let mut graph: Graph = vec![BTreeMap::new(); n];
    let mut changes = BinaryHeap::new();
    for (i, l) in plan.0.links().iter().enumerate() {
        for (d, rows) in Direction::BOTH.iter().map(|&d| l.assigned(d)).enumerate() {
            let j = rows.partition_point(|s| s.end_s <= value(&epochs, 0));
            if let Some(s) = rows.get(j) {
                changes.push(Reverse((Key(s.start_s), i, d, j, true)))
            }
        }
    }
    let mut last = f64::NEG_INFINITY;
    for k in 0..count {
        let t = value(&epochs, k);
        if !t.is_finite() || t < last {
            return Err(Error::BadArg);
        }
        last = t;
        while let Some(&Reverse((Key(at), i, d, j, open))) = changes.peek() {
            if at > t {
                break;
            }
            changes.pop();
            let link = &plan.0.links()[i];
            let edges = &mut graph[link.nodes[1 - d]];
            let rows = link.assigned(Direction::BOTH[d]);
            if open {
                let s = rows[j];
                edges.insert((i, d), (link.nodes[d], s.rate_bps, s.light_s));
                changes.push(Reverse((Key(s.end_s), i, d, j, false)));
            } else {
                edges.remove(&(i, d));
                if let Some(next) = rows.get(j + 1) {
                    changes.push(Reverse((Key(next.start_s), i, d, j + 1, true)))
                }
            }
        }
        let widths = widest.then(|| search(&graph, &sinks, true, 0., processing));
        let threshold = |u: usize| {
            widths.as_ref().map_or(0., |w| {
                if w[u].cost.is_finite() {
                    -w[u].cost
                } else {
                    0.
                }
            })
        };
        let levels: BTreeSet<_> = sources.iter().map(|&u| Key(threshold(u))).collect();
        for Key(floor) in levels {
            let labels = search(&graph, &sinks, false, floor, processing);
            for (j, &u) in sources.iter().enumerate() {
                if threshold(u) != floor {
                    continue;
                }
                let label = labels[u];
                let offset = (k * sources.len() + j) * 32;
                let dst = &mut out[offset..offset + 32];
                let latency = if label.cost.is_finite() {
                    label.cost
                } else {
                    -1.
                };
                dst[..8].copy_from_slice(&latency.to_ne_bytes());
                dst[8..16].copy_from_slice(&floor.to_ne_bytes());
                for (buf, v) in dst[16..]
                    .as_chunks_mut::<4>()
                    .0
                    .iter_mut()
                    .zip([label.via, label.hops, label.sink, label.link])
                {
                    buf.copy_from_slice(&(v as u32).to_ne_bytes());
                }
                if path {
                    let mut node = u;
                    for _ in 0..label.hops {
                        route.push(labels[node].link);
                        node = labels[node].via;
                    }
                }
            }
        }
    }
    Ok((out.release(env), route))
}
