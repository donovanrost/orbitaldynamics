use orbital_trajectory::Source;
use orbital_trajectory_nif::{decode, Handle};
// Compact illumination specialization of EventSearch. The outer checked
// functions share complete observations but each has its own audit and charges.
use super::{
    indexed::{item, OUTPUT},
    read,
};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};
use std::collections::{HashMap, HashSet};
type Span = (f64, f64);
type Row = [u8; OUTPUT];
type Result<T> = std::result::Result<T, u8>;
const BUDGET: u8 = 1;
const RESOLUTION: u8 = 2;
const ITERATIONS: u8 = 3;
const DOMAIN: u8 = 4;
const LIMIT: u8 = 5;
const RETRY: u8 = 6;
const ALL: u16 = 511;
const CLIP: u16 = 512;
struct Policy {
    step: f64,
    tol: f64,
    lookback: f64,
    entry: f64,
    exit: f64,
    iterations: usize,
    budget: usize,
    blocks: bool,
    near: [f64; 9],
}
struct Batch<'a> {
    source: &'a Source<'a>,
    states: HashMap<u64, [u8; 128]>,
    remaining: usize,
}
impl Batch<'_> {
    fn state(&mut self, t: f64) -> Result<[u8; 128]> {
        let key = t.to_bits();
        if let Some(v) = self.states.get(&key) {
            return Ok(*v);
        }
        let v = orbital_trajectory_nif::encode(&self.source.ground_report(t).map_err(|_| DOMAIN)?);
        self.states.insert(key, v);
        Ok(v)
    }
}
struct Cache<'a, 'b> {
    batch: &'a mut Batch<'b>,
    site: &'a [u8],
    policy: &'a Policy,
    sources: HashSet<u64>,
    rows: HashMap<u64, Row>,
    checks: usize,
}
fn mask(row: &Row, i: usize) -> u16 {
    u16::from_be_bytes([row[i], row[i + 1]])
}
fn passed(row: &Row) -> bool {
    mask(row, 3) == ALL
}
impl Cache<'_, '_> {
    fn row(&mut self, t: f64) -> Result<&Row> {
        let key = t.to_bits();
        if let std::collections::hash_map::Entry::Vacant(slot) = self.rows.entry(key) {
            self.batch.remaining = self.batch.remaining.checked_sub(1).ok_or(RETRY)?;
            self.sources.insert(key);
            let current = self.batch.state(t)?;
            let prev = t - self.policy.lookback;
            let prior = if prev >= self.batch.source.first() {
                self.sources.insert(prev.to_bits());
                Some(self.batch.state(prev)?)
            } else {
                None
            };
            let mut row = [0; OUTPUT];
            item(
                &current,
                prior.as_ref().map(|p| p.as_slice()),
                self.site,
                &mut row,
            );
            if row[0] != 0 {
                return Err(DOMAIN);
            }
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
            Err(BUDGET)
        } else {
            Ok(())
        }
    }
}
#[derive(Clone, Copy, Debug)]
struct Root {
    lo: f64,
    hi: f64,
    t: f64,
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
        Err(RESOLUTION)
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
    Err(ITERATIONS)
}
#[derive(Clone, Debug)]
struct Edge {
    time: f64,
    clips: u16,
    roots: Vec<(usize, Root)>,
    gap: Option<Gap>,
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
enum Issue {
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
struct Gap {
    issue: Issue,
    lo: f64,
    hi: f64,
    ids: Vec<usize>,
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
struct Detector<'a, 'b, 'c> {
    cache: &'a mut Cache<'b, 'c>,
    id: usize,
    seen: HashMap<u64, Option<f64>>,
}
impl Detector<'_, '_, '_> {
    fn sample(&mut self, t: f64) -> Result<Option<f64>> {
        let k = t.to_bits();
        if let Some(v) = self.seen.get(&k) {
            return Ok(*v);
        }
        let row = self.cache.row(t)?;
        let v = (mask(row, 1) & (1 << self.id) != 0).then(|| read(&row[5..], 21 + self.id));
        self.seen.insert(k, v);
        self.cache.checks += 1;
        self.cache.check_budget()?;
        Ok(v)
    }
    fn run(
        &mut self,
        times: &[f64],
        gaps: &mut Vec<Gap>,
        strict: &mut Vec<Gap>,
    ) -> Result<Vec<Window>> {
        let p = self.cache.policy;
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
        return Err(RESOLUTION);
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
        return Err(RESOLUTION);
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
            return Err(LIMIT);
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
            return Err(RESOLUTION);
        }
        runs.push(row)
    }
    Ok((runs, scanned - skipped, skipped))
}
fn put(out: &mut Vec<u8>, n: usize) {
    out.extend((n as u32).to_be_bytes())
}
fn number(out: &mut Vec<u8>, x: f64) {
    out.extend(x.to_be_bytes())
}
fn write_gap(out: &mut Vec<u8>, g: &Gap) {
    number(out, g.lo);
    number(out, g.hi);
    out.push(match g.issue {
        Issue::Merged => 0,
        Issue::Scan => 1,
        Issue::Plateau => 2,
        Issue::Root => 3,
        Issue::Window => 4,
        Issue::Contradiction => 5,
        Issue::Bracket => 6,
        Issue::Strict => 7,
        Issue::Crossing(_) => 8,
    });
    if let Issue::Crossing(values) = g.issue {
        for v in values {
            number(out, v)
        }
    }
    out.push(g.ids.len() as u8);
    out.extend(g.ids.iter().map(|&x| x as u8));
}
fn write_edge(out: &mut Vec<u8>, e: &Edge) {
    number(out, e.time);
    out.extend(e.clips.to_be_bytes());
    out.push(e.roots.len() as u8);
    for (id, r) in &e.roots {
        out.push(*id as u8);
        number(out, r.lo);
        number(out, r.hi);
        number(out, r.t)
    }
    out.push(e.gap.is_some() as u8);
    if let Some(g) = &e.gap {
        write_gap(out, g)
    }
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
struct Request<'a> {
    start: f64,
    stop: f64,
    duration: f64,
    site: &'a [u8],
    inside: Vec<Span>,
}
fn group(
    batch: &mut Batch,
    p: &Policy,
    q: &Request,
    spans: &[Span],
    out: &mut Vec<u8>,
) -> Result<()> {
    let (runs, scanned, skipped) = grid(q.start, q.stop, p.step, spans, &q.inside)?;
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
            cache: &mut cache,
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
        return Err(BUDGET);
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
            1
        } else if b <= a {
            2
        } else if b - a < q.duration {
            3
        } else {
            let left = *endpoints.row(a)?;
            let right = *endpoints.row(b)?;
            probes.push((a, left));
            probes.push((b, right));
            if !passed(&left) || !passed(&right) {
                4
            } else {
                0
            }
        };
        records.push((l, r, a, b, reason))
    }
    let (es, ef) = endpoints.counts();
    if s + f + es + ef > p.budget {
        return Err(BUDGET);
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
            let bits = mask(row, 3);
            for (i, n) in failures.iter_mut().enumerate() {
                if bits & (1 << i) == 0 {
                    *n += 1
                }
            }
        }
    }
    out.push(unknown as u8);
    for n in [s, f, es, ef, cache.rows.len() + probes.len(), feasible]
        .into_iter()
        .chain(failures)
    {
        put(out, n)
    }
    number(out, scanned);
    number(out, skipped);
    put(out, gaps.len());
    for g in &gaps {
        write_gap(out, g)
    }
    put(out, records.len());
    for (l, r, a, b, mut reason) in records {
        let mut count = 0;
        if reason == 0 {
            for (t, row) in samples() {
                if t >= a && t <= b {
                    if !passed(row) {
                        reason = 5;
                        break;
                    }
                    count += 1
                }
            }
        }
        out.push(reason);
        if reason == 0 {
            put(out, count);
            write_edge(out, &l);
            write_edge(out, &r);
            out.extend_from_slice(&endpoints.rows[&a.to_bits()]);
            out.extend_from_slice(&endpoints.rows[&b.to_bits()]);
        }
    }
    Ok(())
}
fn spans(b: &[u8]) -> Result<Vec<Span>> {
    if !b.len().is_multiple_of(16) || b.len() > 16 * 4096 {
        return Err(LIMIT);
    }
    let mut out = vec![];
    let mut prev = f64::NEG_INFINITY;
    for r in b.as_chunks::<16>().0 {
        let (a, z) = (read(r, 0), read(r, 1));
        if !a.is_finite() || !z.is_finite() || a > z || a < prev {
            return Err(DOMAIN);
        }
        out.push((a, z));
        prev = z;
    }
    Ok(out)
}
fn pair(batch: &mut Batch, p: &Policy, b: &[u8]) -> Result<Vec<u8>> {
    if b.len() < 188 {
        return Err(DOMAIN);
    }
    let start = read(b, 0);
    let stop = read(b, 1);
    let duration = read(b, 2);
    if ![start, stop, duration].iter().all(|x| x.is_finite())
        || start >= stop
        || start < batch.source.first()
        || stop > batch.source.last()
        || duration <= 0.
    {
        return Err(DOMAIN);
    }
    let split = 188 + 16 * u32::from_be_bytes(b[184..188].try_into().unwrap()) as usize;
    if split > b.len() {
        return Err(DOMAIN);
    }
    let q = Request {
        start,
        stop,
        duration,
        site: &b[24..184],
        inside: spans(&b[split..])?,
    };
    let spans = spans(&b[188..split])?
        .into_iter()
        .filter(|&(a, b)| a <= stop && b >= start)
        .map(|(a, b)| (a.max(start), b.min(stop)))
        .collect::<Vec<_>>();
    let mut out = vec![0];
    let mut first = 0;
    for i in 1..=spans.len() {
        if i == spans.len()
            || (p.blocks && stop - start > 1800. && spans[i].0 - spans[i - 1].1 > 3. * p.step)
        {
            group(batch, p, &q, &spans[first..i], &mut out)?;
            first = i;
        }
    }
    Ok(out)
}
#[rustler::nif(schedule = "DirtyCpu")]
fn search<'a>(
    env: Env<'a>,
    src: Handle<'a>,
    controls: Binary<'a>,
    work: Binary<'a>,
) -> NifResult<Binary<'a>> {
    let src = decode(src)?;
    if controls.len() != 17 * 8
        || work.len() > 2_000_000
        || !(0..17).all(|i| read(&controls, i).is_finite())
    {
        return Err(Error::BadArg);
    }
    let p = Policy {
        step: read(&controls, 0),
        tol: read(&controls, 1),
        lookback: read(&controls, 2),
        entry: read(&controls, 3),
        exit: read(&controls, 4),
        iterations: read(&controls, 5) as usize,
        budget: read(&controls, 6) as usize,
        blocks: read(&controls, 7) == 1.,
        near: std::array::from_fn(|i| read(&controls, 8 + i)),
    };
    if p.step <= p.tol
        || p.tol <= 0.
        || p.lookback <= 0.
        || p.entry < 0.
        || p.exit < 0.
        || !(1..=128).contains(&p.iterations)
        || !(1..=100000).contains(&p.budget)
    {
        return Err(Error::BadArg);
    }
    // Singleton calls may spend a full search budget. Multi-pair calls
    // yield after 4096 observations, returning uncompleted work for retry.
    let single = work.len() >= 4
        && u32::from_be_bytes(work[..4].try_into().unwrap()) as usize == work.len() - 4;
    let mut batch = Batch {
        source: &src,
        states: HashMap::new(),
        remaining: if single { p.budget } else { 4096 },
    };
    let mut input = &work[..];
    let mut bytes = vec![];
    let mut count = 0;
    while !input.is_empty() {
        count += 1;
        if count > 32 || input.len() < 4 {
            return Err(Error::BadArg);
        }
        let n = u32::from_be_bytes(input[..4].try_into().unwrap()) as usize;
        if n > input.len() - 4 {
            return Err(Error::BadArg);
        }
        let row = pair(&mut batch, &p, &input[4..4 + n]).unwrap_or_else(|code| vec![code]);
        put(&mut bytes, row.len());
        bytes.extend(row);
        input = &input[4 + n..];
    }
    let mut out = OwnedBinary::new(bytes.len()).ok_or(Error::BadArg)?;
    out.copy_from_slice(&bytes);
    Ok(out.release(env))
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
        assert_eq!(grid(1e16, 1e16 + 4., 1., &[], &[]), Err(RESOLUTION));
        assert_eq!(grid(0., 10001., 1., &[(0., 10001.)], &[]), Err(LIMIT));
    }

    #[test]
    fn midpoint_evaluation_and_exact_zero_precede_width_termination() {
        let root = |iterations, value| bisect(0., 1., -1., 1., iterations, |_| Ok(value));
        assert_eq!(root(0, Some(0.)).unwrap_err(), ITERATIONS);
        assert!(root(1, None).unwrap().is_none());
        let r = root(1, Some(0.)).unwrap().unwrap();
        assert_eq!((r.lo, r.hi, r.t), (0.5, 0.5, 0.5));
        let r = root(1, Some(0.1)).unwrap().unwrap();
        assert_eq!((r.lo, r.hi, r.t), (0., 1., 0.5));
        assert_eq!(midpoint(1., 1.0_f64.next_up()), Err(RESOLUTION));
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
        let mut sun = [0; 64];
        sun[32..40].copy_from_slice(&30_f64.to_ne_bytes());
        let mut anchors = [0; 112];
        anchors[56..64].copy_from_slice(&30_f64.to_ne_bytes());
        let source = orbital_trajectory_nif::source(
            1,
            [&[1; 96], &[0; 144], &sun, &[0; 80]],
            &anchors,
            30.,
            (0, 1., 0.),
        )
        .unwrap();
        let mut batch = Batch {
            source: &source,
            states: HashMap::new(),
            remaining: 0,
        };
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
        let mut rows = HashMap::new();
        for (i, x) in samples.iter().enumerate() {
            let mut row = [0; OUTPUT];
            if let Some(value) = x {
                row[1..3].copy_from_slice(&(1_u16 << id).to_be_bytes());
                let offset = 5 + 8 * (21 + id);
                row[offset..offset + 8].copy_from_slice(&value.to_be_bytes());
            }
            rows.insert((i as f64).to_bits(), row);
        }
        let mut cache = Cache {
            batch: &mut batch,
            site: &[],
            policy: &policy,
            sources: HashSet::new(),
            rows,
            checks: 0,
        };
        let mut detector = Detector {
            cache: &mut cache,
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
