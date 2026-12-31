use super::*;
use std::cmp::Reverse;
use std::collections::{BinaryHeap, HashMap};

type Bookings = HashMap<(usize, usize), Vec<(f64, f64)>>;
type Hop = (usize, usize, f64, f64, f64);
type Flow = (usize, Vec<usize>, f64, u64, u64, f64);
type Bundle = (u64, f64, Vec<Hop>);

// Evaluate the first feasible departure in every rate segment and after
// every reservation. Waiting can improve arrival when light time decreases.
// Within a segment a later departure cannot finish earlier or lower the
// maximum light time encountered by the bundle.
fn transmit(
    rows: &[Segment],
    busy: &[(f64, f64)],
    ready: f64,
    bits: f64,
    limit: f64,
) -> Option<(f64, f64, f64)> {
    let mut best = None;
    let mut bound = limit;
    let mut cursor = ready;
    let mut k = busy.partition_point(|&(_, e)| e <= ready);
    while cursor <= bound {
        let stop = busy.get(k).map_or(bound, |&(s, _)| s.min(bound));
        let first = rows.partition_point(|s| s.end_s <= cursor);
        if first == rows.len() {
            break;
        }
        for (i, row) in rows.iter().enumerate().skip(first) {
            let start = cursor.max(row.start_s);
            if start >= stop || start >= bound {
                break;
            }
            let mut remaining = bits;
            let mut t = start;
            let mut light = 0f64;
            for s in &rows[i..] {
                if s.start_s > t || t >= stop || t >= bound {
                    break;
                }
                light = light.max(s.light_s);
                let end = s.end_s.min(stop);
                let capacity = (end - t) * s.rate_bps;
                if remaining <= capacity {
                    let finish = (t + remaining / s.rate_bps).min(end);
                    let arrival = finish + light;
                    if finish > start && (arrival < bound || (best.is_none() && arrival == bound)) {
                        best = Some((start, finish, arrival));
                        bound = arrival;
                    }
                    break;
                }
                remaining -= capacity;
                t = end;
            }
        }
        let Some(&(_, end)) = busy.get(k) else { break };
        cursor = end;
        k += 1;
    }
    best
}

fn earliest(
    plan: &Plan,
    book: &Bookings,
    flow: &Flow,
    bits: u64,
    processing: f64,
) -> Option<(f64, Vec<Hop>)> {
    let &(source, ref sinks, release, _, _, deadline) = flow;
    let mut time = vec![f64::INFINITY; plan.0.node_count()];
    let mut parent = vec![None; time.len()];
    let mut q = BinaryHeap::new();
    time[source] = release;
    q.push(Reverse((Key(release), source)));
    while let Some(Reverse((Key(t), u))) = q.pop() {
        if t != time[u] {
            continue;
        }
        if sinks.contains(&u) {
            let mut hops = Vec::new();
            let mut node = u;
            while let Some((prev, hop)) = parent[node] {
                hops.push(hop);
                node = prev;
            }
            hops.reverse();
            return Some((t, hops));
        }
        for &(i, d) in plan.0.outgoing(u).unwrap() {
            let l = &plan.0.links()[i];
            let v = l.nodes[1 - d];
            if time[v] <= t {
                continue;
            }
            let busy = book.get(&(i, d)).map_or(&[][..], Vec::as_slice);
            if let Some((start, end, arrival)) = transmit(
                l.assigned(Direction::BOTH[d]),
                busy,
                t,
                bits as f64,
                deadline.min(time[v]),
            ) {
                let next = arrival + processing;
                if next < time[v] && next <= deadline {
                    parent[v] = Some((u, (i, d, start, end, next)));
                    time[v] = next;
                    q.push(Reverse((Key(next), v)));
                }
            }
        }
    }
    None
}

#[rustler::nif(schedule = "DirtyCpu")]
fn deliver(
    plan: ResourceArc<Plan>,
    flows: Vec<Flow>,
    processing: f64,
) -> NifResult<Vec<Vec<Bundle>>> {
    let mut book = Bookings::new();
    let mut results = Vec::new();
    let n = plan.0.node_count();
    if processing < 0. || !processing.is_finite() {
        return Err(Error::BadArg);
    }
    for flow in flows {
        let (source, ref sinks, release, total, size, deadline) = flow;
        if source >= n
            || sinks.is_empty()
            || sinks.iter().any(|&v| v >= n)
            || size == 0
            || total == 0
            || deadline < release
            || !deadline.is_finite()
            || !release.is_finite()
        {
            return Err(Error::BadArg);
        }
        let mut bundles = Vec::new();
        let mut left = total;
        while left > 0 {
            let bits = size.min(left);
            if let Some((arrival, hops)) = earliest(&plan, &book, &flow, bits, processing) {
                for &(i, d, start, end, _) in &hops {
                    let busy = book.entry((i, d)).or_default();
                    let k = busy.partition_point(|&(s, _)| s < start);
                    busy.insert(k, (start, end));
                }
                bundles.push((bits, arrival, hops));
                left -= bits;
            } else {
                // Repeating an identical failed bundle changes no reservation.
                left %= bits;
            }
        }
        results.push(bundles);
    }
    Ok(results)
}

// Independent declared-chain evaluation. The final hop must be the exact
// named downlink. A failed hop carries a reason, never a synthetic latency.
#[rustler::nif(schedule = "DirtyCpu")]
fn chain(
    plan: ResourceArc<Plan>,
    nodes: Vec<usize>,
    ground: usize,
    release: f64,
    bits: u64,
    processing: f64,
) -> NifResult<(u8, Vec<Hop>)> {
    if nodes.len() < 2
        || nodes.iter().any(|&i| i >= plan.0.node_count())
        || bits == 0
        || !release.is_finite()
        || processing < 0.
        || !processing.is_finite()
    {
        return Err(Error::BadArg);
    }
    let mut t = release;
    let mut hops = Vec::new();
    for (j, pair) in nodes.windows(2).enumerate() {
        let mut reason = 1;
        let mut best = f64::INFINITY;
        let mut hop = None;
        let last = j + 2 == nodes.len();
        for &(i, d) in plan.0.outgoing(pair[0]).unwrap() {
            let l = &plan.0.links()[i];
            if l.nodes[1 - d] != pair[1] || (!last && l.rf) || (last && i != ground) {
                continue;
            }
            if l.available(Direction::BOTH[d])
                .last()
                .is_none_or(|s| s.end_s <= t)
            {
                continue;
            }
            reason = reason.max(2);
            if l.assigned(Direction::BOTH[d])
                .last()
                .is_none_or(|s| s.end_s <= t)
            {
                continue;
            }
            reason = 3;
            if let Some((start, end, arrival)) =
                transmit(l.assigned(Direction::BOTH[d]), &[], t, bits as f64, best)
            {
                if arrival < best {
                    best = arrival;
                    hop = Some((i, d, start, end, arrival + processing));
                }
            }
        }
        if let Some(h) = hop {
            t = h.4;
            hops.push(h)
        } else {
            return Ok((reason, hops));
        }
    }
    Ok((0, hops))
}
