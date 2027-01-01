//! Priority-ordered packing of prepared station contention groups.
//!
//! Callers choose eligible members and supply the recommendation order. IDs
//! are opaque bytes local to each group. Fractions refer to full station
//! capacity. This greedy policy neither optimizes throughput nor books time.
#![forbid(unsafe_code)]

use std::collections::HashMap;

#[derive(Clone, Copy, Debug)]
pub struct Member<'a> {
    pub id: &'a [u8],
    /// Available station fraction in (0, 1].
    pub capacity: f64,
    /// Explicit requirement in [0, 1], if declared.
    pub demand: Option<f64>,
}

#[derive(Clone, Debug)]
pub struct Group<'a> {
    pub members: Vec<Member<'a>>,
    pub selected: Vec<&'a [u8]>,
    pub deferred: Vec<&'a [u8]>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Source {
    Explicit,
    Default,
    Station,
}

/// Lists contain zero-based member positions in recommendation order.
#[derive(Debug, PartialEq)]
pub struct Packing {
    pub capacity: f64,
    pub used: f64,
    pub unused: f64,
    /// Resolved fractions and provenance in original member order.
    pub requirements: Vec<(f64, Source)>,
    /// Selected contacts that fit.
    pub retained: Vec<usize>,
    /// Deferred contacts that fit.
    pub promoted: Vec<usize>,
    /// All attempts that failed, including selected contacts.
    pub limited: Vec<usize>,
}

impl Packing {
    pub fn first_allocated(&self) -> Option<usize> {
        self.retained.first().or(self.promoted.first()).copied()
    }

    pub fn all_fit(&self) -> bool {
        self.limited.is_empty()
    }
}

/// Group and member positions are zero-based. An error rejects the batch.
#[derive(Debug, PartialEq, Eq)]
pub enum Error {
    InvalidDefault,
    EmptyGroup(usize),
    InvalidCapacity(usize, usize),
    InvalidDemand(usize, usize),
    DuplicateMember(usize, usize),
    RepeatedAttempt(usize, usize),
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidDefault => f.write_str("invalid default demand"),
            Self::EmptyGroup(i) => write!(f, "empty group {i}"),
            Self::InvalidCapacity(g, i) => write!(f, "invalid capacity in group {g} at member {i}"),
            Self::InvalidDemand(g, i) => write!(f, "invalid demand in group {g} at member {i}"),
            Self::DuplicateMember(g, i) => write!(f, "duplicate member {i} in group {g}"),
            Self::RepeatedAttempt(g, i) => write!(f, "repeated attempt {i} in group {g}"),
        }
    }
}

impl core::error::Error for Error {}

/// Pack independent groups in input order. The optional default is in (0, 1].
/// Missing demand uses the default, then the member's own capacity. Every
/// member constrains the minimum, even if absent from the recommendation.
/// Unknown IDs are skipped. A matching ID may occur only once across both lists.
///
/// Try selected then deferred IDs, continuing after a miss. The absolute
/// allowance is policy. Preserve exact binary64 left-to-right addition
/// and compare against the minimum plus 1e-9, without rounding the result.
pub fn pack(groups: &[Group<'_>], default: Option<f64>) -> Result<Vec<Packing>, Error> {
    if default.is_some_and(|v| !(v > 0.0 && v <= 1.0)) {
        return Err(Error::InvalidDefault);
    }
    groups
        .iter()
        .enumerate()
        .map(|(g, group)| pack_group(g, group, default))
        .collect()
}

fn pack_group(g: usize, group: &Group<'_>, default: Option<f64>) -> Result<Packing, Error> {
    if group.members.is_empty() {
        return Err(Error::EmptyGroup(g));
    }
    let mut positions = HashMap::with_capacity(group.members.len());
    let mut requirements = Vec::with_capacity(group.members.len());
    let mut capacity = 1.0_f64;
    for (i, member) in group.members.iter().enumerate() {
        if !(member.capacity > 0.0 && member.capacity <= 1.0) {
            return Err(Error::InvalidCapacity(g, i));
        }
        if positions.insert(member.id, (i, false)).is_some() {
            return Err(Error::DuplicateMember(g, i));
        }
        capacity = capacity.min(member.capacity);
        requirements.push(match (member.demand, default) {
            (Some(d), _) if (0.0..=1.0).contains(&d) => (d, Source::Explicit),
            (Some(_), _) => return Err(Error::InvalidDemand(g, i)),
            (None, Some(d)) => (d, Source::Default),
            (None, None) => (member.capacity, Source::Station),
        });
    }
    let mut used = 0.0;
    let (mut retained, mut promoted, mut limited) = (Vec::new(), Vec::new(), Vec::new());
    for (ids, fits) in [
        (&group.selected, &mut retained),
        (&group.deferred, &mut promoted),
    ] {
        for id in ids {
            let Some((i, seen)) = positions.get_mut(id) else {
                continue;
            };
            if *seen {
                return Err(Error::RepeatedAttempt(g, *i));
            }
            *seen = true;
            let next = used + requirements[*i].0;
            if next <= capacity + 1.0e-9 {
                used = next;
                fits.push(*i);
            } else {
                limited.push(*i);
            }
        }
    }
    Ok(Packing {
        capacity,
        used,
        unused: (capacity - used).max(0.0),
        requirements,
        retained,
        promoted,
        limited,
    })
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};
