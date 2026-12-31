use crate::{Cartesian, Six};
use orbital_trajectory::ephemeris::{
    shifted, Clock, Domain, Ephemeris, Epoch, Frame, Instant, OrbitError, Position, Scale, Span,
    State, StateEphemeris,
};
use std::array::from_fn;

/// Two elapsed bounds and eight triples each for position and velocity.
pub const ROW_BYTES: usize = 50 * 8;

pub(crate) struct Segment {
    start: f64,
    stop: f64,
    p: [Six; 8],
}
impl Segment {
    pub(crate) fn new(
        (start, stop): (f64, f64),
        h: f64,
        y: Six,
        next: Six,
        k0: Six,
        k12: Six,
        d: [Six; 4],
    ) -> Option<Self> {
        let delta: Six = from_fn(|i| next[i] - y[i]);
        let left: Six = from_fn(|i| k0[i] * h - delta[i]);
        let right = from_fn(|i| delta[i] - h * k12[i] - left[i]);
        let [a, b, c, e] = d.map(|row| row.map(|v| v * h));
        let p = [y, delta, left, right, a, b, c, e];
        p.iter()
            .flatten()
            .all(|x| x.is_finite())
            .then_some(Self { start, stop, p })
    }
    pub(crate) fn eval(&self, t: f64) -> Option<Cartesian> {
        self.eval_fraction((t - self.start) / (self.stop - self.start))
    }
    pub(crate) fn eval_fraction(&self, u: f64) -> Option<Cartesian> {
        let w = 1. - u;
        let y: Six = from_fn(|i| {
            let [y, a, b, c, d, e, f, g] = self.p.map(|row| row[i]);
            y + u * (a + w * (b + u * (c + w * (d + u * (e + w * (f + u * g))))))
        });
        y.into_iter().all(f64::is_finite).then(|| y.into())
    }
}

/// Lookup in producer-owned little-endian history. Checks the envelope,
/// search keys visited and selected row, without scanning unrelated rows.
/// The caller owns coverage and the exact last emitted state.
pub fn sample_packed(rows: &[u8], t: f64) -> Option<Cartesian> {
    if rows.is_empty() || !rows.len().is_multiple_of(ROW_BYTES) || !t.is_finite() {
        return None;
    }
    let read = |row: usize, i: usize| {
        let j = row * ROW_BYTES + 8 * i;
        f64::from_le_bytes(rows[j..j + 8].try_into().unwrap())
    };
    let mut lo = 0;
    let mut hi = rows.len() / ROW_BYTES - 1;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let stop = read(mid, 1);
        if !stop.is_finite() {
            return None;
        }
        if t <= stop {
            hi = mid;
        } else {
            lo = mid + 1;
        }
    }
    let start = read(lo, 0);
    let stop = read(lo, 1);
    if !(start >= 0. && start <= t && t <= stop && start < stop && stop.is_finite()) {
        return None;
    }
    let p = from_fn(|i| from_fn(|j| read(lo, 2 + 24 * (j / 3) + 3 * i + j % 3)));
    Segment { start, stop, p }.eval(t)
}

/// Retained support ends at the last sample, even if a step extended further.
pub struct History {
    rows: Vec<u8>,
    pub(crate) end: f64,
    pub(crate) last: Cartesian,
}
impl History {
    pub(crate) fn new(last: Cartesian) -> Self {
        Self {
            rows: Vec::new(),
            end: 0.,
            last,
        }
    }
    pub(crate) fn push(&mut self, s: &Segment) {
        self.rows.reserve(ROW_BYTES);
        for v in [s.start, s.stop] {
            self.rows.extend_from_slice(&v.to_le_bytes());
        }
        for j in [0, 3] {
            for row in &s.p {
                for v in &row[j..j + 3] {
                    self.rows.extend_from_slice(&v.to_le_bytes());
                }
            }
        }
    }
    pub fn packed(&self) -> &[u8] {
        &self.rows
    }
    pub fn duration_s(&self) -> f64 {
        self.end
    }
    pub fn at(&self, t: f64) -> Option<Cartesian> {
        if t == self.end {
            Some(self.last)
        } else if t >= 0. && t < self.end {
            sample_packed(&self.rows, t)
        } else {
            None
        }
    }
}

/// Explicit binding for Earth-centred EME2000 states only. The caller
/// declares the physical frame and reference label, with no transformation.
pub struct EarthView<'a> {
    history: &'a History,
    domain: Domain,
}
impl<'a> EarthView<'a> {
    pub fn eme2000(history: &'a History, zero: Instant, scale: Scale) -> Result<Self, OrbitError> {
        let clock = Clock::Relative { zero, scale };
        let start = clock.split(zero)?;
        let end = clock.split(shifted(zero, history.end).map_err(|_| OrbitError::InvalidQuery)?)?;
        let domain = Domain {
            frame: Frame::Eme2000,
            clock,
            span: Span {
                start,
                end,
                include_start: true,
                include_end: true,
            },
        };
        Ok(Self { history, domain })
    }
}
impl Ephemeris for EarthView<'_> {
    fn domain(&self) -> Domain {
        self.domain
    }
    fn position_at(&self, at: Epoch) -> Result<Position, OrbitError> {
        Ok(self.state_at(at)?.position)
    }
}
impl StateEphemeris for EarthView<'_> {
    fn state_at(&self, at: Epoch) -> Result<State, OrbitError> {
        let clock = self.domain.clock;
        let t = if let Some(label) = at.original(clock)? {
            let end = self.domain.span.end.dated(clock)?;
            let start = self.domain.span.start.dated(clock)?;
            if (label.sec, label.fs) < (start.sec, start.fs)
                || (label.sec, label.fs) > (end.sec, end.fs)
            {
                return Err(OrbitError::OutsideSpan(at));
            }
            if label == end {
                self.history.end
            } else {
                at.projected(clock)?
            }
        } else {
            at.coordinate_s()
        };
        let y = self.history.at(t).ok_or(OrbitError::OutsideSpan(at))?;
        Ok(State {
            position: Position {
                epoch: at,
                position_km: y.position_km,
            },
            velocity_km_s: y.velocity_km_s,
        })
    }
}
