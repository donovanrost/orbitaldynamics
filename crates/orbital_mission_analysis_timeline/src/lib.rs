//! Mission recorder histories on one caller-defined clock. Times are elapsed
//! seconds, volumes bits and rates net bit/s. Inputs are ordered, half-open
//! intervals. The caller retains mode, phase and contact labels by index.
use orbital_data_storage_recorder::{Flow, Interval, balance};

#[derive(Debug, Clone, Copy)]
pub struct Limits {
    pub capacity: f64,
    pub reserve: f64,
    pub write: f64,
    pub read: f64,
}

#[derive(Debug, Clone, Copy)]
pub struct Contact {
    pub start: f64,
    pub end: f64,
    /// Assigned information rate after efficiency, before playback limits.
    pub offer: f64,
}

/// None means unknown. Supply Some(0.) for known absence of service.
#[derive(Debug, Clone, Copy)]
pub struct Span {
    pub start: f64,
    pub end: f64,
    pub generation: Option<f64>,
    pub phase_rate: f64,
    pub tx_cap: Option<f64>,
    pub required: Option<f64>,
}

#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct Delivery {
    pub delivered: f64,
    pub preempted: f64,
}

#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct State {
    pub stored: f64,
    pub generated: f64,
    pub written: f64,
    pub downlinked: f64,
    pub lost: f64,
    pub unused: f64,
    /// Absent until the first exclusive reservation.
    pub delivery: Option<Delivery>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Limit {
    Read,
    Delivery,
    Reserve,
    Capacity,
    Write,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Violation {
    pub row: usize,
    pub limit: Limit,
    pub start: f64,
    /// Boundary estimate within the interval. Rates take effect at start.
    pub crossing: f64,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Reservation {
    pub actual: Delivery,
    pub unavailable: f64,
    pub read_margin: f64,
    pub delivery_margin: f64,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Row {
    pub span: usize,
    pub contact: Option<usize>,
    pub start: f64,
    pub end: f64,
    pub state: State,
    pub offer: f64,
    pub downlink_rate: f64,
    pub generated: f64,
    pub written: f64,
    pub downlinked: f64,
    pub overflow: f64,
    pub rejected: f64,
    pub unused: f64,
    pub reservation: Option<Reservation>,
    pub reserve_margin: Option<f64>,
    pub capacity_margin: f64,
    pub write_margin: f64,
    pub violated: bool,
}

#[derive(Debug, PartialEq)]
pub struct Replay {
    pub rows: Vec<Row>,
    pub state: State,
    /// First unknown span index and epoch. No row is applied for it.
    pub unknown: Option<(usize, f64)>,
    pub first_violation: Option<Violation>,
}

#[derive(Debug, PartialEq, Eq)]
pub enum Error {
    Limits,
    State,
    Contact(usize),
    Span(usize),
    Arithmetic(usize),
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Limits => f.write_str("invalid timeline limits"),
            Self::State => f.write_str("invalid recorder state"),
            Self::Contact(i) => write!(f, "invalid contact {i}"),
            Self::Span(i) => write!(f, "invalid span {i}"),
            Self::Arithmetic(i) => write!(f, "timeline arithmetic failed at index {i}"),
        }
    }
}

impl core::error::Error for Error {}

fn valid(x: f64) -> bool {
    x.is_finite() && x >= 0.
}
fn rate(x: f64) -> bool {
    valid(x) && x <= 1e15
}
fn epoch(x: f64) -> bool {
    x.abs() <= 1e12
}
fn min(a: f64, b: f64) -> f64 {
    if a <= b { a } else { b }
}
fn max(a: f64, b: f64) -> f64 {
    if a >= b { a } else { b }
}

impl State {
    fn valid(self, cap: f64) -> bool {
        let d = self.delivery.unwrap_or_default();
        self.stored <= cap
            && [
                self.stored,
                self.generated,
                self.written,
                self.downlinked,
                self.lost,
                self.unused,
                d.delivered,
                d.preempted,
            ]
            .into_iter()
            .all(valid)
    }
}

/// Replay a contiguous partition, splitting at each assigned contact edge.
/// A leading zero-duration observation is allowed. Adjacent contacts are
/// distinct. Gaps between contacts mean no assigned service. Represent idle
/// time explicitly with zero-rate spans. Inputs are immutable on error.
/// Capacity and individual rates are bounded by 1e15, epochs by ±1e12.
/// Invalid known rates take precedence over unknown rates in the same span.
/// Unknown rates stop before the span. Negative margins advance the physical
/// history, retaining the first limiting event and the actual service.
pub fn replay(
    l: Limits,
    initial: State,
    spans: &[Span],
    contacts: &[Contact],
) -> Result<Replay, Error> {
    if !rate(l.capacity)
        || l.capacity == 0.
        || !valid(l.reserve)
        || l.reserve > l.capacity
        || !rate(l.write)
        || !rate(l.read)
    {
        return Err(Error::Limits);
    }
    if !initial.valid(l.capacity) {
        return Err(Error::State);
    }
    for (i, c) in contacts.iter().enumerate() {
        if !epoch(c.start)
            || !epoch(c.end)
            || c.end <= c.start
            || !rate(c.offer)
            || (i > 0 && contacts[i - 1].end > c.start)
        {
            return Err(Error::Contact(i));
        }
    }
    let mut result = Replay {
        rows: Vec::with_capacity(spans.len()),
        state: initial,
        unknown: None,
        first_violation: None,
    };
    let mut cursor = 0;
    for (i, s) in spans.iter().enumerate() {
        if !epoch(s.start)
            || !epoch(s.end)
            || s.end < s.start
            || (i > 0 && (spans[i - 1].end != s.start || s.end == s.start))
            || !rate(s.phase_rate)
            || ![s.generation, s.tx_cap, s.required]
                .into_iter()
                .flatten()
                .all(rate)
        {
            return Err(Error::Span(i));
        }
        let (Some(base), Some(tx), Some(required)) = (s.generation, s.tx_cap, s.required) else {
            result.unknown = Some((i, s.start));
            break;
        };
        let generation = base + s.phase_rate;
        let mut a = s.start;
        loop {
            while cursor < contacts.len() && contacts[cursor].end <= a {
                cursor += 1;
            }
            let (contact, offer, b) = match contacts.get(cursor) {
                Some(c) if c.start <= a => (Some(cursor), c.offer, min(s.end, c.end)),
                Some(c) => (None, 0., min(s.end, c.start)),
                None => (None, 0., s.end),
            };
            let dt = b - a;
            let mut state = result.state;
            let stored = state.stored;
            let reserved = required > 0.;
            let flow = Flow {
                generated: generation,
                write_limit: l.write,
                offer: if reserved { required } else { offer },
                tx_cap: if reserved { required } else { tx },
                read_limit: l.read,
            };
            let v = balance(
                stored,
                l.capacity,
                Interval {
                    flow,
                    duration_s: dt,
                },
            )
            .map_err(|_| Error::Arithmetic(i))?;
            let generated = generation * dt;
            let write = min(generation, l.write);
            let reservation = reserved.then(|| {
                let actual = Delivery {
                    delivered: v.delivered,
                    preempted: offer * dt,
                };
                state.delivery = Some(match state.delivery {
                    Some(old) => Delivery {
                        delivered: old.delivered + actual.delivered,
                        preempted: old.preempted + actual.preempted,
                    },
                    None => actual,
                });
                Reservation {
                    actual,
                    unavailable: max(0., required * dt - v.delivered),
                    read_margin: l.read - required,
                    delivery_margin: stored + (write - required) * dt,
                }
            });
            let (downlinked, unused, downlink_rate) = if reserved {
                (0., offer * dt, 0.)
            } else {
                (v.delivered, v.empty, v.drain_rate)
            };
            state.stored = v.fill;
            state.generated += generated;
            state.written += v.written;
            state.downlinked += downlinked;
            state.lost = state.lost + v.write_rejected + v.overflow;
            state.unused += unused;
            if !state.valid(l.capacity) {
                return Err(Error::Arithmetic(i));
            }
            let reserve_margin =
                (l.reserve > 0.).then(|| l.capacity - l.reserve - max(stored, v.fill));
            let write_margin = l.write - generation;
            let mut event = None;
            let mut check = |limit, margin: f64, delay: f64| {
                if margin < 0. {
                    let crossing = (a + delay).clamp(a, b);
                    if event.is_none_or(|e: Violation| crossing < e.crossing) {
                        event = Some(Violation {
                            row: result.rows.len(),
                            limit,
                            start: a,
                            crossing,
                        });
                    }
                }
            };
            if let Some(r) = reservation {
                check(Limit::Read, r.read_margin, 0.);
                if r.delivery_margin < 0. {
                    check(
                        Limit::Delivery,
                        r.delivery_margin,
                        stored / (required - write),
                    );
                }
            }
            let net = write - v.drain_rate;
            if let Some(m) = reserve_margin {
                let room = l.capacity - l.reserve - stored;
                check(
                    Limit::Reserve,
                    m,
                    if room <= 0. || net <= 0. {
                        0.
                    } else {
                        room / net
                    },
                );
            }
            if v.margin < 0. {
                check(Limit::Capacity, v.margin, (l.capacity - stored) / net);
            }
            check(Limit::Write, write_margin, 0.);
            result.first_violation = result.first_violation.or(event);
            result.rows.push(Row {
                span: i,
                contact,
                start: a,
                end: b,
                state,
                offer,
                downlink_rate,
                generated,
                written: v.written,
                downlinked,
                overflow: v.overflow,
                rejected: v.write_rejected,
                unused,
                reservation,
                reserve_margin,
                capacity_margin: v.margin,
                write_margin,
                violated: event.is_some(),
            });
            result.state = state;
            if b == s.end {
                break;
            }
            a = b;
        }
    }
    Ok(result)
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};
