use crate::{orbit::*, rate::*, ResultMap, Stats};
type Window = (f64, f64);

// Find the nearest bracketing maxima of nominal squared separation.
fn segment(pair: &[Orbit; 2], center: f64) -> Option<Window> {
    let a = pair[0].period();
    let b = pair[1].period();
    let step = (1.1 * a.max(b)).min(2.2 * a.min(b)) / 25.;
    let distance =
        |t| Some(pos(&(at(&pair[0].mean, t)?.0 - at(&pair[1].mean, t)?.0)).norm_squared());
    let mut ends = [0.; 2];
    for (end, sign) in ends.iter_mut().zip([-1., 1.]) {
        let mut prev = distance(0.)?;
        let mut mid = distance(step * sign)?;
        for i in 1..25 {
            let t = step * i as f64;
            let next = distance(sign * (t + step))?;
            if t > sign * center && mid > prev && mid >= next {
                let (mut l, mut h) = (t - step, t + step);
                for _ in 0..20 {
                    let d = (h - l) / 3.;
                    if distance(sign * (l + d))? > distance(sign * (h - d))? {
                        h -= d
                    } else {
                        l += d
                    }
                }
                *end = sign * 0.5 * (l + h);
                break;
            }
            prev = mid;
            mid = next;
        }
        if *end == 0. {
            return Some((-0.5 * a.min(b), 0.5 * a.min(b)));
        }
    }
    Some((ends[0], ends[1]))
}

fn peaks(s: &[Sample], cut: f64) -> Vec<usize> {
    (0..s.len())
        .filter(|&i| {
            s[i].rate > cut
                && (i == 0 || s[i - 1].rate < s[i].rate)
                && (i + 1 == s.len() || s[i + 1].rate <= s[i].rate)
        })
        .collect()
}
// Merge ripples with less than 1% prominence. Retain the higher summit
// and compare it with the next one across the entire intervening valley.
// This affects the review evidence only, never the time grid or count.
fn distinct_peaks(s: &[Sample], maxima: &[usize]) -> usize {
    let Some((&first, others)) = maxima.split_first() else {
        return 0;
    };
    let mut top = first;
    let mut count = 1;
    for &next in others {
        let valley = s[top..=next]
            .iter()
            .map(|x| x.rate)
            .fold(f64::INFINITY, f64::min);
        if valley <= 0.99 * s[top].rate.min(s[next].rate) {
            count += 1;
            top = next;
        } else if s[next].rate > s[top].rate {
            top = next;
        }
    }
    count
}
fn span(s: &[Sample], cut: f64) -> (usize, usize) {
    let first = s.iter().position(|x| x.rate > cut).unwrap_or(0);
    let last = s.iter().rposition(|x| x.rate > cut).unwrap_or(s.len() - 1);
    (first, last)
}
fn area(a: Sample, b: Sample) -> f64 {
    0.5 * (b.time - a.time) * (a.rate + b.rate)
}
fn refine(s: &[Sample], limits: Window, step: f64, resolution: f64) -> Vec<f64> {
    let n = s.len() - 1;
    let peak = s
        .iter()
        .enumerate()
        .max_by(|(_, a), (_, b)| {
            a.rate
                .total_cmp(&b.rate)
                .then_with(|| b.md2.total_cmp(&a.md2))
        })
        .unwrap()
        .0;
    let cut = s[peak].rate * CUTOFF;
    if (peak == 0 || s[0].rate > cut) && s[0].time > limits.0 {
        return vec![(s[0].time - step).max(limits.0)];
    }
    if (peak == n || s[n].rate > cut) && s[n].time < limits.1 {
        return vec![(s[n].time + step).min(limits.1)];
    }
    let mut add = vec![];
    let time = |i: usize| s[i].time;
    let midpoint = |i, j| 0.5 * (time(i) + time(j));
    if cut == 0. {
        // Resolve the minimum Mahalanobis distance even if the initial
        // exponential underflows. Bisect the steeper flank first.
        if !s[peak].md2.is_finite() {
            return add;
        }
        let mid = peak.clamp(1, n - 1);
        let (mut steep, mut other) = (mid - 1, mid + 1);
        if s[steep].md2 < s[other].md2 {
            std::mem::swap(&mut steep, &mut other)
        }
        let width = (time(mid) - time(steep)).abs();
        if (time(mid) - time(other)).abs() > 3. * width {
            add.push(midpoint(mid, other));
        } else if (s[steep].md2 - s[mid].md2).abs() >= 0.01 * s[peak].md2.max(1.)
            || width >= 0.1 * (time(n) - time(0))
        {
            add.push(midpoint(mid, steep));
        }
        return add;
    }
    // Resolve the flanks of the four largest peaks to a 20% rate change.
    let mut tops = peaks(s, 0.);
    tops.sort_by(|&i, &j| s[j].rate.total_cmp(&s[i].rate));
    for i in tops.into_iter().take(4) {
        for j in i.saturating_sub(1)..=(i + 1).min(n) {
            if j == i {
                continue;
            }
            if s[j].rate < 0.8 * s[i].rate
                || (i > 0
                    && i < n
                    && (time(i) - time(j)).abs() >= 2. * (time(i) - time(2 * i - j)).abs())
            {
                add.push(midpoint(i, j))
            }
        }
    }
    if !add.is_empty() {
        return add;
    }
    // A single trapezoidal node may account for at most 2% of the integral.
    let total: f64 = s.windows(2).map(|w| area(w[0], w[1])).sum();
    for (i, point) in s.iter().enumerate() {
        let l = i.saturating_sub(1);
        let h = (i + 1).min(n);
        if (time(h) - time(l)) * point.rate > 0.04 * total {
            if i > 0 {
                add.push(midpoint(l, i))
            }
            if i < n {
                add.push(midpoint(i, h))
            }
        }
    }
    if !add.is_empty() {
        return add;
    }
    // Then enforce the minimum resolution across the significant flux.
    let (a, b) = span(s, cut);
    let dt = (time((b + 1).min(n)) - time(a.saturating_sub(1))) / resolution;
    for (i, point) in s.iter().enumerate().take(b + 2).skip(a.saturating_sub(1)) {
        if point.rate > cut || i == a.saturating_sub(1) || i == (b + 1).min(n) {
            if i > 0 && time(i) - time(i - 1) > dt {
                add.push(midpoint(i - 1, i))
            }
            if i < n && time(i + 1) - time(i) > dt {
                add.push(midpoint(i, i + 1))
            }
        }
    }
    add
}

// Standard normal density at the two-sided 1e-6 tail quantile.
const CUTOFF: f64 = 2.5408750670668885e-6;
pub fn run(
    pair: [Orbit; 2],
    radius: f64,
    initial: Window,
    explicit: bool,
    cap: usize,
    adaptive: bool,
    profile: bool,
) -> Option<ResultMap> {
    let grid = if explicit { 1000 } else { 101 };
    let limits = if explicit {
        initial
    } else {
        segment(&pair, 0.5 * (initial.0 + initial.1))?
    };
    let (mut a, mut b) = (initial.0.max(limits.0), initial.1.min(limits.1));
    // A short local grid can miss distant peaks for co-orbital pairs.
    // This choice changes only the initial grid. Triggers and flux are unchanged.
    if a >= b
        || (b - a) > 0.05 * (limits.1 - limits.0)
        || (vel(&at(&pair[0].mean, 0.)?.0) - vel(&at(&pair[1].mean, 0.)?.0)).norm() < 0.05
    {
        (a, b) = limits
    }
    let step = (0.5 * (b - a)).max(0.012 * limits.1.max(-limits.0));
    let mut times: Vec<_> = (0..grid)
        .map(|i| a + (b - a) * (i as f64 / (grid - 1) as f64))
        .collect();
    times[grid - 1] = b;
    let nodes = rule();
    let mut stats = Stats {
        adaptive,
        profile,
        ..Stats::default()
    };
    let mut s = Vec::new();
    let mut refinements = 0;
    let mut reason = "converged";
    loop {
        if s.len() + times.len() > cap || refinements >= 250 {
            reason = "evaluation_budget_exhausted";
            break;
        }
        for time in times {
            let point = sample(&pair, time, radius, nodes, &mut stats);
            if !point.rate.is_finite() {
                return None;
            }
            s.push(point);
        }
        s.sort_by(|a, b| a.time.total_cmp(&b.time));
        times = refine(&s, limits, step, ((grid / 2).max(51)) as f64);
        if times.is_empty() {
            break;
        }
        times.sort_by(f64::total_cmp);
        times.dedup();
        times.retain(|t| s.binary_search_by(|x| x.time.total_cmp(t)).is_err());
        if times.is_empty() {
            reason = "time_resolution";
            break;
        }
        refinements += 1;
    }
    let mut out = ResultMap {
        evaluations: s.len(),
        refinements,
        pop_iterations: stats.iterations,
        pop_failures: stats.failures,
        segment_s: limits,
        reason,
        profile_ns: (stats.pop_ns, stats.sphere_ns),
        setup_ns: stats.setup_ns,
        fallback_ns: stats.fallback_ns,
        failed_ns: stats.failed_ns,
        steps: stats.steps,
        work: stats.work,
        ..ResultMap::default()
    };
    if s.is_empty() {
        return Some(out);
    }
    let peak = s.iter().max_by(|a, b| a.rate.total_cmp(&b.rate))?;
    let cut = peak.rate * CUTOFF;
    let n = s.len() - 1;
    let (mut l, mut h) = span(&s, cut);
    let nc: f64 = s.windows(2).map(|w| area(w[0], w[1])).sum();
    if !nc.is_finite() {
        return None;
    }
    if reason == "converged" {
        if s.windows(2)
            .any(|w| (w[0].failed || w[1].failed) && w[0].rate.max(w[1].rate) >= cut)
        {
            out.reason = "pop_failed"
        } else if nc == 0. {
            if s.iter()
                .all(|p| p.ms2.is_finite() && p.ms2 > SURFACE_CUTOFF)
            {
                out.reason = "below_numerical_range";
                return Some(out);
            }
            out.reason = "no_resolved_flux"
        }
    }
    let mut cumulative = 0.;
    let mut weighted = 0.;
    for i in 1..=n {
        let (a, b) = (s[i - 1], s[i]);
        cumulative += area(a, b);
        weighted += 0.5 * (b.time - a.time) * (a.rate * a.active as f64 + b.rate * b.active as f64);
        if cumulative > nc * 1e-6 && cumulative < nc * (1. - 1e-6) {
            l = l.min(i - 1);
            h = h.max((i + 1).min(n))
        }
    }
    out.nc = nc;
    out.duration_s = (s[l].time, s[h].time);
    out.t_peak_s = peak.time;
    let maxima = peaks(&s, cut);
    out.peaks = distinct_peaks(&s, &maxima);
    if profile {
        out.valleys = maxima
            .windows(2)
            .map(|indices| {
                let (i, j) = (indices[0], indices[1]);
                s[i..=j]
                    .iter()
                    .map(|p| p.rate)
                    .fold(f64::INFINITY, f64::min)
                    / s[i].rate.min(s[j].rate)
            })
            .collect();
    }
    out.edge = s[0].rate > cut || s[n].rate > cut;
    out.average_nodes = if nc > 0. { weighted / nc } else { 0. };
    Some(out)
}
