use super::*;
#[derive(Debug, Clone, Copy)]
pub struct Controls {
    /// Near-zero threshold for detecting unresolved adjacent samples.
    pub value_tolerance_deg: f64,
    pub step_s: f64,
    pub limits: Limits,
    pub max_evaluations: usize,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Direction {
    Increasing,
    Decreasing,
    Touching,
    Boundary,
}
#[derive(Debug, Clone, Copy)]
pub struct Crossing {
    pub time_s: f64,
    pub bracket_s: [f64; 2],
    pub direction: Direction,
    pub elevation_deg: f64,
    pub exact_sample: bool,
}
#[derive(Debug, Clone, Copy)]
pub struct Boundary {
    pub time_s: f64,
    pub crossing: Option<Crossing>,
}
#[derive(Debug)]
pub struct Window {
    pub start: Boundary,
    pub end: Boundary,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Reason {
    Nonisolated,
    IterationLimit,
    RootResolution,
    WindowResolution,
    Unresolved,
    Contradiction,
}
#[derive(Debug)]
pub struct Issue {
    pub interval_s: [f64; 2],
    pub reason: Reason,
}
#[derive(Debug)]
pub struct Report {
    pub model: Model,
    pub windows: Vec<Window>,
    pub events: Vec<Crossing>,
    pub issues: Vec<Issue>,
    /// Grid time in seconds and elevation in degrees, including both endpoints.
    pub samples: Vec<(f64, f64)>,
    pub evaluations: usize,
}
/// Prepares scan positions once. Each site search has a separate evaluation
/// budget and audit. Only the shared grid and lazy midpoints persist across sites.
pub struct Grid<'a> {
    arc: &'a Arc<'a>,
    controls: Controls,
    positions: Vec<(f64, V)>,
    midpoints: Vec<Option<V>>,
}
impl Arc<'_> {
    fn position(&self, t: f64) -> Result<V> {
        let (e, r) = self.anchors.at(if t.abs() < 8. {
            instant(t).ok_or(Error::Resolution)?.project()
        } else {
            t
        })?;
        self.fixed(e, r)
    }
    pub fn grid(&self, controls: Controls) -> Result<Grid<'_>> {
        let start = self.anchors.rows[0].epoch.project();
        let stop = self.anchors.rows.last().unwrap().epoch.project();
        let step = controls.step_s;
        controls.limits.validate(128)?;
        if !controls.value_tolerance_deg.is_finite() || controls.value_tolerance_deg < 0. {
            return Err(Error::InvalidInput);
        }
        let n = ((stop - start) / step).ceil() as usize;
        if !(1..=10000).contains(&n) || controls.limits.tolerance_s >= step {
            return Err(Error::InvalidInput);
        }
        if controls.max_evaluations < 2 * (n + 1) {
            return Err(Error::Budget);
        }
        let mut positions: Vec<(f64, V)> = Vec::with_capacity(n + 1);
        for i in 0..=n {
            let t = if i == 0 {
                start
            } else {
                (start + i as f64 * step).min(stop)
            };
            if i > 0 && t <= positions[i - 1].0 || i == n && t != stop {
                return Err(Error::Resolution);
            }
            positions.push((t, self.position(t)?));
        }
        Ok(Grid {
            arc: self,
            controls,
            positions,
            midpoints: vec![None; n],
        })
    }
}
fn opposite(a: f64, b: f64) -> bool {
    a < 0. && b > 0. || a > 0. && b < 0.
}
fn direction(a: f64, b: f64) -> Direction {
    if !opposite(a, b) {
        Direction::Touching
    } else if a < 0. {
        Direction::Increasing
    } else {
        Direction::Decreasing
    }
}
impl Grid<'_> {
    /// Search the nonnegative elevation margin. A nonempty issue list
    /// means the search is incomplete. Short excursions can go undetected.
    pub fn ground_search(&mut self, site: Site) -> Result<Report> {
        let samples = self
            .positions
            .iter()
            .map(|&(t, r)| Ok((t, site.elevation(r)?)))
            .collect::<Result<Vec<_>>>()?;
        let mut evaluations = samples.len();
        let mut bad: Vec<_> = samples
            .iter()
            .filter(|s| s.1 < site.mask)
            .map(|s| s.0)
            .collect();
        let mut parts: Vec<[f64; 2]> = vec![];
        let mut events = vec![];
        let mut issues = vec![];
        let limits = self.controls.limits;
        let near_zero = self.controls.value_tolerance_deg;
        let mut cache = Vec::new();
        for (i, pair) in samples.windows(2).enumerate() {
            let [(a, ea), (b, eb)] = [pair[0], pair[1]];
            let (ga, gb) = (ea - site.mask, eb - site.mask);
            let mut issue = |l, r, reason| {
                issues.push(Issue {
                    interval_s: [l, r],
                    reason,
                })
            };
            if ga.abs() <= near_zero && gb.abs() <= near_zero {
                issue(a, b, Reason::Nonisolated);
                continue;
            }
            cache.clear();
            let mut eval = |t: f64, shared: bool| -> Result<f64> {
                if let Some(&(_, v)) = cache.iter().find(|&&(x, _)| x == t) {
                    return Ok(v);
                }
                if 2 * evaluations + 2 > self.controls.max_evaluations {
                    return Err(Error::Budget);
                }
                evaluations += 1;
                let r = if shared {
                    match self.midpoints[i] {
                        Some(r) => r,
                        None => {
                            let r = self.arc.position(t)?;
                            self.midpoints[i] = Some(r);
                            r
                        }
                    }
                } else {
                    self.arc.position(t)?
                };
                let e = site.elevation(r)?;
                if e < site.mask {
                    bad.push(t)
                }
                if !shared {
                    cache.push((t, e))
                }
                Ok(e)
            };
            let mut cuts = [a, b, b];
            let crossing = opposite(ga, gb);
            if crossing {
                let (mut l, mut r, mut gl) = (a, b, ga);
                let mut found = false;
                for _ in 0..limits.max_iterations {
                    let t = l + (r - l) / 2.;
                    if t <= l || t >= r {
                        issue(a, b, Reason::RootResolution);
                        found = true;
                        break;
                    }
                    let e = eval(t, false)?;
                    let g = e - site.mask;
                    if g == 0. || r - l <= limits.tolerance_s {
                        events.push(Crossing {
                            time_s: t,
                            bracket_s: if g == 0. { [t, t] } else { [l, r] },
                            direction: direction(ga, gb),
                            elevation_deg: e,
                            exact_sample: false,
                        });
                        cuts[1] = t;
                        found = true;
                        break;
                    }
                    if opposite(gl, g) {
                        r = t
                    } else {
                        l = t;
                        gl = g
                    }
                }
                if !found {
                    issue(a, b, Reason::IterationLimit)
                }
                if cuts[1] == b {
                    continue;
                }
            }
            for lr in cuts.windows(2).take(if crossing { 2 } else { 1 }) {
                let (l, r) = (lr[0], lr[1]);
                let m = l + (r - l) / 2.;
                if m <= l || m >= r {
                    issue(l, r, Reason::WindowResolution);
                    continue;
                }
                let g = eval(m, !crossing)? - site.mask;
                if (l == a && opposite(ga, g) || r == b && opposite(g, gb))
                    && !(crossing
                        && events
                            .last()
                            .is_some_and(|e| e.bracket_s[0] <= l && e.bracket_s[1] >= r))
                {
                    issue(l, r, Reason::Unresolved)
                } else if g >= 0. {
                    if let Some(last) = parts.last_mut().filter(|w| w[1] == l) {
                        last[1] = r
                    } else {
                        parts.push([l, r])
                    }
                }
            }
        }
        for (i, &(t, e)) in samples.iter().enumerate() {
            if e != site.mask {
                continue;
            }
            let prev = i.checked_sub(1).map(|j| samples[j].1 - site.mask);
            let next = samples.get(i + 1).map(|s| s.1 - site.mask);
            if [prev, next]
                .into_iter()
                .flatten()
                .any(|v| v.abs() <= near_zero)
            {
                continue;
            }
            events.push(Crossing {
                time_s: t,
                bracket_s: [t, t],
                direction: prev
                    .zip(next)
                    .map_or(Direction::Boundary, |(x, y)| direction(x, y)),
                elevation_deg: e,
                exact_sample: true,
            });
        }
        // A strict crossing cannot share its cell with an exact sample hit.
        // Sorting therefore preserves the scalar crossings-first tie order
        // among candidates for an edge (adjacent crossings remain ordered).
        events.sort_by(|a, b| a.time_s.total_cmp(&b.time_s));
        let edge = |t| {
            let i = events.partition_point(|e| e.bracket_s[1] < t);
            let crossing = events[i..]
                .iter()
                .take_while(|e| e.bracket_s[0] <= t)
                .min_by(|a, b| (a.time_s - t).abs().total_cmp(&(b.time_s - t).abs()))
                .copied();
            Boundary {
                time_s: crossing.map_or(t, |e| e.time_s),
                crossing,
            }
        };
        bad.sort_unstable_by(f64::total_cmp);
        let mut windows = vec![];
        for [l, r] in parts {
            let (start, end) = (edge(l), edge(r));
            let (l, r) = (start.time_s, end.time_s);
            if l >= r {
                continue;
            }
            let violation = bad[bad.partition_point(|&t| t < l)..]
                .iter()
                .take_while(|&&t| t <= r)
                .any(|&t| {
                    ![start, end].iter().any(|b| {
                        b.crossing
                            .is_some_and(|e| t >= e.bracket_s[0] && t <= e.bracket_s[1])
                    })
                });
            if violation {
                issues.push(Issue {
                    interval_s: [l, r],
                    reason: Reason::Contradiction,
                })
            } else {
                windows.push(Window { start, end })
            }
        }
        issues.sort_by(|a, b| a.interval_s[0].total_cmp(&b.interval_s[0]));
        Ok(Report {
            model: self.arc.model(),
            samples,
            evaluations,
            windows,
            events,
            issues,
        })
    }
}
