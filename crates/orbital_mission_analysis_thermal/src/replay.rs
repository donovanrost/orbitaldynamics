use super::*;

#[derive(Debug, Clone, Copy)]
pub struct Node {
    pub capacity_j_k: f64,
    pub conductance_w_k: f64,
    pub sink_k: f64,
    pub survival_k: [f64; 2],
    pub operating_k: [f64; 2],
}
#[derive(Debug, Clone, Copy)]
pub struct Heater {
    pub node: usize,
    pub on_k: f64,
    pub off_k: f64,
    pub power_w: f64,
}
#[derive(Debug, Default, Clone, Copy)]
pub struct Forcing {
    pub heat_w: f64,
    pub extra_conductance_w_k: f64,
    pub emission_w_k4: f64,
    pub operating: bool,
}
/// Half-open held input. None denotes unknown heat coverage.
#[derive(Clone, Copy, Debug)]
pub struct Row<'a> {
    pub start_s: f64,
    pub end_s: f64,
    pub forcing: Option<&'a [Forcing]>,
    pub enabled: &'a [bool],
}
#[derive(Clone, Debug, PartialEq)]
pub struct Decision {
    pub latches: Vec<bool>,
    pub load_w: f64,
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Limit {
    pub margin_k: f64,
    pub resolved: bool,
    pub first_crossing_s: Option<f64>,
    pub outside_s: f64,
}
#[derive(Clone, Debug, PartialEq)]
pub struct History {
    pub min_k: f64,
    pub max_k: f64,
    /// Survival cold/hot, operating cold/hot. None until first applicable row.
    pub limits: [Option<Limit>; 4],
}
#[derive(Clone, Debug, PartialEq)]
pub struct State {
    pub time_s: f64,
    pub temperatures_k: Vec<f64>,
    pub latches: Vec<bool>,
    pub heater_energy_j: f64,
    pub retries: usize,
    pub history: Vec<History>,
}
impl State {
    /// Minimum historical margin, ties by node then bound declaration order.
    /// Ground reports instead break node ties in map-key order (lexicographic
    /// binary IDs for the supported small maps). To reproduce that selection,
    /// compare equal margins by the corresponding ID without reordering edges.
    pub fn limiting(&self) -> Option<(usize, usize, Limit)> {
        self.history
            .iter()
            .enumerate()
            .flat_map(|(i, h)| {
                h.limits
                    .iter()
                    .enumerate()
                    .filter_map(move |(j, l)| l.map(|v| (i, j, v)))
            })
            .min_by(|a, b| {
                a.2.margin_k
                    .partial_cmp(&b.2.margin_k)
                    .unwrap_or(std::cmp::Ordering::Equal)
            })
    }
}
#[derive(Debug, Clone, PartialEq)]
pub struct Report {
    pub decision: Decision,
    pub temperatures_k: Vec<f64>,
    /// This row's extrema, methods and margins. Crossing and duration are cumulative.
    pub evidence: Vec<History>,
    pub accepted: usize,
    pub retries: usize,
    pub input_j: f64,
    pub rejected_j: f64,
    pub stored_j: f64,
    pub residual_j: f64,
}
#[derive(Debug, PartialEq)]
pub struct Batch {
    /// One entry per committed interval, including violations.
    pub reports: Vec<Report>,
    pub terminal: State,
    pub stop: Option<(usize, Failure)>,
}
pub struct Network {
    nodes: Vec<Node>,
    heaters: Vec<Heater>,
    solver: Integrator,
}
impl Network {
    pub fn new(
        nodes: Vec<Node>,
        edges: Vec<Coupling>,
        heaters: Vec<Heater>,
        tolerance_k: f64,
        budget: usize,
    ) -> Result<Self, Failure> {
        let solver = Integrator::new(nodes.len(), edges, tolerance_k, budget)?;
        if nodes.iter().any(|n| {
            let [a, b] = n.survival_k;
            let [l, h] = n.operating_k;
            !positive(n.capacity_j_k)
                || !nonnegative(n.conductance_w_k)
                || !nonnegative(n.sink_k)
                || !(positive(a) && a <= l && l <= h && h <= b && positive(b))
        }) || heaters.len() > 16
            || heaters.iter().any(|h| {
                h.node >= nodes.len()
                    || !positive(h.on_k)
                    || !positive(h.off_k)
                    || h.on_k >= h.off_k
                    || !positive(h.power_w)
            })
        {
            return Err(Failure::Invalid);
        }
        Ok(Self {
            nodes,
            heaters,
            solver,
        })
    }
    pub fn initial(
        &self,
        time_s: f64,
        temperatures_k: Vec<f64>,
        latches: Vec<bool>,
    ) -> Result<State, Failure> {
        let history = temperatures_k
            .iter()
            .map(|&t| History {
                min_k: t,
                max_k: t,
                limits: [None; 4],
            })
            .collect();
        let state = State {
            time_s,
            temperatures_k,
            latches,
            heater_energy_j: 0.,
            retries: 0,
            history,
        };
        self.validate(&state)?;
        Ok(state)
    }
    fn validate(&self, s: &State) -> Result<(), Failure> {
        if s.temperatures_k.len() != self.nodes.len()
            || s.history.len() != self.nodes.len()
            || s.latches.len() != self.heaters.len()
            || !s.time_s.is_finite()
            || !nonnegative(s.heater_energy_j)
            || s.history.iter().zip(&s.temperatures_k).any(|(h, &t)| {
                !(positive(h.min_k) && h.min_k <= t && t <= h.max_k && positive(h.max_k))
                    || h.limits.iter().flatten().any(|l| {
                        !l.margin_k.is_finite()
                            || !nonnegative(l.outside_s)
                            || l.first_crossing_s
                                .is_some_and(|f| !f.is_finite() || f > s.time_s)
                    })
            })
        {
            return Err(Failure::Invalid);
        }
        Ok(())
    }
    /// Sample from the committed left edge. Does not need electrical heat.
    pub fn preview(&self, s: &State, end_s: f64, enabled: &[bool]) -> Result<Decision, Failure> {
        self.validate(s)?;
        if !nonnegative(end_s - s.time_s) || enabled.len() != self.heaters.len() {
            return Err(Failure::Invalid);
        }
        let mut latches = s.latches.clone();
        let mut load_w = 0.;
        for ((h, latch), &active) in self.heaters.iter().zip(&mut latches).zip(enabled) {
            let (next, w) = thermostat(
                s.temperatures_k[h.node],
                *latch,
                h.on_k,
                h.off_k,
                h.power_w,
                active && end_s > s.time_s,
            );
            *latch = next;
            load_w += w;
        }
        if !load_w.is_finite() {
            return Err(Failure::Invalid);
        }
        Ok(Decision { latches, load_w })
    }
    /// Commit only after all thermal calculations and evidence succeed.
    pub fn advance(&mut self, s: &mut State, row: Row<'_>) -> Result<Report, Failure> {
        self.advance_with_exchange(s, row, None)
    }

    /// Apply signed external heat (node index, watts) after all enabled
    /// heaters, preserving the addition order of the paired ground model.
    pub fn advance_with_exchange(
        &mut self,
        s: &mut State,
        row: Row<'_>,
        exchange: Option<(usize, f64)>,
    ) -> Result<Report, Failure> {
        if row.start_s != s.time_s {
            return Err(Failure::Invalid);
        }
        let decision = self.preview(s, row.end_s, row.enabled)?;
        let f = row.forcing.ok_or(Failure::Missing)?;
        let dt = row.end_s - row.start_s;
        if f.len() != self.nodes.len() || f.iter().any(|v| !nonnegative(v.extra_conductance_w_k)) {
            return Err(Failure::Invalid);
        }
        let mut nodes: Vec<_> = self
            .nodes
            .iter()
            .zip(f)
            .map(|(n, v)| {
                (
                    n.capacity_j_k,
                    v.heat_w,
                    n.conductance_w_k + v.extra_conductance_w_k,
                    n.sink_k,
                    v.emission_w_k4,
                )
            })
            .collect();
        for ((h, &on), &enabled) in self.heaters.iter().zip(&decision.latches).zip(row.enabled) {
            if dt > 0. && on && enabled {
                nodes[h.node].1 += h.power_w;
            }
        }
        if let Some((index, watts)) = exchange {
            if !watts.is_finite() {
                return Err(Failure::Invalid);
            }
            nodes.get_mut(index).ok_or(Failure::Invalid)?.1 += watts;
        }
        let bounds: Vec<Vec<_>> = self
            .nodes
            .iter()
            .zip(f)
            .zip(&s.history)
            .map(|((n, v), old)| {
                n.survival_k
                    .into_iter()
                    .chain(n.operating_k)
                    .take(if v.operating { 4 } else { 2 })
                    .enumerate()
                    .map(|(j, k)| {
                        let prior = old.limits[j];
                        (
                            if j % 2 == 0 { 1. } else { -1. },
                            k,
                            prior.map_or(0., |l| l.outside_s),
                            prior.is_some_and(|l| l.first_crossing_s.is_some()),
                        )
                    })
                    .collect()
            })
            .collect();
        let scan = self
            .solver
            .solve(&nodes, &s.temperatures_k, dt, &bounds, false)?;
        let mut evidence = Vec::with_capacity(nodes.len());
        for (i, row_bounds) in bounds.iter().enumerate() {
            let mut limits = [None; 4];
            for (j, &(sign, k, _, _)) in row_bounds.iter().enumerate() {
                let margin_k = sign * ((if sign > 0. { scan.low[i] } else { scan.high[i] }) - k);
                let first_crossing_s = s.history[i].limits[j]
                    .and_then(|l| l.first_crossing_s)
                    .or_else(|| scan.first[i][j].map(|a| row.start_s + a));
                if !margin_k.is_finite()
                    || !nonnegative(scan.outside[i][j])
                    || first_crossing_s.is_some_and(|v| !v.is_finite())
                {
                    return Err(Failure::Invalid);
                }
                limits[j] = Some(Limit {
                    margin_k,
                    resolved: scan.dense[i],
                    outside_s: scan.outside[i][j],
                    first_crossing_s,
                });
            }
            evidence.push(History {
                min_k: scan.low[i],
                max_k: scan.high[i],
                limits,
            });
        }
        let temperatures_k = scan.temperatures[..nodes.len()].to_vec();
        let input_j = nodes.iter().map(|n| n.1).sum::<f64>() * dt;
        let stored_j = nodes
            .iter()
            .enumerate()
            .map(|(i, n)| n.0 * (temperatures_k[i] - s.temperatures_k[i]))
            .sum::<f64>();
        let rejected_j = scan.rejected_j.ok_or(Failure::Invalid)?;
        let residual_j = input_j - rejected_j - stored_j;
        let energy = s.heater_energy_j + decision.load_w * dt;
        let retries = s
            .retries
            .checked_add(scan.retries)
            .ok_or(Failure::Invalid)?;
        if !residual_j.is_finite() || !energy.is_finite() {
            return Err(Failure::Invalid);
        }
        for (old, new) in s.history.iter_mut().zip(&evidence) {
            old.min_k = old.min_k.min(new.min_k);
            old.max_k = old.max_k.max(new.max_k);
            for (prior, &v) in old.limits.iter_mut().zip(&new.limits) {
                if let Some(mut l) = v {
                    if let Some(p) = prior
                        && p.margin_k <= l.margin_k
                    {
                        l.margin_k = p.margin_k;
                        l.resolved = p.resolved;
                    }
                    *prior = Some(l);
                }
            }
        }
        s.time_s = row.end_s;
        s.retries = retries;
        s.heater_energy_j = energy;
        s.temperatures_k.clone_from(&temperatures_k);
        s.latches.clone_from(&decision.latches);
        Ok(Report {
            decision,
            temperatures_k,
            evidence,
            accepted: scan.accepted,
            retries: scan.retries,
            input_j,
            rejected_j,
            stored_j,
            residual_j,
        })
    }
    pub fn replay(&mut self, mut state: State, rows: &[Row<'_>]) -> Batch {
        let mut reports = Vec::new();
        for (i, &row) in rows.iter().enumerate() {
            match self.advance(&mut state, row) {
                Ok(r) => reports.push(r),
                Err(e) => {
                    return Batch {
                        reports,
                        terminal: state,
                        stop: Some((i, e)),
                    };
                }
            }
        }
        Batch {
            reports,
            terminal: state,
            stop: None,
        }
    }
}
