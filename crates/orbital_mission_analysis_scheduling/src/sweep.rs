use super::labels::{Group, Label, Paths};
use super::*;
use std::rc::Rc;

// Persistent binary tree over site indexes. An extension copies only
// the branch to the current site. Expired alternatives release their trees.
#[derive(Default)]
struct Node {
    children: [Option<Rc<Node>>; 2],
    value: Number,
}
type Usage = Option<Rc<Node>>;
fn used(mut node: &Usage, index: usize, mut size: usize) -> Number {
    while let Some(n) = node {
        if size == 1 {
            return n.value;
        }
        size /= 2;
        node = &n.children[usize::from(index & size != 0)];
    }
    Integer(0)
}
fn updated(node: &Usage, index: usize, size: usize, value: Number) -> Rc<Node> {
    let mut children = node
        .as_ref()
        .map(|n| n.children.clone())
        .unwrap_or_default();
    if size > 1 {
        let side = usize::from(index & (size / 2) != 0);
        children[side] = Some(updated(&children[side], index, size / 2, value));
    }
    Rc::new(Node { children, value })
}
#[derive(Clone, Default)]
struct Alternative {
    label: Label,
    usage: Usage,
}
type Beam = Vec<Alternative>;

fn top(paths: &Paths, beam: &mut Beam) {
    beam.sort_by(|a, b| b.label.score.compare(a.label.score));
    let mut seen = Vec::with_capacity(4);
    beam.retain(|a| {
        let key = (a.label.score, paths.last(a.label));
        if seen.len() == 4 || seen.contains(&key) {
            return false;
        }
        seen.push(key);
        true
    });
}

impl Group<'_> {
    pub fn sweep(&self, reason: Method) -> Result<(Vec<usize>, Method), Error> {
        let mut events = Vec::with_capacity(3 * self.order.len());
        for &i in &self.order {
            let w = &self.rows[i];
            events.push((w.start_s, 2, i));
            events.push((
                w.end_s
                    .add(self.policy.separation_s, self.policy.conversion)?,
                0,
                i,
            ));
            events.push((
                w.end_s.add(self.policy.change(), self.policy.conversion)?,
                1,
                i,
            ));
        }
        events.sort_unstable_by(|&(t, k, i), &(u, l, j)| {
            t.compare(u)
                .then(k.cmp(&l))
                .then_with(|| self.rows[i].id.cmp(&self.rows[j].id))
        });
        let mut pending = BTreeMap::<usize, Beam>::new();
        let mut local = vec![Beam::new(); self.sites.len()];
        let mut global = Beam::new();
        let mut paths = Paths::default();
        let mut best = Label::default();
        let size = self.sites.len().next_power_of_two();
        for (_, kind, i) in events {
            let w = &self.rows[i];
            let site = self.sites[w.site];
            let nearby = &mut local[w.site];
            match kind {
                0 => {
                    nearby.extend_from_slice(&pending[&i]);
                    top(&paths, nearby);
                }
                1 => {
                    global.extend(pending.remove(&i).unwrap());
                    top(&paths, &mut global);
                }
                _ => {
                    let mut beam = Beam::new();
                    let empty = Alternative::default();
                    for prior in std::iter::once(&empty).chain(nearby.iter()).chain(&global) {
                        let old = used(&prior.usage, w.site, size);
                        let credit = w.duration().min(site.demand_s.sub(old));
                        if !credit.positive() {
                            continue;
                        }
                        let score = prior
                            .label
                            .score
                            .add(credit.mul(site.priority), self.policy.conversion)?;
                        let total = old.add(credit, self.policy.conversion)?;
                        let usage = Some(updated(&prior.usage, w.site, size, total));
                        beam.push(Alternative {
                            label: paths.push(prior.label, i, score),
                            usage,
                        });
                    }
                    top(&paths, &mut beam);
                    if let Some(a) = beam.first() {
                        if a.label.score.compare(best.score).is_gt() {
                            best = a.label
                        }
                    }
                    pending.insert(i, beam);
                }
            }
        }
        Ok((paths.collect(best), reason))
    }
}
