use super::*;
use std::cmp::Reverse;
use std::collections::{BTreeSet, BinaryHeap};
use std::num::NonZeroUsize;

pub type Duplex = [Vec<Segment>; 2];
pub enum Service {
    Known(Duplex),
    /// Ordered (start, end) seconds. Each ceiling must bound the corresponding rate.
    Deferred {
        windows: Vec<(f64, f64)>,
        ceilings_bps: [f64; 2],
    },
}
pub struct LinkInput {
    pub nodes: [usize; 2],
    pub pools: [usize; 2],
    pub rf: bool,
    pub weight: f64,
    pub service: Service,
}
#[derive(Debug, Default, Clone, Copy)]
pub struct Policy {
    pub acquisition_s: f64,
    pub rf_acquisition_s: f64,
    pub bonus_ratio: f64,
    pub bonus_bps: f64,
    pub switch_penalty_bps: f64,
}
#[derive(Debug, PartialEq)]
pub struct Request {
    pub link: usize,
    pub windows: Vec<(f64, f64)>,
}
pub enum Step {
    Pending(Session),
    Complete(Plan),
}
type Change = (Key, usize);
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
/// A single-use sweep. Supply each connected component in request order.
pub struct Session {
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
impl Session {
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
    fn release(&mut self, i: usize, t: f64, cause: EventKind) {
        let c = &mut self.states[i];
        let acquired = c.made.take().unwrap() + c.delay;
        let ends = c.ends;
        if acquired < t {
            self.plan.events.push(Event {
                time_s: acquired,
                kind: EventKind::Acquired,
                link: i,
            });
            let link = &mut self.plan.links[i];
            for (rows, out) in link.available.iter().zip(&mut link.assigned) {
                let k = rows.partition_point(|r| r.end_s <= acquired);
                for s in rows[k..].iter().take_while(|s| s.start_s < t) {
                    out.push(Segment {
                        start_s: s.start_s.max(acquired),
                        end_s: s.end_s.min(t),
                        ..*s
                    });
                }
            }
        }
        self.plan.events.push(Event {
            time_s: t,
            kind: cause,
            link: i,
        });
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
            let k = rows.partition_point(|s| s.end_s <= t);
            if let Some(s) = rows.get(k).filter(|s| s.start_s <= t) {
                c.score += s.rate_bps * c.weight
            }
        }
        let ends = c.ends;
        if c.score == 0. {
            for node in ends {
                self.pools[node].active.remove(&i);
            }
            if c.made.is_some() {
                self.release(i, t, EventKind::ServiceEnd)
            }
        } else {
            if old == 0. || was_bounded {
                // Find the union of uninterrupted service in either direction.
                let mut cursor = link
                    .available
                    .each_ref()
                    .map(|rows| rows.partition_point(|s| s.end_s <= t));
                c.until = t;
                loop {
                    let prev = c.until;
                    for (j, rows) in link.available.iter().enumerate() {
                        while let Some(s) = rows.get(cursor[j]).filter(|s| s.start_s <= c.until) {
                            c.until = c.until.max(s.end_s);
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
                if self.pending.iter().any(|r| r.link == i) {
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
                            .filter(|r| self.states[r.link].ends.contains(&node))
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
                self.pending.push(Request {
                    link: i,
                    windows: rows[lo..hi].iter().map(|w| (w.start, w.end)).collect(),
                });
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
                self.release(j, t, EventKind::Preempted)
            }
            if let Some(j) = y.filter(|_| y != x) {
                self.release(j, t, EventKind::Preempted)
            }
            self.states[i].made = Some(t);
            self.pools[a].held.push(i);
            self.pools[b].held.push(i);
            self.plan.events.push(Event {
                time_s: t,
                kind: EventKind::Selected,
                link: i,
            });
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

    fn supply(&mut self, rows: Vec<Duplex>) -> Result<(), Error> {
        if rows.len() != self.pending.len() {
            return Err(Error::InvalidSupply);
        }
        let t = self.time;
        for (Request { link: i, .. }, [ab, ba]) in
            std::mem::take(&mut self.pending).into_iter().zip(rows)
        {
            let link = &mut self.plan.links[i];
            let k = link.support.partition_point(|w| w.end <= t);
            let (lo, hi) = component(&link.support, k);
            let start = link.support[lo].start;
            let end = link.support[hi - 1].end;
            for w in &mut link.support[lo..hi] {
                w.resolved = true
            }
            for (out, input) in link.available.iter_mut().zip([ab, ba]) {
                segment::validate(&input)?;
                for s in input {
                    if s.start_s < start || s.end_s > end {
                        return Err(Error::InvalidSupply);
                    }
                    for at in [s.start_s, s.end_s] {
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

impl Session {
    pub fn new(
        n: usize,
        limits: Vec<usize>,
        inputs: Vec<LinkInput>,
        policy: Policy,
    ) -> Result<Self, Error> {
        let Policy {
            acquisition_s: delay,
            rf_acquisition_s: rf_delay,
            bonus_ratio: ratio,
            bonus_bps: bonus,
            switch_penalty_bps: penalty,
        } = policy;
        if ![delay, rf_delay, ratio, bonus, penalty]
            .iter()
            .all(|&x| x >= 0. && x.is_finite())
        {
            return Err(Error::InvalidPolicy);
        }

        if n > limits.len() {
            return Err(Error::InvalidLink);
        }
        let mut sweep = Self {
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
                segment_count: 0,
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

        for (
            i,
            LinkInput {
                nodes: [a, b],
                pools: [left, right],
                rf,
                weight,
                service,
            },
        ) in inputs.into_iter().enumerate()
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
                return Err(Error::InvalidLink);
            }

            let nodes = [a, b];
            let (available, windows, [x, y]) = match service {
                Service::Known(rows) => {
                    for run in &rows {
                        segment::validate(run)?;
                    }
                    (rows, vec![], [0.; 2])
                }
                Service::Deferred {
                    windows,
                    ceilings_bps,
                } => {
                    if rf || ceilings_bps.iter().any(|r| !r.is_finite() || *r < 0.) {
                        return Err(Error::InvalidLink);
                    }
                    (Default::default(), windows, ceilings_bps)
                }
            };
            let mut support = Vec::with_capacity(windows.len());
            let mut last = f64::NEG_INFINITY;
            for (start, end) in windows {
                if !start.is_finite() || !end.is_finite() || start < last || start > end {
                    return Err(Error::InvalidLink);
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
                        changes.push((Key(s.start_s), i));
                        changes.push((Key(s.end_s), i));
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

        Ok(sweep)
    }
    pub fn requests(&self) -> &[Request] {
        &self.pending
    }
    /// Start with an empty supply. Every error consumes the session.
    pub fn advance(mut self, rows: Vec<Duplex>, batch: NonZeroUsize) -> Result<Step, Error> {
        let batch = batch.get();
        self.supply(rows)?;
        loop {
            self.fill(self.time, batch);
            if !self.pending.is_empty() {
                return Ok(Step::Pending(self));
            }
            let Some((time, _)) = self.next() else { break };
            self.time = time.0;
            while let Some((at, i)) = self.next().filter(|x| x.0 == time) {
                if self.changes.last() == Some(&(at, i)) {
                    self.changes.pop();
                }
                while self.inserted.peek() == Some(&Reverse((at, i))) {
                    self.inserted.pop();
                }
                self.update(i, time.0);
            }
        }

        self.plan.finish();
        Ok(Step::Complete(self.plan))
    }
}
