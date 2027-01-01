//! Fixed-window scheduling with shared, capped service in seconds.
//! Each call is pure. Caller-owned tables define site indexes and asset IDs.
//! A proposal confers no reservation or authority to execute work.
mod number;
pub use number::{Conversion, Number};
use std::collections::{BTreeMap, HashSet};
use Number::Integer;

pub type Budget = BTreeMap<String, f64>;
pub type Balances = BTreeMap<String, Budget>;
const TIME: i128 = 1_000_000_000_000;
const VALUE: i128 = 1_000_000_000_000_000;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Site {
    pub demand_s: Number,
    pub priority: Number,
}

#[derive(Debug, Clone)]
pub struct Window {
    pub id: String,
    pub asset: String,
    pub site: usize,
    pub start_s: Number,
    pub end_s: Number,
    /// Assigned service in seconds, independent of epoch subtraction.
    pub credit: Option<Number>,
    pub costs: Budget,
}

impl Window {
    fn duration(&self) -> Number {
        self.credit.unwrap_or_else(|| self.end_s.sub(self.start_s))
    }
}

#[derive(Clone, Copy, Debug, Default)]
pub struct Policy {
    pub separation_s: Number,
    pub site_change_s: Number,
    pub conversion: Conversion,
}
impl Default for Number {
    fn default() -> Self {
        Integer(0)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Error {
    InvalidSite,
    InvalidWindow,
    DuplicateId,
    InvalidBudget,
    InvalidGap,
    InvalidGroup,
    Overflow,
    Stale,
    InvalidAcceptance,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidSite => f.write_str("invalid site"),
            Self::InvalidWindow => f.write_str("invalid scheduling window"),
            Self::DuplicateId => f.write_str("duplicate scheduling identifier"),
            Self::InvalidBudget => f.write_str("invalid scheduling budget"),
            Self::InvalidGap => f.write_str("invalid scheduling gap"),
            Self::InvalidGroup => f.write_str("invalid scheduling group"),
            Self::Overflow => f.write_str("scheduling arithmetic overflow"),
            Self::Stale => f.write_str("stale scheduling state"),
            Self::InvalidAcceptance => f.write_str("invalid acceptance"),
        }
    }
}

impl core::error::Error for Error {}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Method {
    Joint,
    Exact,
    RowLimit,
    SiteLimit,
    LabelLimit,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Debit {
    pub site: usize,
    pub seconds: Number,
}

/// Subtract actual service in caller order, saturating at zero.
/// Failed batches never modify the caller's ledger.
pub fn debit(sites: &[Site], accepted: &[Debit]) -> Result<Vec<Site>, Error> {
    check_sites(sites)?;
    let mut next = sites.to_vec();
    for d in accepted {
        if !d.seconds.valid(0, 2 * TIME) {
            return Err(Error::InvalidAcceptance);
        }
        let site = next.get_mut(d.site).ok_or(Error::InvalidSite)?;
        site.demand_s = Integer(0).max(site.demand_s.sub(d.seconds));
    }
    Ok(next)
}

fn check_sites(sites: &[Site]) -> Result<(), Error> {
    if sites
        .iter()
        .any(|s| !s.demand_s.valid(0, TIME) || !s.priority.valid(0, VALUE))
    {
        Err(Error::InvalidSite)
    } else {
        Ok(())
    }
}
fn budget_valid(b: &Budget) -> bool {
    b.iter()
        .all(|(id, x)| !id.is_empty() && (0.0..=VALUE as f64).contains(x))
}
fn validate(
    rows: &[Window],
    sites: &[Site],
    policy: Policy,
    balances: Option<&Balances>,
) -> Result<(), Error> {
    check_sites(sites)?;
    if !policy.separation_s.valid(0, TIME) || !policy.site_change_s.valid(0, TIME) {
        return Err(Error::InvalidGap);
    }
    if balances.is_some_and(|bs| bs.values().any(|b| !budget_valid(b))) {
        return Err(Error::InvalidBudget);
    }
    let mut ids = HashSet::new();
    for w in rows {
        if w.site >= sites.len() {
            return Err(Error::InvalidSite);
        }
        if w.id.is_empty()
            || w.asset.is_empty()
            || !w.start_s.valid(-TIME, TIME)
            || !w.end_s.valid(-TIME, TIME)
            || !w.start_s.compare(w.end_s).is_lt()
            || w.credit.is_some_and(|x| !x.valid(0, 2 * TIME))
        {
            return Err(Error::InvalidWindow);
        }
        if !ids.insert(&w.id) {
            return Err(Error::DuplicateId);
        }
        if !budget_valid(&w.costs) || balances.is_some_and(|bs| !bs.contains_key(&w.asset)) {
            return Err(Error::InvalidBudget);
        }
    }
    Ok(())
}
fn affordable(b: &Budget, costs: &Budget) -> bool {
    costs
        .iter()
        .all(|(k, v)| *v <= b.get(k).copied().unwrap_or_default())
}
fn reserve(b: &mut Budget, costs: &Budget) -> bool {
    if !affordable(b, costs) {
        return false;
    }
    for (k, v) in costs {
        b.entry(k.clone()).and_modify(|x| *x -= v).or_insert(0.0);
    }
    true
}

mod joint;
mod proposal;
pub use proposal::{Booking, Proposal};

fn sorted_ids<'a>(rows: &'a [Window], path: &[usize]) -> Vec<&'a str> {
    let mut ids: Vec<_> = path.iter().map(|&i| rows[i].id.as_str()).collect();
    ids.sort_unstable();
    ids
}

impl Policy {
    fn change(self) -> Number {
        self.separation_s.max(self.site_change_s)
    }
    fn ready(self, last: &Window, w: &Window) -> Result<bool, Error> {
        let gap = if last.site == w.site {
            self.separation_s
        } else {
            self.change()
        };
        Ok(!last
            .end_s
            .add(gap, self.conversion)?
            .compare(w.start_s)
            .is_gt())
    }
}

/// Exhaustive search through twelve individually affordable windows.
/// Bookings are chronological. Callers needing stack order can reverse them.
pub fn joint(
    rows: &[Window],
    sites: &[Site],
    policy: Policy,
    balances: Option<&Balances>,
) -> Result<Proposal, Error> {
    validate(rows, sites, policy, balances)?;
    let order = (0..rows.len())
        .filter(|&i| balances.is_none_or(|b| affordable(&b[&rows[i].asset], &rows[i].costs)))
        .collect();
    let path = joint::solve(rows, sites, policy, balances, order)?;
    Proposal::new(rows, sites, policy, path, Method::Joint, 0)
}

mod fleet;
mod labels;
mod sweep;
pub use fleet::{eligible, plan, route, Plan};
#[cfg(test)]
mod tests {
    use super::*;
    fn row(i: usize) -> Window {
        Window {
            id: format!("w{i:03}"),
            asset: "a".into(),
            site: 0,
            start_s: Integer(i as i128),
            end_s: Integer(i as i128 + 1),
            credit: None,
            costs: Budget::new(),
        }
    }
    fn site(n: i128) -> Site {
        Site {
            demand_s: Integer(n),
            priority: Integer(1),
        }
    }
    #[test]
    fn inputs_and_debits() {
        let mut w = row(0);
        let check = |rows: &[Window]| validate(rows, &[site(1)], Policy::default(), None);
        assert_eq!(check(&[w.clone(), w.clone()]), Err(Error::DuplicateId));
        w.start_s = Number::Float(f64::NAN);
        assert_eq!(check(&[w]), Err(Error::InvalidWindow));
        let mut b = Budget::new();
        assert!(reserve(&mut b, &Budget::from([("x".into(), 0.0)])));
        assert_eq!(b["x"], 0.0);
        assert!(!reserve(&mut b, &Budget::from([("x".into(), 1.0)])));
        assert_eq!(
            debit(
                &[site(1)],
                &[Debit {
                    site: 0,
                    seconds: Integer(2)
                }]
            )
            .unwrap(),
            [site(0)]
        );
    }
    #[test]
    fn zero_credit_and_commit() {
        let mut rows = [row(0), row(1)];
        rows[0].site = 1;
        let sites = [site(1), site(0)];
        let propose = || joint(&rows, &sites, Policy::default(), None).unwrap();
        assert_eq!(propose().bookings().len(), 2);
        assert_eq!(
            propose().commit(&sites, &[(1, Integer(1)), (1, Integer(1))]),
            Err(Error::InvalidAcceptance)
        );
        assert_eq!(
            propose().commit(&[site(0), site(0)], &[]),
            Err(Error::Stale)
        );
        assert_eq!(
            propose()
                .commit(&sites, &[(1, Number::Float(0.5))])
                .unwrap()[0]
                .demand_s,
            Number::Float(0.5)
        );
        let bs = Balances::from([("a".into(), Budget::new())]);
        assert_eq!(
            joint(&rows, &sites, Policy::default(), Some(&bs))
                .unwrap()
                .bookings()
                .len(),
            1
        );
    }
    #[test]
    fn frontier_limits() {
        let run = |n: usize, k: usize| {
            let rows: Vec<_> = (0..n)
                .map(|i| Window {
                    site: i % k,
                    ..row(i)
                })
                .collect();
            let sites = vec![site(1); k];
            let mut g = labels::Group {
                rows: &rows,
                sites: &sites,
                policy: Policy::default(),
                order: (0..n).collect(),
            };
            g.solve().unwrap()
        };
        assert_eq!(run(128, 1).1, Method::Exact);
        assert_eq!(run(129, 1).1, Method::RowLimit);
        assert_eq!(run(16, 8).1, Method::Exact);
        assert_eq!(run(18, 9).1, Method::SiteLimit);
        // Eight independent bits of usage give 256 keys at the common tail.
        // An additional equivalent predecessor updates keys without overflow.
        let mut rows: Vec<_> = (0..16)
            .map(|i| Window {
                site: i % 8,
                ..row(i)
            })
            .collect();
        rows.extend([Window { site: 8, ..row(16) }, Window { site: 8, ..row(17) }]);
        let mut sites = vec![site(1); 9];
        sites[8] = site(3);
        let solve = |rows: &[Window]| {
            labels::Group {
                rows,
                sites: &sites,
                policy: Policy::default(),
                order: (0..rows.len()).collect(),
            }
            .solve()
            .unwrap()
            .1
        };
        assert_eq!(solve(&rows), Method::Exact);
        rows[0].credit = Some(Number::Float(1.0));
        assert_eq!(solve(&rows), Method::LabelLimit);
    }
    #[test]
    fn eligibility_before_threshold_and_trimming() {
        let mut rows: Vec<_> = (0..13)
            .map(|i| Window {
                costs: Budget::from([("x".into(), 1.0)]),
                ..row(i)
            })
            .collect();
        let bs = Balances::from([("a".into(), Budget::from([("x".into(), 2.0)]))]);
        let run = |r: &[Window]| plan(r, &[site(15)], Policy::default(), Some(&bs)).unwrap();
        let p = run(&rows);
        assert_eq!(p.methods, [Method::Exact]);
        assert_eq!(p.trimmed, 11);
        assert_eq!(p.remaining, [site(13)]);
        assert_eq!(p.balances.unwrap()["a"]["x"], 0.0);
        rows[0].costs.insert("x".into(), 3.0);
        assert_eq!(run(&rows).methods, [Method::Joint]);
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};
