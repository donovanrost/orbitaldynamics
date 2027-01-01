//! Advisory interval contention and single-winner ranking. Seconds share a
//! caller-defined epoch. Identifiers are opaque bytes. No bookings are made.
#![forbid(unsafe_code)]

use std::{cmp::Ordering, collections::BTreeMap};

/// The field order is the final tie break for both sweeps and ranking.
/// Empty optional identifiers mean absent. Supply finite times in seconds.
#[derive(Debug, Clone, Copy, Default, PartialEq, PartialOrd)]
pub struct Contact<'a> {
    pub start: f64,
    pub end: f64,
    pub id: &'a [u8],
    pub scenario: &'a [u8],
    pub spacecraft: &'a [u8],
    pub station: &'a [u8],
    pub window: &'a [u8],
    pub provider: &'a [u8],
    pub entry: &'a [u8],
    pub direction: &'a [u8],
}

/// Distinguish station partitions whose text is identical. Spacecraft
/// contention counts distinct nonempty station texts regardless of kind.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord)]
pub enum StationKind {
    #[default]
    Text,
    Integer,
    Boolean,
}

#[derive(Debug, Clone, Copy)]
pub struct Window<'a> {
    pub contact: Contact<'a>,
    pub station_kind: StationKind,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Scope {
    Station,
    Spacecraft,
}

#[derive(Debug, PartialEq)]
pub struct Group {
    pub scope: Scope,
    /// One-based within a resource, counting only emitted groups.
    pub ordinal: usize,
    /// Input indices in canonical order. The first identifies the resource.
    pub members: Vec<usize>,
    /// One member index per repeated ID, sorted by ID.
    pub duplicates: Vec<usize>,
    pub start: f64,
    pub end: f64,
    pub metrics: Metrics,
}

#[derive(Debug, PartialEq, Default)]
pub struct Metrics {
    pub window: f64,
    pub total: f64,
    pub overlap: f64,
    pub peak: usize,
    pub pairs: u64,
}

#[derive(Debug, PartialEq, Eq)]
pub enum Error {
    MissingId,
    NonFinite,
    Overflow,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::MissingId => f.write_str("missing contact identifier"),
            Self::NonFinite => f.write_str("non-finite contention value"),
            Self::Overflow => f.write_str("contention arithmetic overflow"),
        }
    }
}

impl core::error::Error for Error {}

impl Contact<'_> {
    fn validate(&self) -> Result<(), Error> {
        if self.id.is_empty() {
            return Err(Error::MissingId);
        }
        if !self.start.is_finite() || !self.end.is_finite() {
            return Err(Error::NonFinite);
        }
        Ok(())
    }
}

fn duplicates<'a>(order: &[usize], id: impl Fn(usize) -> &'a [u8]) -> Vec<usize> {
    let mut seen = BTreeMap::new();
    for &i in order {
        seen.entry(id(i))
            .and_modify(|(_, repeated)| *repeated = true)
            .or_insert((i, false));
    }
    seen.into_values()
        .filter_map(|(i, repeated)| repeated.then_some(i))
        .collect()
}

/// Emit stations by (kind, text), then spacecraft by text, each in sweep
/// order. Strict start < latest end admits nested and transitive overlaps,
/// including nonpositive windows inside a component. Metrics use only
/// positive windows. A failed validation or sum rejects the entire batch.
pub fn group(rows: &[Window<'_>]) -> Result<Vec<Group>, Error> {
    let mut stations = BTreeMap::new();
    let mut craft = BTreeMap::new();
    for (i, row) in rows.iter().enumerate() {
        let c = row.contact;
        c.validate()?;
        stations
            .entry((row.station_kind, c.station))
            .or_insert_with(Vec::new)
            .push(i);
        if !c.spacecraft.is_empty() {
            craft.entry(c.spacecraft).or_insert_with(Vec::new).push(i);
        }
    }
    let mut out = Vec::new();
    for (scope, mut indices) in stations
        .into_values()
        .map(|v| (Scope::Station, v))
        .chain(craft.into_values().map(|v| (Scope::Spacecraft, v)))
    {
        let key = |i: usize| &rows[i].contact;
        indices.sort_by(|&a, &b| key(a).partial_cmp(key(b)).unwrap());
        let mut ordinal = 0;
        let mut begin = 0;
        while begin < indices.len() {
            let mut end = key(indices[begin]).end;
            let mut next = begin + 1;
            while next < indices.len() && key(indices[next]).start < end {
                let stop = key(indices[next]).end;
                if stop > end {
                    end = stop;
                }
                next += 1;
            }
            let members = &mut indices[begin..next];
            begin = next;
            if members.len() < 2 {
                continue;
            }
            if scope == Scope::Spacecraft {
                let mut stations = members
                    .iter()
                    .map(|&i| key(i).station)
                    .filter(|s| !s.is_empty());
                let first = stations.next();
                if !stations.any(|s| Some(s) != first) {
                    continue;
                }
            }
            // The original sweep prepended rows before a second stable sort.
            for equal in members.chunk_by_mut(|&a, &b| key(a) == key(b)) {
                equal.reverse();
            }
            ordinal += 1;
            let mut end = key(members[0]).end;
            for &i in members.iter() {
                if key(i).end > end {
                    end = key(i).end;
                }
            }
            out.push(Group {
                scope,
                ordinal,
                start: key(members[0]).start,
                end,
                duplicates: duplicates(members, |i| key(i).id),
                metrics: metrics(members.iter().map(|&i| key(i)))?,
                members: members.to_vec(),
            });
        }
    }
    Ok(out)
}

fn metrics<'a>(contacts: impl Iterator<Item = &'a Contact<'a>>) -> Result<Metrics, Error> {
    let mut m = Metrics::default();
    let mut events = Vec::new();
    for c in contacts.filter(|c| c.start < c.end) {
        m.total = m.total + c.end - c.start;
        events.extend([(c.start, true), (c.end, false)]);
    }
    // Every emitted component contains a positive interval that admitted
    // its second member. Net simultaneous events, including signed zeros.
    events.sort_unstable_by(|a, b| a.0.partial_cmp(&b.0).unwrap());
    let mut prev = events[0].0;
    m.window = events.last().unwrap().0 - prev;
    let mut active = 0usize;
    for batch in events.chunk_by(|a, b| a.0 == b.0) {
        let time = batch[0].0;
        if active > 1 {
            m.overlap = m.overlap + time - prev;
        }
        prev = time;
        let starts = batch.iter().filter(|e| e.1).count();
        active -= batch.len() - starts;
        // Ends leave first. Each new start intersects all remaining rows
        // and all earlier starts at this instant exactly once.
        for _ in 0..starts {
            m.pairs = m.pairs.checked_add(active as u64).ok_or(Error::Overflow)?;
            active += 1;
        }
        m.peak = m.peak.max(active);
    }
    if [m.window, m.total, m.overlap].iter().all(|x| x.is_finite()) {
        Ok(m)
    } else {
        Err(Error::Overflow)
    }
}

/// Missing numerical evidence is supplied as zero by the caller.
/// Primary start comparisons use contact.start unless the caller supplies
/// ordering ranks for heterogeneous timestamps across a whole group.
#[derive(Clone, Copy, Debug, Default)]
pub struct Candidate<'a> {
    pub contact: Contact<'a>,
    pub start_rank: Option<f64>,
    pub score: f64,
    pub priority: f64,
    pub policy_priority: f64,
    pub command: f64,
    pub reservation: f64,
}

#[derive(Debug, Clone, Copy)]
pub enum Rule {
    Score,
    StartScore,
    PriorityScore,
    PriorityStartScore,
}

#[derive(Debug, Clone, Copy)]
pub enum Tie {
    Start,
    End,
    Score,
    Priority,
    PolicyPriority,
    Command,
    Reservation,
    Id,
}

#[derive(Debug, PartialEq, Eq)]
pub enum Resolution {
    Empty,
    Selected {
        selected: usize,
        deferred: Vec<usize>,
    },
    Ambiguous {
        order: Vec<usize>,
        duplicates: Vec<usize>,
    },
}

fn cmp(a: f64, b: f64) -> Ordering {
    a.partial_cmp(&b).unwrap()
}

impl Candidate<'_> {
    fn compare(&self, b: &Self, rule: Rule, ties: &[Tie]) -> Ordering {
        let a = self;
        let priority = || cmp(b.priority, a.priority);
        let start = || {
            cmp(
                a.start_rank.unwrap_or(a.contact.start),
                b.start_rank.unwrap_or(b.contact.start),
            )
        };
        let score = || cmp(b.score, a.score);
        let primary = match rule {
            Rule::Score => score(),
            Rule::StartScore => start().then_with(score),
            Rule::PriorityScore => priority().then_with(score),
            Rule::PriorityStartScore => priority().then_with(start).then_with(score),
        };
        if !primary.is_eq() {
            return primary;
        }
        for tie in ties {
            let order = match tie {
                Tie::Start => cmp(a.contact.start, b.contact.start),
                Tie::End => cmp(a.contact.end, b.contact.end),
                Tie::Score => score(),
                Tie::Priority => priority(),
                Tie::PolicyPriority => cmp(b.policy_priority, a.policy_priority),
                Tie::Command => cmp(b.command, a.command),
                Tie::Reservation => cmp(b.reservation, a.reservation),
                Tie::Id => a.contact.id.cmp(b.contact.id),
            };
            if !order.is_eq() {
                return order;
            }
        }
        a.contact.partial_cmp(&b.contact).unwrap()
    }
}

/// Resolve independent groups in input order. All positions are zero-based
/// within their group. Scores and priorities descend, times and IDs ascend.
/// Equal keys retain input order. Repeated IDs block selection for the group.
pub fn resolve(
    groups: &[Vec<Candidate<'_>>],
    rule: Rule,
    ties: &[Tie],
) -> Result<Vec<Resolution>, Error> {
    groups
        .iter()
        .map(|rows| {
            for c in rows {
                c.contact.validate()?;
                if ![
                    c.score,
                    c.priority,
                    c.start_rank.unwrap_or_default(),
                    c.policy_priority,
                    c.command,
                    c.reservation,
                ]
                .into_iter()
                .all(f64::is_finite)
                {
                    return Err(Error::NonFinite);
                }
            }
            let mut order: Vec<_> = (0..rows.len()).collect();
            order.sort_by(|&a, &b| rows[a].compare(&rows[b], rule, ties));
            let duplicates = duplicates(&order, |i| rows[i].contact.id);
            Ok(if !duplicates.is_empty() {
                Resolution::Ambiguous { order, duplicates }
            } else if order.is_empty() {
                Resolution::Empty
            } else {
                Resolution::Selected {
                    selected: order.remove(0),
                    deferred: order,
                }
            })
        })
        .collect()
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};
