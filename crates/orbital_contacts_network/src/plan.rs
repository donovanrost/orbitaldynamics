use crate::{Error, Key, Segment};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Direction {
    Forward,
    Reverse,
}
impl Direction {
    pub const BOTH: [Self; 2] = [Self::Forward, Self::Reverse];
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum EventKind {
    ServiceEnd,
    Preempted,
    Selected,
    Acquired,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Event {
    pub time_s: f64,
    pub kind: EventKind,
    pub link: usize,
}

pub(crate) struct Support {
    pub start: f64,
    pub end: f64,
    pub resolved: bool,
}

/// Immutable after assignment. Availability excludes unevaluated windows.
pub struct Link {
    pub(crate) support: Vec<Support>,
    pub nodes: [usize; 2],
    pub rf: bool,
    pub(crate) available: [Vec<Segment>; 2],
    pub(crate) assigned: [Vec<Segment>; 2],
}
impl Link {
    pub fn available(&self, direction: Direction) -> &[Segment] {
        &self.available[direction as usize]
    }
    pub fn assigned(&self, direction: Direction) -> &[Segment] {
        &self.assigned[direction as usize]
    }
}

/// A caller may share this plan across independent queries and booking runs.
pub struct Plan {
    pub(crate) links: Vec<Link>,
    pub(crate) outgoing: Vec<Vec<(usize, usize)>>,
    pub(crate) events: Vec<Event>,
    pub(crate) segment_count: usize,
}
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Unresolved {
    pub link: usize,
    pub direction: Direction,
    pub start_s: f64,
    pub end_s: f64,
}
impl Plan {
    pub fn links(&self) -> &[Link] {
        &self.links
    }
    pub fn node_count(&self) -> usize {
        self.outgoing.len()
    }
    pub fn events(&self) -> &[Event] {
        &self.events
    }
    pub fn segment_count(&self) -> usize {
        self.segment_count
    }
    /// Includes links with unresolved support. The direction index is the source endpoint.
    pub fn outgoing(&self, node: usize) -> Option<&[(usize, usize)]> {
        self.outgoing.get(node).map(Vec::as_slice)
    }
    pub(crate) fn finish(&mut self) {
        self.events
            .sort_unstable_by_key(|e| (Key(e.time_s), e.kind, e.link));
        self.segment_count = self
            .links
            .iter()
            .flat_map(|l| &l.assigned)
            .map(Vec::len)
            .sum();
    }
    /// Query skipped windows in reverse time order per link. The caller can
    /// evaluate them to distinguish missing service from terminal denial.
    pub fn unresolved(&self, a: usize, b: usize, time_s: f64) -> Result<Vec<Unresolved>, Error> {
        let mut out = Vec::new();
        for &(i, d) in self.outgoing(a).ok_or(Error::InvalidQuery)? {
            let link = &self.links[i];
            if link.nodes[1 - d] == b {
                for w in link.support.iter().rev().take_while(|w| w.end > time_s) {
                    if !w.resolved {
                        out.push(Unresolved {
                            link: i,
                            direction: Direction::BOTH[d],
                            start_s: w.start,
                            end_s: w.end,
                        });
                    }
                }
            }
        }
        Ok(out)
    }
}
