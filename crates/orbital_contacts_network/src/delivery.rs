use super::*;
use std::cmp::Reverse;
use std::collections::{BinaryHeap, HashMap};

type Ledger = HashMap<(usize, usize), Vec<(f64, f64)>>;

#[derive(Clone, Debug, PartialEq)]
pub struct Flow {
    pub source: usize,
    pub sinks: Vec<usize>,
    pub release_s: f64,
    pub bits: u64,
    pub bundle_bits: u64,
    pub deadline_s: f64,
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Hop {
    pub link: usize,
    pub direction: Direction,
    pub start_s: f64,
    pub end_s: f64,
    /// Includes propagation and processing.
    pub arrival_s: f64,
}
#[derive(Debug, PartialEq)]
pub struct Bundle {
    pub bits: u64,
    pub arrival_s: f64,
    pub hops: Vec<Hop>,
}
#[derive(Debug, PartialEq, Eq, Clone, Copy)]
pub enum Status {
    Delivered,
    MissingService,
    Unassigned,
    InsufficientCapacity,
}
#[derive(Debug, PartialEq)]
pub struct ChainOutcome {
    pub status: Status,
    pub hops: Vec<Hop>,
}

/// Mutable, directional reservations for one immutable plan.
pub struct Bookings<'a> {
    plan: &'a Plan,
    book: Ledger,
}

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
    book: &Ledger,
    flow: &Flow,
    bits: u64,
    processing: f64,
) -> Option<(f64, Vec<Hop>)> {
    let Flow {
        source,
        ref sinks,
        release_s: release,
        deadline_s: deadline,
        ..
    } = *flow;
    let mut time = vec![f64::INFINITY; plan.outgoing.len()];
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
        for &(i, d) in &plan.outgoing[u] {
            let l = &plan.links[i];
            let v = l.nodes[1 - d];
            if time[v] <= t {
                continue;
            }
            let busy = book.get(&(i, d)).map_or(&[][..], Vec::as_slice);
            if let Some((start, end, arrival)) =
                transmit(&l.assigned[d], busy, t, bits as f64, deadline.min(time[v]))
            {
                let next = arrival + processing;
                if next < time[v] && next <= deadline {
                    parent[v] = Some((
                        u,
                        Hop {
                            link: i,
                            direction: Direction::BOTH[d],
                            start_s: start,
                            end_s: end,
                            arrival_s: next,
                        },
                    ));
                    time[v] = next;
                    q.push(Reverse((Key(next), v)));
                }
            }
        }
    }
    None
}

impl<'a> Bookings<'a> {
    pub fn new(plan: &'a Plan) -> Self {
        Self {
            plan,
            book: Ledger::new(),
        }
    }
    /// Disjoint (start, end) seconds in chronological order.
    pub fn intervals(&self, link: usize, direction: Direction) -> Result<&[(f64, f64)], Error> {
        if link >= self.plan.links.len() {
            return Err(Error::InvalidQuery);
        }
        Ok(self
            .book
            .get(&(link, direction as usize))
            .map_or(&[], Vec::as_slice))
    }
    /// Validate the entire batch before booking successful bundles in slice
    /// order. For ground parity sort by release, descending priority, then id.
    pub fn deliver(
        &mut self,
        flows: &[Flow],
        processing_s: f64,
    ) -> Result<Vec<Vec<Bundle>>, Error> {
        let processing = processing_s;
        let plan = self.plan;
        let book = &mut self.book;
        let mut results = Vec::new();
        let n = plan.outgoing.len();
        if processing < 0. || !processing.is_finite() {
            return Err(Error::InvalidQuery);
        }
        for flow in flows {
            let Flow {
                source,
                ref sinks,
                release_s: release,
                bits: total,
                bundle_bits: size,
                deadline_s: deadline,
            } = *flow;
            if source >= n
                || sinks.is_empty()
                || sinks.iter().any(|&v| v >= n)
                || size == 0
                || total == 0
                || deadline < release
                || !deadline.is_finite()
                || !release.is_finite()
            {
                return Err(Error::InvalidQuery);
            }
        }
        for flow in flows {
            let total = flow.bits;
            let size = flow.bundle_bits;
            let mut bundles = Vec::new();
            let mut left = total;
            while left > 0 {
                let bits = size.min(left);
                if let Some((arrival, hops)) = earliest(plan, book, flow, bits, processing) {
                    for &Hop {
                        link: i,
                        direction,
                        start_s: start,
                        end_s: end,
                        ..
                    } in &hops
                    {
                        let d = direction as usize;
                        let busy = book.entry((i, d)).or_default();
                        let k = busy.partition_point(|&(s, _)| s < start);
                        busy.insert(k, (start, end));
                    }
                    bundles.push(Bundle {
                        bits,
                        arrival_s: arrival,
                        hops,
                    });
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
}
impl Plan {
    /// Evaluate a declared chain without reserving service. The final hop
    /// must match the supplied link. On missing service, consult
    /// [Plan::unresolved] for skipped windows before concluding absence.
    pub fn chain(
        &self,
        nodes: &[usize],
        ground: Option<usize>,
        release_s: f64,
        bits: u64,
        processing_s: f64,
    ) -> Result<ChainOutcome, Error> {
        let plan = self;
        let release = release_s;
        let processing = processing_s;
        if nodes.len() < 2
            || nodes.iter().any(|&i| i >= plan.outgoing.len())
            || bits == 0
            || !release.is_finite()
            || processing < 0.
            || !processing.is_finite()
        {
            return Err(Error::InvalidQuery);
        }
        let mut t = release;
        let mut hops = Vec::new();
        for (j, pair) in nodes.windows(2).enumerate() {
            let mut reason = Status::MissingService;
            let mut best = f64::INFINITY;
            let mut hop = None;
            let last = j + 2 == nodes.len();
            for &(i, d) in &plan.outgoing[pair[0]] {
                let l = &plan.links[i];
                if l.nodes[1 - d] != pair[1] || (!last && l.rf) || (last && Some(i) != ground) {
                    continue;
                }
                if l.available[d].last().is_none_or(|s| s.end_s <= t) {
                    continue;
                }
                if reason == Status::MissingService {
                    reason = Status::Unassigned;
                }
                if l.assigned[d].last().is_none_or(|s| s.end_s <= t) {
                    continue;
                }
                reason = Status::InsufficientCapacity;
                if let Some((start, end, arrival)) =
                    transmit(&l.assigned[d], &[], t, bits as f64, best)
                {
                    if arrival < best {
                        best = arrival;
                        hop = Some(Hop {
                            link: i,
                            direction: Direction::BOTH[d],
                            start_s: start,
                            end_s: end,
                            arrival_s: arrival + processing,
                        });
                    }
                }
            }
            if let Some(h) = hop {
                t = h.arrival_s;
                hops.push(h)
            } else {
                return Ok(ChainOutcome {
                    status: reason,
                    hops,
                });
            }
        }
        Ok(ChainOutcome {
            status: Status::Delivered,
            hops,
        })
    }
}
