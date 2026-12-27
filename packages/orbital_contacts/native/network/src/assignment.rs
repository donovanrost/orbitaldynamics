use super::*;
use std::cmp::Reverse;
use std::collections::{BTreeSet, BinaryHeap};
use std::sync::Mutex;

type Bounds<'a> = (Binary<'a>, f64, f64);
type Supply<'a> = (Columns<'a>, Columns<'a>);
type Request = (usize, Vec<(f64, f64)>);
type Change = (Key, usize);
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
type Score = (Key, Reverse<usize>, bool);
#[derive(Default)]
struct Pool {
    limit: usize,
    active: BTreeSet<usize>,
    held: Vec<usize>,
}
struct Candidate {
    ends: [usize; 2],
    weight: f64,
    ceiling: f64,
    bounded: bool,
    score: f64,
    until: f64,
    made: Option<f64>,
    delay: f64,
}
struct Sweep {
    changes: Vec<Change>,
    inserted: BinaryHeap<Reverse<Change>>,
    pending: Vec<Request>,
    time: f64,
    pools: Vec<Pool>,
    states: Vec<Candidate>,
    plan: Plan,
    queue: BinaryHeap<Score>,
    bonus: f64,
    ratio: f64,
    penalty: f64,
}
impl Sweep {
    fn enqueue(&mut self, i: usize) {
        let c = &self.states[i];
        if c.made.is_none() && c.score > 0. {
            self.queue.push((Key(c.score), Reverse(i), c.bounded))
        }
    }
    // Only a released terminal or a weaker incumbent can change the
    // eligibility of previously rejected neighbors.
    fn reconsider(&mut self, node: usize) {
        for &i in &self.pools[node].active {
            let c = &self.states[i];
            if c.made.is_none() {
                self.queue.push((Key(c.score), Reverse(i), c.bounded))
            }
        }
    }
    fn release(&mut self, i: usize, t: f64, cause: u8) {
        let c = &mut self.states[i];
        let acquired = c.made.take().unwrap() + c.delay;
        let ends = c.ends;
        if acquired < t {
            self.plan.events.push((Key(acquired), 3, i));
            let link = &mut self.plan.links[i];
            for (rows, out) in link.available.iter().zip(&mut link.assigned) {
                let k = rows.partition_point(|r| r.end <= acquired);
                for s in rows[k..].iter().take_while(|s| s.start < t) {
                    out.push(Segment {
                        start: s.start.max(acquired),
                        end: s.end.min(t),
                        ..*s
                    });
                }
            }
        }
        self.plan.events.push((Key(t), cause, i));
        for node in ends {
            self.pools[node].held.retain(|&x| x != i);
            self.reconsider(node);
        }
    }
    fn update(&mut self, i: usize, t: f64) {
        let link = &self.plan.links[i];
        let c = &mut self.states[i];
        let was_bounded = c.bounded;
        let old = c.score;
        c.score = 0.;
        let k = link.support.partition_point(|w| w.end <= t);
        c.bounded = link
            .support
            .get(k)
            .is_some_and(|w| !w.resolved && w.start <= t);
        if c.bounded {
            c.score = c.ceiling;
            c.until = link.support[component(&link.support, k).1 - 1].end;
            if old == 0. && c.score > 0. {
                for node in c.ends {
                    self.pools[node].active.insert(i);
                }
            }
            self.enqueue(i);
            return;
        }
        for rows in &link.available {
            let k = rows.partition_point(|s| s.end <= t);
            if let Some(s) = rows.get(k).filter(|s| s.start <= t) {
                c.score += s.rate * c.weight
            }
        }
        let ends = c.ends;
        if c.score == 0. {
            for node in ends {
                self.pools[node].active.remove(&i);
            }
            if c.made.is_some() {
                self.release(i, t, 0)
            }
        } else {
            if old == 0. || was_bounded {
                // Find the union of uninterrupted service in either direction.
                let mut cursor = link
                    .available
                    .each_ref()
                    .map(|rows| rows.partition_point(|s| s.end <= t));
                c.until = t;
                loop {
                    let prev = c.until;
                    for (j, rows) in link.available.iter().enumerate() {
                        while let Some(s) = rows.get(cursor[j]).filter(|s| s.start <= c.until) {
                            c.until = c.until.max(s.end);
                            cursor[j] += 1;
                        }
                    }
                    if c.until == prev {
                        break;
                    }
                }
                for node in ends {
                    self.pools[node].active.insert(i);
                }
            }
            if c.made.is_some() && c.score < old {
                for node in ends {
                    self.reconsider(node)
                }
            }
            self.enqueue(i);
        }
    }
    fn victim(&self, node: usize, score: f64) -> Result<Option<usize>, ()> {
        let pool = &self.pools[node];
        if pool.held.len() < pool.limit {
            return Ok(None);
        }
        let &i = pool
            .held
            .iter()
            .min_by_key(|&&i| (Key(self.states[i].score), Reverse(i)))
            .ok_or(())?;
        if score > self.states[i].score * (1. + self.ratio) + self.bonus + self.penalty {
            Ok(Some(i))
        } else {
            Err(())
        }
    }
    // After all changes at t, repeatedly make the highest-key feasible link.
    // A rejected ceiling remains rejected until a release (including remote
    // preemption) or held score drop reconsiders that endpoint. Acquisition
    // only gets harder as time passes within a connected support component.
    fn fill(&mut self, t: f64, batch: usize) {
        let mut postponed = Vec::new();
        while let Some((score, Reverse(i), bounded)) = self.queue.pop() {
            let c = &self.states[i];
            if c.made.is_some()
                || bounded != c.bounded
                || score.0 != c.score
                || t + c.delay >= c.until
            {
                continue;
            }
            let [a, b] = c.ends;
            let (Ok(x), Ok(y)) = (self.victim(a, c.score), self.victim(b, c.score)) else {
                continue;
            };
            if bounded {
                if self.pending.iter().any(|r| r.0 == i) {
                    continue;
                }
                // Avoid speculative work on links that would compete for
                // the same last terminal. Restore their keys before resuming.
                if !self.pending.is_empty()
                    && [a, b].iter().any(|&node| {
                        let pool = &self.pools[node];
                        let free = (pool.limit - pool.held.len()).max(1);
                        self.pending
                            .iter()
                            .filter(|r| self.states[r.0].ends.contains(&node))
                            .count()
                            >= free
                    })
                {
                    postponed.push((score, Reverse(i), bounded));
                    if postponed.len() >= batch.saturating_mul(4) {
                        break;
                    }
                    continue;
                }
                let rows = &self.plan.links[i].support;
                let k = rows.partition_point(|w| w.end <= t);
                let (lo, hi) = component(rows, k);
                self.pending
                    .push((i, rows[lo..hi].iter().map(|w| (w.start, w.end)).collect()));
                if self.pending.len() == batch {
                    break;
                }
                continue;
            }
            // No side effects while a higher bound is awaiting its exact key.
            if !self.pending.is_empty() {
                self.enqueue(i);
                break;
            }
            if let Some(j) = x {
                self.release(j, t, 1)
            }
            if let Some(j) = y.filter(|_| y != x) {
                self.release(j, t, 1)
            }
            self.states[i].made = Some(t);
            self.pools[a].held.push(i);
            self.pools[b].held.push(i);
            self.plan.events.push((Key(t), 2, i));
        }
        self.queue.extend(postponed);
    }

    fn next(&self) -> Option<Change> {
        match (self.changes.last(), self.inserted.peek()) {
            (Some(&a), Some(&Reverse(b))) => Some(a.min(b)),
            (Some(&a), None) => Some(a),
            (None, Some(&Reverse(b))) => Some(b),
            _ => None,
        }
    }

    fn supply(&mut self, rows: Vec<Supply>) -> NifResult<()> {
        if rows.len() != self.pending.len() {
            return Err(Error::BadArg);
        }
        let t = self.time;
        for ((i, _), (ab, ba)) in std::mem::take(&mut self.pending).into_iter().zip(rows) {
            let link = &mut self.plan.links[i];
            let k = link.support.partition_point(|w| w.end <= t);
            let (lo, hi) = component(&link.support, k);
            let start = link.support[lo].start;
            let end = link.support[hi - 1].end;
            for w in &mut link.support[lo..hi] {
                w.resolved = true
            }
            for (out, input) in link.available.iter_mut().zip([ab, ba]) {
                for s in segments(input)? {
                    if s.start < start || s.end > end {
                        return Err(Error::BadArg);
                    }
                    for at in [s.start, s.end] {
                        if at > t && at < end {
                            self.inserted.push(Reverse((Key(at), i)))
                        }
                    }
                    out.push(s);
                }
            }
            self.update(i, t);
        }
        Ok(())
    }
}

fn component(rows: &[Support], k: usize) -> (usize, usize) {
    let mut lo = k;
    let mut hi = k + 1;
    while lo > 0 && rows[lo - 1].end == rows[lo].start {
        lo -= 1
    }
    while hi < rows.len() && rows[hi - 1].end == rows[hi].start {
        hi += 1
    }
    (lo, hi)
}

struct Session(Mutex<Option<Sweep>>);
#[rustler::resource_impl]
impl rustler::Resource for Session {}

#[rustler::nif(schedule = "DirtyCpu")]
fn assign(
    inputs: Vec<Input>,
    capacities: (usize, Vec<usize>),
    policy: (f64, f64, f64, f64, f64),
) -> NifResult<ResourceArc<Session>> {
    let (delay, rf_delay, ratio, bonus, penalty) = policy;
    if ![delay, rf_delay, ratio, bonus, penalty]
        .iter()
        .all(|&x| x >= 0. && x.is_finite())
    {
        return Err(Error::BadArg);
    }
    let (n, limits) = capacities;
    if n > limits.len() {
        return Err(Error::BadArg);
    }
    let mut sweep = Sweep {
        time: 0.,
        changes: Vec::new(),
        inserted: BinaryHeap::new(),
        pending: Vec::new(),
        pools: limits
            .into_iter()
            .map(|limit| Pool {
                limit,
                ..Default::default()
            })
            .collect(),
        plan: Plan {
            links: Vec::new(),
            events: Vec::new(),
            outgoing: vec![vec![]; n],
        },
        states: Vec::new(),
        queue: BinaryHeap::new(),
        ratio,
        bonus,
        penalty,
    };
    let mut changes = Vec::new();
    for (i, ((a, b), (left, right), rf, ab, ba, weight, (buf, x, y))) in
        inputs.into_iter().enumerate()
    {
        if left >= sweep.pools.len()
            || right >= sweep.pools.len()
            || left == right
            || a >= n
            || b >= n
            || a == b
            || weight < 0.
            || !weight.is_finite()
        {
            return Err(Error::BadArg);
        }
        let available = [segments(ab)?, segments(ba)?];
        let nodes = [a, b];
        if !buf.len().is_multiple_of(16)
            || ![x, y].iter().all(|r| r.is_finite() && *r >= 0.)
            || (!buf.is_empty() && (rf || available.iter().any(|r| !r.is_empty())))
        {
            return Err(Error::BadArg);
        }
        let mut support = Vec::with_capacity(buf.len() / 16);
        let mut last = f64::NEG_INFINITY;
        for j in 0..buf.len() / 16 {
            let start = value(&buf, 2 * j);
            let end = value(&buf, 2 * j + 1);
            if !start.is_finite() || !end.is_finite() || start < last || start > end {
                return Err(Error::BadArg);
            }
            // Clipping a refined edge to the grid can leave an empty window.
            if start == end {
                continue;
            }
            if weight > 0. {
                if start == last {
                    changes.pop();
                } else {
                    changes.push((Key(start), i));
                }
                changes.push((Key(end), i));
            }
            support.push(Support {
                start,
                end,
                resolved: false,
            });
            last = end;
        }
        for (d, rows) in available.iter().enumerate() {
            if !rows.is_empty() || !support.is_empty() {
                sweep.plan.outgoing[nodes[d]].push((i, d))
            }
            if weight > 0. {
                for s in rows {
                    changes.push((Key(s.start), i));
                    changes.push((Key(s.end), i));
                }
            }
        }
        sweep.plan.links.push(Link {
            nodes,
            support,
            rf,
            available,
            assigned: Default::default(),
        });
        sweep.states.push(Candidate {
            ends: [left, right],
            score: 0.,
            weight,
            ceiling: x * weight + y * weight,
            bounded: false,
            until: 0.,
            made: None,
            delay: if rf { rf_delay } else { delay },
        });
    }
    changes.sort_unstable_by(|a, b| b.cmp(a));
    changes.dedup();
    sweep.changes = changes;
    Ok(ResourceArc::new(Session(Mutex::new(Some(sweep)))))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn advance(
    session: ResourceArc<Session>,
    rows: Vec<Supply>,
    batch: usize,
) -> NifResult<(Vec<Request>, Option<ResultPlan>)> {
    if batch == 0 {
        return Err(Error::BadArg);
    }
    let mut slot = session.0.lock().map_err(|_| Error::BadArg)?;
    let mut sweep = slot.take().ok_or(Error::BadArg)?;
    sweep.supply(rows)?;
    loop {
        sweep.fill(sweep.time, batch);
        if !sweep.pending.is_empty() {
            let requests = sweep.pending.clone();
            *slot = Some(sweep);
            return Ok((requests, None));
        }
        let Some((time, _)) = sweep.next() else { break };
        sweep.time = time.0;
        while let Some((at, i)) = sweep.next().filter(|x| x.0 == time) {
            if sweep.changes.last() == Some(&(at, i)) {
                sweep.changes.pop();
            }
            while sweep.inserted.peek() == Some(&Reverse((at, i))) {
                sweep.inserted.pop();
            }
            sweep.update(i, time.0);
        }
    }
    let mut plan = sweep.plan;
    plan.events.sort_unstable();
    let count = plan
        .links
        .iter()
        .flat_map(|l| &l.assigned)
        .map(Vec::len)
        .sum();
    let events = plan.events.len();
    Ok((vec![], Some((ResourceArc::new(plan), events, count))))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn unresolved(
    plan: ResourceArc<Plan>,
    a: usize,
    b: usize,
    time: f64,
) -> NifResult<Vec<(usize, usize, f64, f64)>> {
    let mut out = Vec::new();
    for &(i, d) in plan.outgoing.get(a).ok_or(Error::BadArg)? {
        let link = &plan.links[i];
        if link.nodes[1 - d] == b {
            for w in link.support.iter().rev().take_while(|w| w.end > time) {
                if !w.resolved {
                    out.push((i, d, w.start, w.end))
                }
            }
        }
    }
    Ok(out)
}
