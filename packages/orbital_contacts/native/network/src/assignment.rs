use super::*;
use std::cmp::Reverse;
use std::collections::{BTreeSet, BinaryHeap};

type Input<'a> = (usize, usize, bool, Columns<'a>, Columns<'a>, f64);
type Score = (Key, Reverse<usize>);
#[derive(Default)]
struct Pool {
    limit: usize,
    active: BTreeSet<usize>,
    held: Vec<usize>,
}
struct Candidate {
    ends: [usize; 2],
    weight: f64,
    score: f64,
    until: f64,
    made: Option<f64>,
    delay: f64,
}
struct Sweep {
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
            self.queue.push((Key(c.score), Reverse(i)))
        }
    }
    // Only a released terminal or a weaker incumbent can change the
    // eligibility of previously rejected neighbors.
    fn reconsider(&mut self, node: usize) {
        for &i in &self.pools[node].active {
            let c = &self.states[i];
            if c.made.is_none() {
                self.queue.push((Key(c.score), Reverse(i)))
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
        let old = c.score;
        c.score = 0.;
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
            if old == 0. {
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
    fn fill(&mut self, t: f64) {
        while let Some((score, Reverse(i))) = self.queue.pop() {
            let c = &self.states[i];
            if c.made.is_some() || score.0 != c.score || t + c.delay >= c.until {
                continue;
            }
            let [a, b] = c.ends;
            let (Ok(x), Ok(y)) = (self.victim(a, c.score), self.victim(b, c.score)) else {
                continue;
            };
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
    }
}
#[rustler::nif(schedule = "DirtyCpu")]
fn assign(
    inputs: Vec<Input>,
    limits: Vec<(usize, usize)>,
    policy: (f64, f64, f64, f64, f64),
) -> NifResult<(ResourceArc<Plan>, usize, usize)> {
    let (delay, rf_delay, ratio, bonus, penalty) = policy;
    if ![delay, rf_delay, ratio, bonus, penalty]
        .iter()
        .all(|&x| x >= 0. && x.is_finite())
    {
        return Err(Error::BadArg);
    }
    let n = limits.len();
    let mut sweep = Sweep {
        pools: limits
            .into_iter()
            .flat_map(|(a, b)| [a, b])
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
    for (i, (a, b, rf, ab, ba, weight)) in inputs.into_iter().enumerate() {
        if a >= n || b >= n || a == b || weight < 0. || !weight.is_finite() {
            return Err(Error::BadArg);
        }
        let available = [segments(ab)?, segments(ba)?];
        let nodes = [a, b];
        for (d, rows) in available.iter().enumerate() {
            if !rows.is_empty() {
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
            rf,
            available,
            assigned: Default::default(),
        });
        sweep.states.push(Candidate {
            ends: nodes.map(|node| 2 * node + usize::from(rf)),
            score: 0.,
            weight,
            until: 0.,
            made: None,
            delay: if rf { rf_delay } else { delay },
        });
    }
    changes.sort_unstable();
    changes.dedup();
    for group in changes.chunk_by(|a, b| a.0 == b.0) {
        let t = group[0].0 .0;
        for &(_, i) in group {
            sweep.update(i, t)
        }
        sweep.fill(t);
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
    Ok((ResourceArc::new(plan), events, count))
}
