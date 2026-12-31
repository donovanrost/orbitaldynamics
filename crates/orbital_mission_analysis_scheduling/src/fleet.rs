use super::*;
use std::collections::BTreeSet;

/// Eligible source index and count of distinct eligible later assets at the site.
pub fn eligible(rows: &[Window], balances: &Balances) -> Result<Vec<(usize, usize)>, Error> {
    let mut providers: BTreeMap<usize, BTreeSet<&str>> = BTreeMap::new();
    let mut indices = Vec::new();
    if balances.values().any(|b| !budget_valid(b)) {
        return Err(Error::InvalidBudget);
    }
    for (i, w) in rows.iter().enumerate() {
        let budget = balances.get(&w.asset).ok_or(Error::InvalidBudget)?;
        if !budget_valid(&w.costs) {
            return Err(Error::InvalidBudget);
        }
        if affordable(budget, &w.costs) {
            providers.entry(w.site).or_default().insert(&w.asset);
            indices.push(i);
        }
    }
    let mut later = BTreeMap::new();
    for (site, assets) in providers {
        for (n, asset) in assets.into_iter().rev().enumerate() {
            later.insert((site, asset), n);
        }
    }
    Ok(indices
        .into_iter()
        .map(|i| (i, later[&(rows[i].site, rows[i].asset.as_str())]))
        .collect())
}

fn trim(rows: &[Window], sites: &[Site], path: &mut Vec<usize>, budget: &Budget, later: &[usize]) {
    let value = |i: usize| rows[i].duration().mul(sites[rows[i].site].priority);
    path.sort_by(|&a, &b| {
        value(b)
            .compare(value(a))
            .then(later[a].cmp(&later[b]))
            .then_with(|| rows[a].id.cmp(&rows[b].id))
    });
    let fit = |path: &mut Vec<usize>| {
        let mut left = budget.clone();
        path.retain(|&i| reserve(&mut left, &rows[i].costs));
    };
    fit(path);
    // Fractional subtraction can round differently in commitment order.
    path.sort_by(|&a, &b| rows[a].start_s.compare(rows[b].start_s));
    fit(path);
}

/// Schedule one asset's eligible rows. For capacity trimming supply the
/// asset budget and later-provider counts in input order.
pub fn route(
    rows: &[Window],
    sites: &[Site],
    policy: Policy,
    capacity: Option<(&Budget, &[usize])>,
) -> Result<Proposal, Error> {
    validate(rows, sites, policy, None)?;
    if rows.iter().any(|r| r.asset != rows[0].asset) {
        return Err(Error::InvalidGroup);
    }
    if let Some((b, later)) = capacity {
        if later.len() != rows.len()
            || !budget_valid(b)
            || rows.iter().any(|w| !affordable(b, &w.costs))
        {
            return Err(Error::InvalidBudget);
        }
    }
    let (mut path, method) = labels::Group {
        rows,
        sites,
        policy,
        order: (0..rows.len()).collect(),
    }
    .solve()?;
    let before = path.len();
    if let Some((b, later)) = capacity {
        trim(rows, sites, &mut path, b, later)
    }
    let trimmed = before - path.len();
    Proposal::new(rows, sites, policy, path, method, trimmed)
}

/// Advisory fleet result, in joint chronological or asset then chronological order.
#[derive(Debug)]
pub struct Plan {
    pub bookings: Vec<Booking>,
    pub methods: Vec<Method>,
    pub trimmed: usize,
    pub remaining: Vec<Site>,
    pub balances: Option<Balances>,
}

/// Serial composition. Disjoint assets can also be scheduled independently
/// against the same snapshot, publishing only the sites each asset touched.
pub fn plan(
    rows: &[Window],
    sites: &[Site],
    policy: Policy,
    balances: Option<&Balances>,
) -> Result<Plan, Error> {
    validate(rows, sites, policy, balances)?;
    let indices = match balances {
        Some(bs) => eligible(rows, bs)?,
        None => (0..rows.len()).map(|i| (i, 0)).collect(),
    };
    let mut out = Plan {
        bookings: Vec::new(),
        methods: Vec::new(),
        trimmed: 0,
        remaining: sites.to_vec(),
        balances: balances.cloned(),
    };
    if indices.len() <= 12 {
        let p = joint(rows, sites, policy, balances)?;
        out.methods.push(Method::Joint);
        out.remaining = p.remaining;
        out.bookings = p.bookings;
    } else {
        let mut groups = BTreeMap::<_, Vec<_>>::new();
        for (i, n) in indices {
            groups.entry(&rows[i].asset).or_default().push((i, n));
        }
        for (asset, group) in groups {
            let (local, later): (Vec<_>, Vec<_>) =
                group.iter().map(|&(i, n)| (rows[i].clone(), n)).unzip();
            let capacity = balances.map(|bs| (&bs[asset], later.as_slice()));
            let p = route(&local, &out.remaining, policy, capacity)?;
            out.methods.push(p.method);
            out.trimmed += p.trimmed;
            out.remaining = p.remaining;
            out.bookings.extend(p.bookings.into_iter().map(|mut b| {
                b.index = group[b.index].0;
                b
            }));
        }
    }
    if let Some(bs) = &mut out.balances {
        for b in &out.bookings {
            let w = &rows[b.index];
            if !reserve(bs.get_mut(&w.asset).unwrap(), &w.costs) {
                return Err(Error::InvalidBudget);
            }
        }
    }
    Ok(out)
}
