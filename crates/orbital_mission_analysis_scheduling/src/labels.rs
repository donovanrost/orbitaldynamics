use super::*;
use std::collections::HashMap;

#[derive(Clone, Copy, Default)]
pub(super) struct Label {
    pub score: Number,
    pub tail: Option<usize>,
}

#[derive(Default)]
pub(super) struct Paths(Vec<(usize, Option<usize>)>);
impl Paths {
    pub fn push(&mut self, prior: Label, index: usize, score: Number) -> Label {
        self.0.push((index, prior.tail));
        Label {
            score,
            tail: Some(self.0.len() - 1),
        }
    }
    pub fn last(&self, label: Label) -> usize {
        self.0[label.tail.unwrap()].0
    }
    pub fn collect(&self, label: Label) -> Vec<usize> {
        let mut cursor = label.tail;
        let mut path = Vec::new();
        while let Some(i) = cursor {
            let (index, prev) = self.0[i];
            path.push(index);
            cursor = prev;
        }
        path.reverse();
        path
    }
}

pub(super) struct Group<'a> {
    pub rows: &'a [Window],
    pub sites: &'a [Site],
    pub policy: Policy,
    pub order: Vec<usize>,
}

impl Group<'_> {
    pub fn solve(&mut self) -> Result<(Vec<usize>, Method), Error> {
        self.order.retain(|&i| {
            let s = self.sites[self.rows[i].site];
            s.demand_s.positive() && s.priority.positive()
        });
        if self.order.len() > 128 {
            return self.sweep(Method::RowLimit);
        }
        self.order.sort_by(|&a, &b| {
            self.rows[a]
                .end_s
                .compare(self.rows[b].end_s)
                .then_with(|| self.rows[a].id.cmp(&self.rows[b].id))
        });
        let mut totals = HashMap::new();
        for &i in &self.order {
            let w = &self.rows[i];
            let (n, sum) = totals.entry(w.site).or_insert((0, Integer(0)));
            *n += 1;
            *sum = sum.add(w.duration(), self.policy.conversion)?;
        }
        let limited: HashMap<_, _> = totals
            .into_iter()
            .filter_map(|(site, (n, sum))| {
                (n > 1 && sum.compare(self.sites[site].demand_s).is_gt()).then_some(site)
            })
            .enumerate()
            .map(|(slot, id)| (id, slot))
            .collect();
        if limited.len() > 8 {
            return self.sweep(Method::SiteLimit);
        }
        match self.exact(&limited)? {
            Some(path) => Ok((path, Method::Exact)),
            None => self.sweep(Method::LabelLimit),
        }
    }

    fn exact(&self, limited: &HashMap<usize, usize>) -> Result<Option<Vec<usize>>, Error> {
        // The bit order follows byte IDs. Compare set bits in ascending order
        // only on ties, including the shorter-prefix rule.
        let mut ids = self.order.clone();
        ids.sort_unstable_by_key(|&i| &self.rows[i].id);
        let mut paths = Paths::default();
        let mut best = Ranked::default();
        let mut ends: Vec<(usize, Frontier)> = Vec::new();
        for &i in &self.order {
            let w = &self.rows[i];
            let bit = 1u128
                << ids
                    .binary_search_by_key(&&w.id, |&j| &self.rows[j].id)
                    .unwrap();
            let site = self.sites[w.site];
            let slot = limited.get(&w.site).copied();
            let mut next = Frontier::new();
            let mut extend = |mut usage: Usage, prior: Ranked| -> Result<bool, Error> {
                let used = slot.map_or(Integer(0), |k| usage[k]);
                let credit = w.duration().min(site.demand_s.sub(used));
                if !credit.positive() {
                    return Ok(true);
                }
                if let Some(k) = slot {
                    usage[k] = used.add(credit, self.policy.conversion)?;
                }
                let score = prior
                    .label
                    .score
                    .add(credit.mul(site.priority), self.policy.conversion)?;
                let mask = prior.mask | bit;
                if let Some(old) = next.get(&usage) {
                    if !old.beaten_by(score, mask) {
                        return Ok(true);
                    }
                } else if next.len() == 256 {
                    return Ok(false);
                }
                let candidate = Ranked {
                    label: paths.push(prior.label, i, score),
                    mask,
                };
                next.insert(usage, candidate);
                Ok(true)
            };
            extend([Integer(0); 8], Ranked::default())?;
            for (j, labels) in ends.iter().rev() {
                if self.policy.ready(&self.rows[*j], w)? {
                    for (&usage, &prior) in labels {
                        if !extend(usage, prior)? {
                            return Ok(None);
                        }
                    }
                }
            }
            for &candidate in next.values() {
                if best.beaten_by(candidate.label.score, candidate.mask) {
                    best = candidate;
                }
            }
            ends.push((i, next));
        }
        Ok(Some(paths.collect(best.label)))
    }
}
type Usage = [Number; 8];
type Frontier = HashMap<Usage, Ranked>;
#[derive(Clone, Copy, Default)]
struct Ranked {
    label: Label,
    mask: u128,
}
impl Ranked {
    fn beaten_by(self, score: Number, mask: u128) -> bool {
        score
            .compare(self.label.score)
            .then_with(|| bits(self.mask).cmp(bits(mask)))
            .is_gt()
    }
}
fn bits(mut mask: u128) -> impl Iterator<Item = u32> {
    std::iter::from_fn(move || {
        if mask == 0 {
            return None;
        }
        let index = mask.trailing_zeros();
        mask &= mask - 1;
        Some(index)
    })
}
