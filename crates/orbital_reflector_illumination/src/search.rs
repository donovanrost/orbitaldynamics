//! Search nine illumination margins on a fixed, caller-supplied cadence.
//! Sub-step events can be missed. Refinement tolerance controls the bracket,
//! not discovery. Each pair has independent audits but shares the batch allowance.
use crate::{Evaluation as Row, Observation, PointError, Site};
use orbital_trajectory::{ReportError, Source};
use std::collections::{HashMap, HashSet};
pub type Span = (f64, f64);
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum SearchError {
    Budget,
    Resolution,
    Iterations,
    /// Invalid policy, request interval or span ordering.
    InvalidInput,
    /// The trajectory could not supply a ground observation.
    Unavailable(ReportError),
    /// Observations were available but the site or point evaluation failed.
    Point(PointError),
    Limit,
    Retry,
}

impl core::fmt::Display for SearchError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Budget => f.write_str("illumination budget exhausted"),
            Self::Resolution => f.write_str("insufficient illumination resolution"),
            Self::Iterations => f.write_str("illumination iteration limit reached"),
            Self::InvalidInput => f.write_str("invalid illumination input"),
            Self::Unavailable(_) => f.write_str("illumination data unavailable"),
            Self::Point(_) => f.write_str("illumination pointing failed"),
            Self::Limit => f.write_str("illumination search limit reached"),
            Self::Retry => f.write_str("illumination search needs retry"),
        }
    }
}

impl core::error::Error for SearchError {
    fn source(&self) -> Option<&(dyn core::error::Error + 'static)> {
        match self {
            Self::Unavailable(cause) => Some(cause),
            Self::Point(cause) => Some(cause),
            Self::Budget
            | Self::Resolution
            | Self::Iterations
            | Self::InvalidInput
            | Self::Limit
            | Self::Retry => None,
        }
    }
}

use SearchError::*;
type Result<T> = std::result::Result<T, SearchError>;
/// All times and durations are in seconds. Near-zero thresholds follow Margin order.
#[derive(Clone, Copy, Debug)]
pub struct Policy {
    pub step: f64,
    pub tol: f64,
    pub lookback: f64,
    pub entry: f64,
    pub exit: f64,
    pub iterations: usize,
    pub budget: usize,
    pub blocks: bool,
    pub near: [f64; 9],
}
const CLIP: u16 = 512;
/// Shared observation cache. Failed pairs also consume allowance.
pub struct Batch<'a> {
    source: &'a Source<'a>,
    states: HashMap<u64, Observation>,
    remaining: usize,
}
impl Batch<'_> {
    fn state(&mut self, t: f64) -> Result<Observation> {
        let key = t.to_bits();
        if let Some(v) = self.states.get(&key) {
            return Ok(*v);
        }
        let v = Observation::from(&self.source.ground_report(t).map_err(Unavailable)?);
        self.states.insert(key, v);
        Ok(v)
    }
}
struct Cache<'a, 'b> {
    batch: &'a mut Batch<'b>,
    site: &'a Site,
    policy: &'a Policy,
    sources: HashSet<u64>,
    // Iteration over rows and Detector::seen must stay order-independent.
    // Only counts and existence checks may depend on their contents.
    rows: HashMap<u64, Row>,
    checks: usize,
}
fn passed(row: &Row) -> bool {
    row.feasible()
}
impl Cache<'_, '_> {
    fn row(&mut self, t: f64) -> Result<&Row> {
        let key = t.to_bits();
        if let std::collections::hash_map::Entry::Vacant(slot) = self.rows.entry(key) {
            self.batch.remaining = self.batch.remaining.checked_sub(1).ok_or(Retry)?;
            self.sources.insert(key);
            let current = self.batch.state(t)?;
            let prev = t - self.policy.lookback;
            let prior = if prev >= self.batch.source.first() {
                self.sources.insert(prev.to_bits());
                Some(self.batch.state(prev)?)
            } else {
                None
            };
            let row = self
                .site
                .evaluate(&current, prior.as_ref())
                .map_err(Point)?;
            slot.insert(row);
        }
        Ok(&self.rows[&key])
    }
    fn counts(&self) -> (usize, usize) {
        (self.sources.len(), self.rows.len() + 2 * self.checks)
    }
    fn check_budget(&self) -> Result<()> {
        let (s, f) = self.counts();
        if s + f > self.policy.budget {
            Err(Budget)
        } else {
            Ok(())
        }
    }
}
#[derive(Clone, Copy, Debug)]
pub struct Root {
    pub lo: f64,
    pub hi: f64,
    pub t: f64,
}
impl Root {
    fn contains(self, t: f64) -> bool {
        self.lo <= t && t <= self.hi
    }
}
fn opposite(a: f64, b: f64) -> bool {
    (a < 0. && b > 0.) || (a > 0. && b < 0.)
}
fn midpoint(a: f64, b: f64) -> Result<f64> {
    let t = a + (b - a) / 2.;
    if t <= a || t >= b {
        Err(Resolution)
    } else {
        Ok(t)
    }
}
fn bisect(
    mut a: f64,
    mut b: f64,
    mut left: f64,
    tol: f64,
    iterations: usize,
    mut eval: impl FnMut(f64) -> Result<Option<f64>>,
) -> Result<Option<Root>> {
    for _ in 0..iterations {
        let t = midpoint(a, b)?;
        let Some(v) = eval(t)? else { return Ok(None) };
        if v == 0. {
            return Ok(Some(Root { lo: t, hi: t, t }));
        }
        if b - a <= tol {
            return Ok(Some(Root { lo: a, hi: b, t }));
        }
        if opposite(left, v) {
            b = t
        } else {
            a = t;
            left = v
        }
    }
    Err(Iterations)
}
#[derive(Clone, Debug)]
pub struct Edge {
    pub time: f64,
    pub clips: u16,
    pub roots: Vec<(usize, Root)>,
    pub gap: Option<Gap>,
}
impl Edge {
    fn clip(time: f64, clips: u16) -> Self {
        Self {
            time,
            clips,
            roots: vec![],
            gap: None,
        }
    }
    fn select(&self, other: &Self, entry: bool) -> Self {
        if self.time == other.time {
            let mut edge = self.clone();
            edge.clips |= other.clips;
            edge.roots.extend_from_slice(&other.roots);
            edge
        } else if (self.time > other.time) == entry {
            self.clone()
        } else {
            other.clone()
        }
    }
}
type Window = (Edge, Edge);
#[derive(Clone, Debug)]
pub enum Issue {
    Merged,
    Scan,
    Plateau,
    Root,
    Window,
    Contradiction,
    Bracket,
    Strict,
    Crossing([f64; 4]),
}
#[derive(Clone, Debug)]
pub struct Gap {
    pub issue: Issue,
    pub lo: f64,
    pub hi: f64,
    pub ids: Vec<usize>,
}
fn intersect(a: &[Window], b: &[Window]) -> Vec<Window> {
    let (mut i, mut j) = (0, 0);
    let mut out = Vec::new();
    while i < a.len() && j < b.len() {
        let (l, r) = &a[i];
        let (x, y) = &b[j];
        if l.time.max(x.time) < r.time.min(y.time) {
            out.push((l.select(x, true), r.select(y, false)))
        }
        if r.time <= y.time {
            i += 1
        }
        if y.time <= r.time {
            j += 1
        }
    }
    out
}
fn subtract(windows: Vec<Window>, gaps: &[Gap], tol: f64) -> Vec<Window> {
    let mut out = Vec::new();
    for (mut l, r) in windows {
        for g in gaps {
            if g.hi < l.time {
                continue;
            }
            if g.lo > r.time {
                break;
            }
            let before = g.lo - tol;
            let after = g.hi + tol;
            if (g.lo > l.time && before >= g.lo) || (g.hi < r.time && after <= g.hi) {
                l.time = r.time;
                break;
            }
            let edge = |time| Edge {
                gap: Some(g.clone()),
                ..Edge::clip(time, 0)
            };
            if before > l.time {
                out.push((l, edge(before)))
            }
            l = edge(after);
            if l.time >= r.time {
                break;
            }
        }
        if l.time < r.time {
            out.push((l, r))
        }
    }
    out
}
struct Detector<'a, F> {
    policy: &'a Policy,
    observe: F,
    id: usize,
    seen: HashMap<u64, Option<f64>>,
}
impl<F: FnMut(f64) -> Result<Option<f64>>> Detector<'_, F> {
    fn sample(&mut self, t: f64) -> Result<Option<f64>> {
        let k = t.to_bits();
        if let Some(v) = self.seen.get(&k) {
            return Ok(*v);
        }
        let v = (self.observe)(t)?;
        self.seen.insert(k, v);
        Ok(v)
    }
    fn run(
        &mut self,
        times: &[f64],
        gaps: &mut Vec<Gap>,
        strict: &mut Vec<Gap>,
    ) -> Result<Vec<Window>> {
        let p = self.policy;
        let id = self.id;
        let near = |v: f64| v.abs() <= p.near[id];
        let mut gap = |lo, hi, issue| {
            gaps.push(Gap {
                issue,
                lo,
                hi,
                ids: vec![id],
            })
        };
        let values = times
            .iter()
            .map(|&t| self.sample(t))
            .collect::<Result<Vec<_>>>()?;
        let mut roots = vec![];
        let mut spans: Vec<Span> = vec![];
        for (i, cell) in times.windows(2).enumerate() {
            let (a, b) = (cell[0], cell[1]);
            let (Some(x), Some(y)) = (values[i], values[i + 1]) else {
                gap(a, b, Issue::Scan);
                continue;
            };
            if near(x) && near(y) {
                gap(a, b, Issue::Plateau);
                continue;
            }
            let mut cuts = [a, b, b];
            let mut root = None;
            if opposite(x, y) {
                root = bisect(a, b, x, p.tol, p.iterations, |t| self.sample(t))?;
                let Some(r) = root else {
                    gap(a, b, Issue::Root);
                    continue;
                };
                roots.push(r);
                cuts[1] = r.t;
            }
            for pair in cuts.windows(2) {
                let (l, h) = (pair[0], pair[1]);
                if l == h {
                    continue;
                }
                let Some(v) = self.sample(midpoint(l, h)?)? else {
                    gap(l, h, Issue::Window);
                    continue;
                };
                if ((l == a && opposite(x, v)) || (h == b && opposite(v, y)))
                    && !root.is_some_and(|r| r.contains(l) && r.contains(h))
                {
                    gap(l, h, Issue::Crossing([midpoint(l, h)?, v, x, y]));
                } else if v >= 0. {
                    if let Some(prev) = spans.last_mut().filter(|w| w.1 == l) {
                        prev.1 = h
                    } else {
                        spans.push((l, h))
                    }
                }
            }
        }
        for (i, &t) in times.iter().enumerate() {
            if values[i] == Some(0.)
                && ![i.wrapping_sub(1), i + 1]
                    .iter()
                    .any(|&j| values.get(j).copied().flatten().is_some_and(near))
            {
                roots.push(Root { lo: t, hi: t, t })
            }
        }
        let boundary = |t: f64| {
            roots.iter().copied().find(|r| r.t == t).or_else(|| {
                roots
                    .iter()
                    .copied()
                    .filter(|r| r.contains(t))
                    .min_by(|a, b| (a.t - t).abs().total_cmp(&(b.t - t).abs()))
            })
        };
        let mut out = vec![];
        for (lo, hi) in spans {
            let left = boundary(lo);
            let right = boundary(hi);
            let a = left.map_or(lo, |r| r.t);
            let b = right.map_or(hi, |r| r.t);
            if b <= a {
                continue;
            }
            let bad = self.seen.iter().any(|(&k, &v)| {
                let t = f64::from_bits(k);
                let uncertain =
                    left.is_some_and(|r| r.contains(t)) || right.is_some_and(|r| r.contains(t));
                let inside = a <= t && t <= b;
                match v {
                    None => inside || uncertain,
                    Some(value) => value < 0. && inside && !uncertain,
                }
            });
            if bad {
                gap(a, b, Issue::Contradiction);
                continue;
            }
            let edge = |t, r: Option<Root>, entry| match r {
                None => Some(Edge::clip(t, 1 << id)),
                Some(r) => {
                    let time = if entry { r.hi + p.tol } else { r.lo - p.tol };
                    if (entry && time <= r.hi) || (!entry && time >= r.lo) {
                        None
                    } else {
                        Some(Edge {
                            roots: vec![(id, r)],
                            ..Edge::clip(time, 0)
                        })
                    }
                }
            };
            if let (Some(l), Some(r)) = (edge(a, left, true), edge(b, right, false)) {
                if l.time < r.time {
                    out.push((l, r))
                }
            }
        }
        for r in roots {
            if self
                .seen
                .iter()
                .any(|(&k, v)| v.is_none() && r.contains(f64::from_bits(k)))
            {
                gap(r.lo, r.hi, Issue::Bracket)
            } else if id == 0 {
                strict.push(Gap {
                    issue: Issue::Strict,
                    lo: r.lo,
                    hi: r.hi,
                    ids: vec![id],
                })
            }
        }
        Ok(out)
    }
}

fn grid(
    start: f64,
    stop: f64,
    step: f64,
    spans: &[Span],
    inside: &[Span],
) -> Result<(Vec<Vec<f64>>, f64, f64)> {
    let count = ((stop - start) / step).ceil();
    if !(1.0..=10_000_000.).contains(&count) || start + step <= start || stop - step >= stop {
        return Err(Resolution);
    }
    let n = count as usize;
    let at = |i: usize| {
        if i == 0 {
            start
        } else {
            stop.min(start + i as f64 * step)
        }
    };
    if at(n) != stop || at(n - 1) >= stop {
        return Err(Resolution);
    }
    let index = |t: f64, strict: bool| {
        let (mut lo, mut hi) = (0, n + 1);
        while lo < hi {
            let m = (lo + hi) / 2;
            if at(m) < t || (strict && at(m) == t) {
                lo = m + 1
            } else {
                hi = m
            }
        }
        lo
    };
    let mut ranges: Vec<(usize, usize)> = vec![];
    for &(a, b) in spans {
        let i = index(a, false).saturating_sub(1);
        let j = index(b, true).min(n);
        if let Some(prev) = ranges.last_mut().filter(|r| r.1 >= i) {
            prev.1 = prev.1.max(j)
        } else {
            ranges.push((i, j))
        }
    }
    let mut runs = vec![];
    let (mut scanned, mut skipped, mut cells) = (0., 0., 0);
    for (i, j) in ranges {
        cells += j - i;
        if cells > 10_000 {
            return Err(Limit);
        }
        scanned += at(j) - at(i);
        let mut row = vec![];
        let mut k = i;
        for &(a, b) in inside {
            if k > j || a > at(j) {
                break;
            }
            if b < at(k) {
                continue;
            }
            while k <= j && at(k) < a {
                row.push(at(k));
                k += 1
            }
            let first = k;
            while k <= j && at(k) <= b {
                k += 1
            }
            if k > first {
                row.push(at(first))
            }
            if k > first + 1 {
                row.push(at(k - 1))
            }
            if k > first + 2 {
                skipped += at(k - 1) - at(first)
            }
        }
        row.extend((k..=j).map(at));
        if row.len() < 2 || row.windows(2).any(|w| w[0] >= w[1]) {
            return Err(Resolution);
        }
        runs.push(row)
    }
    Ok((runs, scanned - skipped, skipped))
}
fn merge(mut gaps: Vec<Gap>) -> Vec<Gap> {
    gaps.sort_by(|a, b| a.lo.total_cmp(&b.lo));
    let mut merged: Vec<Gap> = vec![];
    for gap in gaps {
        if let Some(last) = merged.last_mut().filter(|g| g.hi >= gap.lo) {
            last.issue = Issue::Merged;
            last.hi = last.hi.max(gap.hi);
            for id in gap.ids {
                if !last.ids.contains(&id) {
                    last.ids.push(id)
                }
            }
        } else {
            merged.push(gap)
        }
    }
    merged
}
pub struct Request<'a> {
    pub start: f64,
    pub stop: f64,
    pub duration: f64,
    pub site: &'a Site,
    pub inside: &'a [Span],
}
fn group(batch: &mut Batch, p: &Policy, q: &Request, spans: &[Span]) -> Result<Group> {
    let (runs, scanned, skipped) = grid(q.start, q.stop, p.step, spans, q.inside)?;
    let mut cache = Cache {
        batch,
        policy: p,
        site: q.site,
        sources: HashSet::new(),
        rows: HashMap::new(),
        checks: 0,
    };
    for &t in runs.iter().flatten() {
        cache.row(t)?;
    }
    let mut windows = vec![(Edge::clip(q.start, CLIP), Edge::clip(q.stop, CLIP))];
    let mut gaps = vec![];
    let mut strict = vec![];
    for id in 0..9 {
        let mut detector = Detector {
            policy: p,
            observe: |t| {
                let row = cache.row(t)?;
                let value = (row.known & (1 << id) != 0).then(|| row.margins[id]);
                cache.checks += 1;
                cache.check_budget()?;
                Ok(value)
            },
            id,
            seen: HashMap::new(),
        };
        let mut valid = vec![];
        for times in &runs {
            valid.extend(detector.run(times, &mut gaps, &mut strict)?)
        }
        windows = intersect(&windows, &valid);
    }
    let unknown = !gaps.is_empty();
    gaps.extend(strict);
    let gaps = merge(gaps);
    let windows = subtract(windows, &gaps, p.tol);
    let (s, f) = cache.counts();
    if s + f > p.budget {
        return Err(Budget);
    }
    let mut endpoints = Cache {
        batch: cache.batch,
        policy: p,
        site: q.site,
        sources: HashSet::new(),
        rows: HashMap::new(),
        checks: 0,
    };
    let mut probes = vec![];
    let mut records = vec![];
    for (l, r) in windows {
        let a = l.time + p.entry;
        let b = r.time - p.exit;
        let reason = if (p.entry > 0. && a <= l.time) || (p.exit > 0. && b >= r.time) {
            Some(Rejection::Resolution)
        } else if b <= a {
            Some(Rejection::Empty)
        } else if b - a < q.duration {
            Some(Rejection::Duration)
        } else {
            let left = *endpoints.row(a)?;
            let right = *endpoints.row(b)?;
            probes.push((a, left));
            probes.push((b, right));
            if !passed(&left) || !passed(&right) {
                Some(Rejection::Endpoint)
            } else {
                None
            }
        };
        records.push((l, r, a, b, reason))
    }
    let (es, ef) = endpoints.counts();
    if s + f + es + ef > p.budget {
        return Err(Budget);
    }
    let mut failures = [0; 9];
    let mut feasible = 0;
    let samples = || {
        cache
            .rows
            .iter()
            .map(|(&k, v)| (f64::from_bits(k), v))
            .chain(probes.iter().map(|(t, r)| (*t, r)))
    };
    for (_, row) in samples() {
        if passed(row) {
            feasible += 1
        } else {
            let bits = row.passed;
            for (i, n) in failures.iter_mut().enumerate() {
                if bits & (1 << i) == 0 {
                    *n += 1
                }
            }
        }
    }

    let mut windows = Vec::with_capacity(records.len());
    for (l, r, a, b, mut reason) in records {
        let mut count = 0;
        if reason.is_none() {
            for (t, row) in samples() {
                if t >= a && t <= b {
                    if !passed(row) {
                        reason = Some(Rejection::Interior);
                        break;
                    }
                    count += 1
                }
            }
        }

        windows.push(match reason {
            Some(r) => Err(r),
            None => Ok(Accepted {
                count,
                left: l,
                right: r,
                entry: endpoints.rows[&a.to_bits()],
                exit: endpoints.rows[&b.to_bits()],
            }),
        });
    }
    Ok(Group {
        unknown,
        sources: s,
        functions: f,
        endpoint_sources: es,
        endpoint_functions: ef,
        observations: cache.rows.len() + probes.len(),
        feasible,
        failures,
        scanned_s: scanned,
        skipped_s: skipped,
        gaps,
        windows,
    })
}
#[derive(Debug)]
pub struct Group {
    pub unknown: bool,
    pub sources: usize,
    pub functions: usize,
    pub endpoint_sources: usize,
    pub endpoint_functions: usize,
    pub observations: usize,
    pub feasible: usize,
    pub failures: [usize; 9],
    pub scanned_s: f64,
    pub skipped_s: f64,
    pub gaps: Vec<Gap>,
    pub windows: Vec<std::result::Result<Accepted, Rejection>>,
}
#[derive(Debug)]
pub struct Accepted {
    pub count: usize,
    pub left: Edge,
    pub right: Edge,
    pub entry: Row,
    pub exit: Row,
}
#[derive(Debug, Clone, Copy)]
pub enum Rejection {
    Resolution,
    Empty,
    Duration,
    Endpoint,
    Interior,
}

impl core::fmt::Display for Rejection {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Resolution => f.write_str("insufficient window resolution"),
            Self::Empty => f.write_str("empty illumination window"),
            Self::Duration => f.write_str("invalid window duration"),
            Self::Endpoint => f.write_str("invalid window endpoint"),
            Self::Interior => f.write_str("invalid window interior"),
        }
    }
}

impl core::error::Error for Rejection {}

impl Policy {
    pub fn validate(&self) -> Result<()> {
        let p = self;
        if ![p.step, p.tol, p.lookback, p.entry, p.exit]
            .iter()
            .chain(&p.near)
            .all(|x| x.is_finite())
            || p.step <= p.tol
            || p.tol <= 0.
            || p.lookback <= 0.
            || p.entry < 0.
            || p.exit < 0.
            || !(1..=128).contains(&p.iterations)
            || !(1..=100000).contains(&p.budget)
        {
            return Err(InvalidInput);
        }
        Ok(())
    }
}
pub fn validate_spans(spans: &[Span]) -> Result<()> {
    if spans.len() > 4096 {
        return Err(Limit);
    }
    let mut prev = f64::NEG_INFINITY;
    for &(a, z) in spans {
        if !a.is_finite() || !z.is_finite() || a > z || a < prev {
            return Err(InvalidInput);
        }
        prev = z;
    }
    Ok(())
}
impl<'a> Batch<'a> {
    pub fn new(source: &'a Source<'a>, allowance: usize) -> Self {
        Self {
            source,
            states: HashMap::new(),
            remaining: allowance,
        }
    }
    pub fn validate_interval(&self, start: f64, stop: f64, duration: f64) -> Result<()> {
        if ![start, stop, duration].iter().all(|x| x.is_finite())
            || start >= stop
            || start < self.source.first()
            || stop > self.source.last()
            || duration <= 0.
        {
            return Err(InvalidInput);
        }

        Ok(())
    }
    /// Supply ordered candidate intervals and certified interiors on the source clock.
    pub fn search(&mut self, p: &Policy, q: &Request, candidates: &[Span]) -> Result<Vec<Group>> {
        p.validate()?;
        let (start, stop) = (q.start, q.stop);
        self.validate_interval(start, stop, q.duration)?;
        validate_spans(q.inside)?;
        validate_spans(candidates)?;
        let spans = candidates
            .iter()
            .copied()
            .filter(|&(a, b)| a <= stop && b >= start)
            .map(|(a, b)| (a.max(start), b.min(stop)))
            .collect::<Vec<_>>();
        let mut out = vec![];
        let mut first = 0;
        for i in 1..=spans.len() {
            if i == spans.len()
                || (p.blocks && stop - start > 1800. && spans[i].0 - spans[i - 1].1 > 3. * p.step)
            {
                out.push(group(self, p, q, &spans[first..i])?);
                first = i;
            }
        }
        Ok(out)
    }
}
#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn touching_cells_and_proof_edges_keep_the_original_grid_origin() {
        let spans = [(13., 15.), (17., 19.)];
        let (rows, fine, skipped) = grid(11., 22., 2., &spans, &[(12., 20.)]).unwrap();
        assert_eq!(rows, [vec![11., 13., 19., 21.]]);
        assert_eq!((fine, skipped), (4., 6.));
        // A prior anchor may prove only from anchor + lookback. A proof
        // running past the shortened final cell still retains the last epoch.
        let spans = [(11., 22.)];
        let run = |proof| grid(11., 22., 2., &spans, &[proof]).unwrap();
        assert_eq!(run((10., 25.)), run((9., 24.)));
        assert_eq!(run((12., 25.)).0, [vec![11., 13., 22.]]);
        assert_eq!(run((9., 24.)).0, [vec![11., 22.]]);
        assert_eq!(grid(1e16, 1e16 + 4., 1., &[], &[]), Err(Resolution));
        assert_eq!(grid(0., 10001., 1., &[(0., 10001.)], &[]), Err(Limit));
    }

    #[test]
    fn midpoint_evaluation_and_exact_zero_precede_width_termination() {
        let root = |iterations, value| bisect(0., 1., -1., 1., iterations, |_| Ok(value));
        assert_eq!(root(0, Some(0.)).unwrap_err(), Iterations);
        assert!(root(1, None).unwrap().is_none());
        let r = root(1, Some(0.)).unwrap().unwrap();
        assert_eq!((r.lo, r.hi, r.t), (0.5, 0.5, 0.5));
        let r = root(1, Some(0.1)).unwrap().unwrap();
        assert_eq!((r.lo, r.hi, r.t), (0., 1., 0.5));
        assert_eq!(midpoint(1., 1.0_f64.next_up()), Err(Resolution));
    }

    #[test]
    fn tied_edges_and_unknown_contacts_preserve_order_and_need_representable_guards() {
        let window = |a, b, id| (Edge::clip(a, id), Edge::clip(b, id));
        let ws = intersect(&[window(0., 9., 1)], &[window(0., 8., 2)]);
        assert_eq!((ws[0].0.clips, ws[0].1.clips), (3, 2));
        let gap = |lo, hi, id| Gap {
            lo,
            hi,
            ids: vec![id],
            issue: Issue::Scan,
        };
        let gs = merge(vec![gap(3., 4., 2), gap(4., 5., 1), gap(5., 5., 2)]);
        assert_eq!(gs[0].ids, [2, 1]);
        assert!(matches!(gs[0].issue, Issue::Merged));
        assert!(subtract(ws.clone(), &gs, 1e-20).is_empty());
        let split = subtract(ws, &gs, 0.25);
        assert_eq!((split[0].1.time, split[1].0.time), (2.75, 5.25));
        assert!(split[0].1.gap.is_some() && split[1].0.gap.is_some());
    }

    // Supply the same compact margins as the point kernel so the detector
    // can be exercised at contacts that are unlikely in real trajectories.
    fn detect(id: usize, samples: &[Option<f64>]) -> (Vec<Window>, Vec<Gap>, Vec<Gap>) {
        let policy = Policy {
            step: 2.,
            tol: 0.01,
            lookback: 1.,
            entry: 0.,
            exit: 0.,
            iterations: 32,
            budget: 1000,
            blocks: false,
            near: [1e-12; 9],
        };
        let mut detector = Detector {
            policy: &policy,
            observe: |t: f64| Ok(samples[t as usize]),
            id,
            seen: HashMap::new(),
        };
        let times: Vec<_> = (0..samples.len()).step_by(2).map(|i| i as f64).collect();
        let (mut gaps, mut strict) = (vec![], vec![]);
        let ws = detector.run(&times, &mut gaps, &mut strict).unwrap();
        (ws, gaps, strict)
    }

    #[test]
    fn grazing_plateaus_hidden_crossings_unknowns_and_strict_contacts() {
        let (p, z, n) = (Some(1.), Some(0.), Some(-1.));
        assert!(matches!(detect(1, &[z, z, z]).1[0].issue, Issue::Plateau));
        assert!(matches!(
            detect(1, &[p, n, p]).1[0].issue,
            Issue::Crossing(_)
        ));
        assert!(matches!(detect(1, &[p, None, p]).1[0].issue, Issue::Window));
        assert!(matches!(detect(1, &[None, p, p]).1[0].issue, Issue::Scan));
        assert!(matches!(detect(1, &[p, None, n]).1[0].issue, Issue::Root));
        let (ws, gaps, strict) = detect(0, &[p, p, z, p, p]);
        assert!(gaps.is_empty());
        assert!(matches!(strict[0].issue, Issue::Strict));
        assert_eq!(subtract(ws, &strict, 0.01).len(), 2);
        assert!(detect(1, &[p, p, z, p, p]).2.is_empty());
    }
}
