//! FIFO replay of bounded fluid recorders. Epochs are seconds, volumes bits,
//! interval rates bit/s. Source and contact indices specify summation order.
//! Inputs and results are independent of identifiers, policy and transport.
mod latency;
mod number;
mod queue;
use Number as N;
use Number::{Float, Integer};
pub use latency::Latency;
use latency::Range;
pub use number::Number;
use orbital_data_storage_recorder::{self as recorder, Quantity};
use queue::{Lot, Queue};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Error {
    InvalidInput,
    IntegerOverflow,
    Arithmetic,
    OverlappingOffers,
    InvalidSource,
    ConflictingSource,
    DeliveryExceedsInventory,
    CapacityMismatch,
    EmptyMismatch,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidInput => f.write_str("invalid ledger input"),
            Self::IntegerOverflow => f.write_str("ledger integer overflow"),
            Self::Arithmetic => f.write_str("ledger arithmetic failed"),
            Self::OverlappingOffers => f.write_str("overlapping delivery offers"),
            Self::InvalidSource => f.write_str("invalid ledger source"),
            Self::ConflictingSource => f.write_str("conflicting ledger source"),
            Self::DeliveryExceedsInventory => f.write_str("delivery exceeds inventory"),
            Self::CapacityMismatch => f.write_str("recorder capacity mismatch"),
            Self::EmptyMismatch => f.write_str("empty volume mismatch"),
        }
    }
}

impl core::error::Error for Error {}

impl From<recorder::Error> for Error {
    fn from(_: recorder::Error) -> Self {
        Self::Arithmetic
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    Product,
    Continuous,
    Invalid,
}
#[derive(Debug, Clone, Copy)]
pub enum Activity {
    Generate { source: usize, kind: Kind },
    Offer { contact: usize, playback_cap: N },
}
#[derive(Debug, Clone, Copy)]
pub struct Row {
    pub start: N,
    pub end: N,
    /// Volume for equal endpoints, otherwise a constant rate.
    pub amount: N,
    pub activity: Activity,
}

/// Optional rank per row for active sets larger than the caller's threshold.
/// Smaller sets and simultaneous instants always follow input order.
#[derive(Debug)]
pub struct ActiveOrder {
    pub threshold: usize,
    pub ranks: Vec<usize>,
}
#[derive(Debug)]
pub struct Asset {
    pub start: N,
    pub stop: N,
    pub capacity: N,
    pub max_write: Option<N>,
    pub max_read: Option<N>,
    /// FIFO volumes and absolute generation epochs (None for unknown age).
    pub initial: Vec<(N, Option<N>)>,
    pub contacts: usize,
    pub rows: Vec<Row>,
    pub order: Option<ActiveOrder>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Incomplete {
    Lost,
    Backlog,
}

#[derive(Debug)]
pub struct Source {
    pub kind: Kind,
    pub end: N,
    pub generated: N,
    pub rejected: N,
    pub overflow: N,
    pub delivered: N,
    pub by_contact: BTreeMap<usize, N>,
    pub last_delivery: Option<N>,
    pub backlog: N,
    pub incomplete: Option<Incomplete>,
    pub completion: Option<N>,
    pub product_latency: Option<N>,
}
impl Source {
    fn new(kind: Kind, end: N) -> Self {
        Self {
            kind,
            end,
            generated: ZERO,
            rejected: ZERO,
            overflow: ZERO,
            delivered: ZERO,
            by_contact: BTreeMap::new(),
            last_delivery: None,
            backlog: ZERO,
            incomplete: None,
            completion: None,
            product_latency: None,
        }
    }
}

#[derive(Debug)]
pub struct Contact {
    pub offered: N,
    pub delivered: N,
    pub empty: N,
    pub limited: N,
    /// None identifies the initial inventory.
    pub by_source: BTreeMap<Option<usize>, N>,
}
impl Default for Contact {
    fn default() -> Self {
        Self {
            offered: Float(0.),
            delivered: Float(0.),
            empty: Float(0.),
            limited: Float(0.),
            by_source: BTreeMap::new(),
        }
    }
}

#[derive(Debug, Default)]
pub struct Totals {
    pub initial: N,
    pub generated: N,
    pub rejected: N,
    pub overflow: N,
    pub delivered: N,
    pub backlog: N,
}

#[derive(Debug, Default)]
pub struct Report {
    pub totals: Totals,
    pub sources: BTreeMap<usize, Source>,
    /// Only contacts with offers. Unused contacts have default values.
    pub contacts: BTreeMap<usize, Contact>,
    pub history: Vec<(N, N)>,
    pub peak: N,
    pub peak_at: N,
    pub min_margin: N,
    pub oldest_age: Option<N>,
    pub censored: N,
    pub censored_age_bit_s: N,
    pub latency: Option<Latency>,
}

#[derive(Debug)]
pub struct Fleet {
    pub reports: Vec<Report>,
    pub latency: Option<Latency>,
}

const ZERO: N = Integer(0);

/// Reduce independent assets in order. Delay pieces are combined in reverse
/// asset order, and newest delivery first within each asset.
pub fn budget(assets: &[Asset]) -> Result<Fleet, (usize, Error)> {
    let mut reports = Vec::with_capacity(assets.len());
    let mut ranges = Vec::new();
    for (index, asset) in assets.iter().enumerate() {
        reports.push(reduce(asset, &mut ranges).map_err(|e| (index, e))?);
    }
    let latency = if let [report] = reports.as_slice() {
        report.latency
    } else {
        ranges.reverse();
        latency::summary(&ranges).map_err(|e| (assets.len(), e))?
    };
    Ok(Fleet { reports, latency })
}

/// Replay a single recorder without computing fleet statistics.
pub fn replay(asset: &Asset) -> Result<Report, Error> {
    reduce(asset, &mut Vec::new())
}

fn require(ok: bool) -> Result<(), Error> {
    if ok { Ok(()) } else { Err(Error::InvalidInput) }
}
fn nonnegative(n: N) -> bool {
    n.finite() && n >= ZERO
}

struct State<'a> {
    asset: &'a Asset,
    stored: N,
    queue: Queue,
    report: Report,
    ranges: &'a mut Vec<Range>,
}

#[derive(Clone, Copy)]
enum Edge {
    Begin,
    End,
    Instant,
}

fn reduce(a: &Asset, ranges: &mut Vec<Range>) -> Result<Report, Error> {
    require(
        a.start.finite()
            && a.stop.finite()
            && a.start <= a.stop
            && nonnegative(a.capacity)
            && a.max_write.is_none_or(nonnegative)
            && a.max_read.is_none_or(nonnegative),
    )?;
    if let Some(order) = &a.order {
        require(order.ranks.len() == a.rows.len())?;
    }
    let mut queue = Queue::default();
    let mut prev = None;
    for &(volume, epoch) in &a.initial {
        require(nonnegative(volume))?;
        if let Some(t) = epoch {
            require(t.finite() && t <= a.start && prev.is_none_or(|x| x <= t))?;
            prev = epoch;
        }
        queue.total = queue.total.add(volume)?;
        if volume > ZERO {
            let at = epoch.map(|t| t.sub(a.start)).transpose()?;
            queue.lots.push_back(Lot {
                volume,
                first: at,
                last: at,
                weights: vec![(None, Float(1.))],
            });
        }
    }
    let initial = queue.total;
    require(initial <= a.capacity)?;
    let report = Report {
        totals: Totals {
            initial,
            ..Totals::default()
        },
        peak: initial,
        peak_at: a.start,
        history: vec![(a.start, initial)],
        censored: Float(0.),
        censored_age_bit_s: Float(0.),
        ..Report::default()
    };
    let mut edges = Vec::new();
    for (i, row) in a.rows.iter().enumerate() {
        require(
            row.start.finite()
                && row.end.finite()
                && a.start <= row.start
                && row.start <= row.end
                && row.end <= a.stop
                && nonnegative(row.amount),
        )?;
        if let Activity::Offer {
            contact,
            playback_cap,
        } = row.activity
        {
            require(contact < a.contacts && nonnegative(playback_cap))?;
        }
        if row.start == row.end {
            edges.push((row.start.real(), i, Edge::Instant));
        } else {
            edges.push((row.start.real(), i, Edge::Begin));
            edges.push((row.end.real(), i, Edge::End));
        }
    }
    edges.sort_by(|a, b| a.0.partial_cmp(&b.0).expect("finite epochs"));
    let offset = ranges.len();
    let mut state = State {
        asset: a,
        stored: initial,
        queue,
        report,
        ranges,
    };
    // Maintain the large-set order incrementally. Only small active sets
    // need to be restored to row order at a boundary.
    let key = |i: usize| (a.order.as_ref().map_or(i, |order| order.ranks[i]), i);
    let mut active = BTreeSet::<(usize, usize)>::new();
    let mut indices = Vec::new();
    let mut last = a.start;
    for group in edges.chunk_by(|a, b| a.0.to_bits() == b.0.to_bits()) {
        let epoch = Float(group[0].0);
        indices.clear();
        indices.extend(active.iter().map(|&(_, i)| i));
        if let Some(order) = &a.order
            && indices.len() <= order.threshold
        {
            indices.sort_unstable();
        }
        state.flow(&indices, last, epoch, false)?;
        indices.clear();
        for &(_, i, edge) in group {
            match edge {
                Edge::Instant => indices.push(i),
                Edge::Begin => {
                    active.insert(key(i));
                }
                Edge::End => {
                    active.remove(&key(i));
                }
            }
        }
        state.flow(&indices, epoch, epoch, true)?;
        last = epoch;
    }
    state.record(a.stop, state.stored);
    state.finish(offset)
}

impl State<'_> {
    fn record(&mut self, time: N, fill: N) {
        if self.report.history.last() != Some(&(time, fill)) {
            self.report.history.push((time, fill));
        }
    }

    fn flow(&mut self, indices: &[usize], a: N, b: N, instant: bool) -> Result<(), Error> {
        if indices.is_empty() {
            self.record(b, self.stored);
            return Ok(());
        }
        let asset = self.asset;
        let mut playback = None;
        let mut generation = ZERO;
        for &i in indices {
            let r = asset.rows[i];
            if let Activity::Offer {
                contact,
                playback_cap,
            } = r.activity
            {
                if playback.is_some() {
                    return Err(Error::OverlappingOffers);
                }
                playback = Some((contact, r.amount, playback_cap));
            }
        }
        for &i in indices {
            let r = asset.rows[i];
            if matches!(r.activity, Activity::Generate { .. }) {
                generation = generation.add(r.amount)?;
            }
        }
        let (_, offer, tx) = playback.unwrap_or((0, ZERO, ZERO));
        let dt = if instant { Integer(1) } else { b.sub(a)? };
        let write = if instant {
            generation
        } else {
            generation.min(asset.max_write.unwrap_or(generation))
        };
        let mut drain = offer.min(tx);
        if !instant && let Some(limit) = asset.max_read {
            drain = drain.min(limit);
        }
        let balance = recorder::bounded(self.stored, asset.capacity, generation, write, drain, dt)?;
        let mut weights = Vec::new();
        for &i in indices {
            let r = asset.rows[i];
            let Activity::Generate { source, kind } = r.activity else {
                continue;
            };
            if kind == Kind::Invalid {
                return Err(Error::InvalidSource);
            }
            let share = if generation > ZERO {
                r.amount.div(generation)?
            } else {
                ZERO
            };
            if r.amount > ZERO {
                weights.push((Some(source), share));
            }
            let s = self
                .report
                .sources
                .entry(source)
                .or_insert_with(|| Source::new(kind, r.end));
            if s.kind != kind {
                return Err(Error::ConflictingSource);
            }
            s.generated = s.generated.add(r.amount.mul(dt)?)?;
            s.rejected = s.rejected.add(balance.write_rejected.mul(share)?)?;
            s.overflow = s.overflow.add(balance.overflow.mul(share)?)?;
            s.end = s.end.max(r.end);
        }
        if let Some((id, _, _)) = playback {
            let c = self.report.contacts.entry(id).or_default();
            c.offered = c.offered.add(offer.mul(dt)?)?;
            c.empty = c.empty.add(balance.empty)?;
            c.limited = c.limited.add(offer.sub(drain)?.mul(dt)?)?;
        }
        let mut t = a.sub(asset.start)?;
        let pieces = recorder::split(self.stored, asset.capacity, write, drain, dt)?;
        let mut pieces = pieces.iter().peekable();
        while let Some(p) = pieces.next() {
            let end = if instant {
                t
            } else {
                b.sub(asset.start)?.min(t.add(p.duration_s)?)
            };
            let volume = p.write.mul(p.duration_s)?;
            if p.write > ZERO {
                self.queue.lots.push_back(Lot {
                    volume,
                    first: Some(t),
                    last: Some(end),
                    weights: if pieces.peek().is_some() {
                        weights.clone()
                    } else {
                        std::mem::take(&mut weights)
                    },
                });
            }
            self.queue.total = self.queue.total.add(volume)?;
            if p.drain > ZERO {
                let id = playback.ok_or(Error::InvalidInput)?.0;
                self.consume(p.drain.mul(p.duration_s)?, t, end, id)?;
            }
            let fill = asset
                .capacity
                .min(ZERO.max(self.stored.add(p.write.sub(p.drain)?.mul(p.duration_s)?)?));
            let epoch = asset.start.add(end)?;
            if fill > self.report.peak {
                self.report.peak = fill;
                self.report.peak_at = epoch;
            }
            self.record(epoch, fill);
            self.stored = fill;
            t = end;
        }
        self.queue.reconcile(balance.fill, asset.capacity)?;
        self.stored = balance.fill;
        Ok(())
    }

    fn finish(mut self, offset: usize) -> Result<Report, Error> {
        let r = &mut self.report;
        let totals = &mut r.totals;
        totals.backlog = self.stored;
        r.min_margin = self.asset.capacity.sub(r.peak)?;
        for lot in self.queue.lots {
            if let Some(first) = lot.first {
                let age = self.asset.stop.sub(self.asset.start)?.sub(first)?;
                r.oldest_age = Some(r.oldest_age.map_or(age, |old| old.max(age)));
            }
            for (source, w) in lot.weights {
                if let Some(id) = source {
                    let s = r.sources.get_mut(&id).ok_or(Error::InvalidInput)?;
                    s.backlog = s.backlog.add(lot.volume.mul(w)?)?;
                }
            }
        }
        for s in r.sources.values_mut() {
            if s.kind == Kind::Product {
                if s.rejected.add(s.overflow)? > ZERO {
                    s.incomplete = Some(Incomplete::Lost);
                } else if s.backlog > ZERO {
                    s.incomplete = Some(Incomplete::Backlog);
                } else if let Some(t) = s.last_delivery {
                    s.completion = Some(t);
                    s.product_latency = Some(ZERO.max(t.sub(s.end)?));
                }
            }
            totals.generated = totals.generated.add(s.generated)?;
            totals.rejected = totals.rejected.add(s.rejected)?;
            totals.overflow = totals.overflow.add(s.overflow)?;
        }
        if self.asset.contacts > 0 {
            totals.delivered = Float(0.);
        }
        for c in r.contacts.values() {
            totals.delivered = totals.delivered.add(c.delivered)?;
        }
        let pieces = &mut self.ranges[offset..];
        pieces.reverse();
        r.latency = latency::summary(pieces)?;
        pieces.reverse();
        Ok(self.report)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn asset() -> Asset {
        Asset {
            start: ZERO,
            stop: Integer(1),
            capacity: Integer(10),
            max_read: None,
            max_write: None,
            initial: vec![],
            contacts: 0,
            rows: vec![Row {
                start: ZERO,
                end: Integer(1),
                amount: Integer(3),
                activity: Activity::Generate {
                    source: 0,
                    kind: Kind::Product,
                },
            }],
            order: None,
        }
    }

    #[test]
    fn reject_invalid_inputs_at_the_first_asset() {
        let mut invalid = asset();
        invalid.rows[0].amount = Float(f64::NAN);
        assert_eq!(
            budget(&[asset(), invalid, asset()]).unwrap_err(),
            (1, Error::InvalidInput)
        );
        let mut invalid = asset();
        invalid.initial = vec![(Integer(4), Some(ZERO)), (Integer(1), Some(Integer(-1)))];
        assert_eq!(replay(&invalid).unwrap_err(), Error::InvalidInput);
        let mut invalid = asset();
        invalid.order = Some(ActiveOrder {
            threshold: 0,
            ranks: vec![],
        });
        assert_eq!(replay(&invalid).unwrap_err(), Error::InvalidInput);
    }

    #[test]
    fn active_order_can_change_capacity_loss() {
        let mut a = asset();
        a.capacity = Float(2_f64.powi(53));
        let mut row = a.rows[0];
        a.rows[0].amount = a.capacity;
        row.amount = Float(1.);
        a.rows.extend([row, row]);
        assert_eq!(replay(&a).unwrap().totals.overflow, ZERO);
        a.order = Some(ActiveOrder {
            threshold: 2,
            ranks: vec![2, 1, 0],
        });
        assert_eq!(replay(&a).unwrap().totals.overflow, Integer(2));
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};
