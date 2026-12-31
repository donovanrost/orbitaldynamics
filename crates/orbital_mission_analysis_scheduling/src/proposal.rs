use super::*;
/// Per-row credit in selection order, indexed into the supplied windows.
#[derive(Debug, PartialEq, Eq)]
pub struct Booking {
    pub index: usize,
    pub credit_s: Number,
}

#[derive(Debug)]
pub struct Proposal {
    pub(super) method: Method,
    pub(super) bookings: Vec<Booking>,
    pub(super) trimmed: usize,
    snapshot: Vec<Site>,
    pub(super) remaining: Vec<Site>,
    selected: Vec<usize>,
    score: Number,
}
impl Proposal {
    pub fn method(&self) -> Method {
        self.method
    }
    pub fn bookings(&self) -> &[Booking] {
        &self.bookings
    }
    pub fn trimmed(&self) -> usize {
        self.trimmed
    }
    pub fn score(&self) -> Number {
        self.score
    }
    pub fn remaining(&self) -> &[Site] {
        &self.remaining
    }
    /// Consume a proposal against the original ledger. Each accepted pair
    /// names a source window index and its actual service duration in seconds.
    pub fn commit(
        self,
        current: &[Site],
        accepted: &[(usize, Number)],
    ) -> Result<Vec<Site>, Error> {
        if current != self.snapshot {
            return Err(Error::Stale);
        }
        let mut available: BTreeMap<_, _> = self
            .bookings
            .iter()
            .zip(self.selected)
            .map(|(b, s)| (b.index, s))
            .collect();
        let mut debits = Vec::with_capacity(accepted.len());
        for &(index, seconds) in accepted {
            let site = available.remove(&index).ok_or(Error::InvalidAcceptance)?;
            debits.push(Debit { site, seconds });
        }
        debit(current, &debits)
    }

    pub(super) fn new(
        rows: &[Window],
        sites: &[Site],
        policy: Policy,
        path: Vec<usize>,
        method: Method,
        trimmed: usize,
    ) -> Result<Self, Error> {
        let mut remaining = sites.to_vec();
        let mut bookings = Vec::with_capacity(path.len());
        let mut selected = Vec::with_capacity(path.len());
        let mut score = Integer(0);
        for index in path {
            let w = &rows[index];
            let s = &mut remaining[w.site];
            let credit_s = s.demand_s.min(w.duration());
            score = score.add(credit_s.mul(s.priority), policy.conversion)?;
            s.demand_s = Integer(0).max(s.demand_s.sub(w.duration()));
            selected.push(w.site);
            bookings.push(Booking { index, credit_s });
        }
        Ok(Self {
            method,
            trimmed,
            bookings,
            snapshot: sites.to_vec(),
            remaining,
            selected,
            score,
        })
    }
}
