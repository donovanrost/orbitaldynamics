use super::*;

struct Search<'a> {
    rows: &'a [Window],
    policy: Policy,
    order: Vec<usize>,
    best: Vec<usize>,
    best_score: Number,
    path: Vec<usize>,
}

impl Search<'_> {
    fn visit(
        &mut self,
        pos: usize,
        score: Number,
        sites: &mut [Site],
        mut balances: Option<&mut Balances>,
    ) -> Result<(), Error> {
        let Some(&i) = self.order.get(pos) else {
            if score.compare(self.best_score).is_gt()
                || (score.compare(self.best_score).is_eq()
                    && sorted_ids(self.rows, &self.path) < sorted_ids(self.rows, &self.best))
            {
                self.best.clone_from(&self.path);
                self.best_score = score;
            }
            return Ok(());
        };
        self.visit(pos + 1, score, sites, balances.as_deref_mut())?;
        let w = &self.rows[i];
        if let Some(last) = self
            .path
            .iter()
            .rev()
            .map(|&j| &self.rows[j])
            .find(|r| r.asset == w.asset)
        {
            if !self.policy.ready(last, w)? {
                return Ok(());
            }
        }
        let site = sites[w.site];
        let credit = site.demand_s.min(w.duration());
        let prior = if let Some(bs) = balances.as_deref_mut() {
            let mut next = bs[&w.asset].clone();
            if !credit.positive() || !site.priority.positive() || !reserve(&mut next, &w.costs) {
                return Ok(());
            }
            bs.insert(w.asset.clone(), next)
        } else {
            None
        };
        sites[w.site].demand_s = site.demand_s.sub(credit);
        self.path.push(i);
        self.visit(
            pos + 1,
            score.add(credit.mul(site.priority), self.policy.conversion)?,
            sites,
            balances.as_deref_mut(),
        )?;
        self.path.pop();
        sites[w.site] = site;
        if let (Some(bs), Some(old)) = (balances, prior) {
            bs.insert(w.asset.clone(), old);
        }
        Ok(())
    }
}

pub(super) fn solve(
    rows: &[Window],
    sites: &[Site],
    policy: Policy,
    balances: Option<&Balances>,
    mut order: Vec<usize>,
) -> Result<Vec<usize>, Error> {
    if order.len() > 12 {
        return Err(Error::InvalidGroup);
    }
    order.sort_by(|&a, &b| {
        rows[a]
            .start_s
            .compare(rows[b].start_s)
            .then_with(|| rows[a].id.cmp(&rows[b].id))
    });
    let mut search = Search {
        rows,
        policy,
        order,
        best: Vec::new(),
        best_score: Integer(0),
        path: Vec::new(),
    };
    search.visit(
        0,
        Integer(0),
        &mut sites.to_vec(),
        balances.cloned().as_mut(),
    )?;
    Ok(search.best)
}
