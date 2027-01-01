//! Local equality targeting with caller-supplied observations.
//!
//! Call [start] with the evaluated seed. For each [Action::Evaluate], propagate
//! exactly the requested point and call [Pending::supply]. Keep the last accepted
//! observation for reporting. No model, clock, or execution policy is implicit.
#![forbid(unsafe_code)]

mod linear;
use linear::dot;
use std::sync::Arc;

/// Bounds, units per scaled unit, and step limit in physical control units.
#[derive(Clone, Copy, Debug)]
pub struct Control {
    pub lower: f64,
    pub upper: f64,
    pub scale: f64,
    pub max_step: f64,
}

/// One goal, after any angular wrapping, before tolerance or control scaling.
#[derive(Clone, Debug)]
pub struct Row {
    pub residual: f64,
    /// Physical derivative in declared control order.
    pub gradient: Vec<f64>,
}

#[derive(Debug, PartialEq, Eq)]
pub enum Error {
    Shape,
    InvalidControl,
    InvalidTolerance,
    NonFinite,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Shape => f.write_str("invalid targeting dimensions"),
            Self::InvalidControl => f.write_str("invalid targeting controls"),
            Self::InvalidTolerance => f.write_str("invalid targeting tolerance"),
            Self::NonFinite => f.write_str("non-finite targeting value"),
        }
    }
}

impl core::error::Error for Error {}

#[derive(Debug, PartialEq, Eq)]
pub enum Status {
    Converged,
    MaxIterations,
    RankDeficient {
        rank: usize,
        controls: Vec<usize>,
    },
    BoundStall(Vec<usize>),
    LineSearchStalled,
    /// The caller retains the reason from the last failed trial.
    InfeasibleTrial,
}

/// How a trial was evaluated. A failure replaces any previous reason.
/// Set reportable to false when the evaluator supplies no reportable reason.
pub enum Trial {
    Evaluated(Vec<Row>),
    Failed { reportable: bool },
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Coordinate {
    Lower,
    Upper,
    Interior(f64),
}

#[derive(Clone, Debug)]
pub struct Accepted {
    pub merit: f64,
    pub alpha: f64,
    pub step_norm: f64,
    pub rank: usize,
    pub pivot_ratio: f64,
    /// Zero-based control indices, ordered by removal round then input order.
    pub active: Vec<usize>,
}

#[derive(Clone, Copy, Debug)]
pub struct Counts {
    pub attempts: usize,
    pub evaluations: usize,
}

#[derive(Debug)]
pub struct Step {
    /// Diagnostics for the point just left, only when a trial was accepted.
    pub accepted: Option<Accepted>,
    /// Half the sum of squared scaled residuals at the current iterate.
    pub merit: f64,
    pub counts: Counts,
    pub action: Action,
}

#[derive(Debug)]
pub enum Action {
    Evaluate(Box<Pending>),
    Done(Status),
}

#[derive(Debug)]
struct Config {
    controls: Vec<Control>,
    tolerances: Vec<f64>,
}

#[derive(Debug)]
struct Search {
    config: Arc<Config>,
    remaining: usize,
    x: Vec<f64>,
    direction: Vec<f64>,
    merit: f64,
    rank: usize,
    ratio: f64,
    active: Vec<usize>,
}

/// Immutable request. Supplying the same observation twice replays the transition.
#[derive(Debug)]
pub struct Pending {
    search: Arc<Search>,
    counts: Counts,
    alpha: f64,
    point: Vec<f64>,
    has_reason: bool,
}

fn checked(x: f64) -> Result<f64, Error> {
    if x.is_finite() {
        Ok(x)
    } else {
        Err(Error::NonFinite)
    }
}

struct Scaled {
    rhs: Vec<f64>,
    jacobian: Vec<Vec<f64>>,
    merit: f64,
}

impl Config {
    fn scale(&self, rows: Vec<Row>) -> Result<Scaled, Error> {
        if rows.len() != self.tolerances.len() {
            return Err(Error::Shape);
        }
        let mut rhs = Vec::with_capacity(rows.len());
        let mut jacobian = Vec::with_capacity(rows.len());
        for (mut row, tol) in rows.into_iter().zip(&self.tolerances) {
            if row.gradient.len() != self.controls.len() {
                return Err(Error::Shape);
            }
            rhs.push(-checked(row.residual / tol)?);
            for (v, c) in row.gradient.iter_mut().zip(&self.controls) {
                *v = checked(*v * c.scale / tol)?;
            }
            jacobian.push(row.gradient);
        }
        let merit = checked(dot(&rhs, &rhs) / 2.0)?;
        Ok(Scaled {
            rhs,
            jacobian,
            merit,
        })
    }
}

/// Begin with one successful evaluation. Convergence precedes the iteration limit.
pub fn start(
    controls: Vec<Control>,
    tolerances: Vec<f64>,
    limit: usize,
    seed: Vec<f64>,
    rows: Vec<Row>,
) -> Result<Step, Error> {
    if controls.is_empty() || tolerances.is_empty() || controls.len() != seed.len() {
        return Err(Error::Shape);
    }
    for (c, &x) in controls.iter().zip(&seed) {
        if ![c.lower, c.upper, c.scale, c.max_step, x]
            .iter()
            .all(|v| v.is_finite())
            || c.lower >= c.upper
            || x < c.lower
            || x > c.upper
            || c.scale <= 0.0
            || c.max_step <= 0.0
        {
            return Err(Error::InvalidControl);
        }
    }
    if tolerances.iter().any(|t| !t.is_finite() || *t <= 0.0) {
        return Err(Error::InvalidTolerance);
    }
    let config = Arc::new(Config {
        controls,
        tolerances,
    });
    let ev = config.scale(rows)?;
    advance(
        config,
        seed,
        ev,
        limit,
        Counts {
            attempts: 1,
            evaluations: 1,
        },
        None,
    )
}

fn advance(
    config: Arc<Config>,
    x: Vec<f64>,
    ev: Scaled,
    remaining: usize,
    counts: Counts,
    accepted: Option<Accepted>,
) -> Result<Step, Error> {
    let merit = ev.merit;
    let finish = |status| {
        Ok(Step {
            accepted: accepted.clone(),
            merit,
            counts,
            action: Action::Done(status),
        })
    };
    if ev.rhs.iter().all(|v| v.abs() <= 1.0) {
        return finish(Status::Converged);
    }
    if remaining == 0 {
        return finish(Status::MaxIterations);
    }
    let mut free: Vec<_> = (0..x.len()).collect();
    let mut active = Vec::new();
    // Freeze all outward controls simultaneously. Never release within this correction.
    loop {
        if free.is_empty() {
            return finish(Status::BoundStall(active));
        }
        let solution = match linear::solve(&ev.jacobian, &ev.rhs, &free)? {
            Ok(s) => s,
            Err(e) if active.is_empty() => return finish(e),
            Err(_) => return finish(Status::BoundStall(active)),
        };
        let mut direction = vec![0.0; x.len()];
        let before = active.len();
        for (&i, s) in free.iter().zip(solution.delta) {
            let c = config.controls[i];
            checked(s)?;
            if (x[i] <= c.lower && s < 0.0) || (x[i] >= c.upper && s > 0.0) {
                active.push(i);
            } else {
                direction[i] = checked(s * c.scale)?.clamp(-c.max_step, c.max_step);
            }
        }
        if active.len() == before {
            let search = Arc::new(Search {
                config,
                remaining,
                x,
                direction,
                merit,
                rank: solution.rank,
                ratio: solution.ratio,
                active,
            });
            let action = search.request(1.0, counts, false)?;
            return Ok(Step {
                accepted,
                merit,
                counts,
                action,
            });
        }
        free.retain(|i| !active[before..].contains(i));
    }
}

impl Search {
    fn request(
        self: Arc<Self>,
        alpha: f64,
        counts: Counts,
        has_reason: bool,
    ) -> Result<Action, Error> {
        let mut point = Vec::with_capacity(self.x.len());
        for ((x, d), c) in self
            .x
            .iter()
            .zip(&self.direction)
            .zip(&self.config.controls)
        {
            let y = checked(x + alpha * d)?;
            point.push(if y <= c.lower {
                c.lower
            } else if y >= c.upper {
                c.upper
            } else {
                y
            });
        }
        Ok(Action::Evaluate(Box::new(Pending {
            search: self,
            counts,
            alpha,
            point,
            has_reason,
        })))
    }
}

impl Pending {
    pub fn point(&self) -> &[f64] {
        &self.point
    }

    /// Preserve the caller's exact bound representation, including on equality.
    pub fn coordinates(&self) -> impl Iterator<Item = Coordinate> + '_ {
        self.point
            .iter()
            .zip(&self.search.config.controls)
            .map(|(&x, c)| {
                if x == c.lower {
                    Coordinate::Lower
                } else if x == c.upper {
                    Coordinate::Upper
                } else {
                    Coordinate::Interior(x)
                }
            })
    }

    pub fn supply(&self, trial: Trial) -> Result<Step, Error> {
        let s = &self.search;
        let mut counts = self.counts;
        counts.attempts += 1;
        let has_reason = match trial {
            Trial::Failed { reportable } => reportable,
            Trial::Evaluated(rows) => {
                counts.evaluations += 1;
                let ev = s.config.scale(rows)?;
                if ev.merit < s.merit {
                    let norm2 = self.point.iter().zip(&s.x).zip(&s.config.controls).fold(
                        0.0,
                        |sum, ((new, old), c)| {
                            let d = (new - old) / c.scale;
                            sum + d * d
                        },
                    );
                    let accepted = Accepted {
                        merit: s.merit,
                        alpha: self.alpha,
                        step_norm: checked(norm2.sqrt())?,
                        rank: s.rank,
                        pivot_ratio: s.ratio,
                        active: s.active.clone(),
                    };
                    return advance(
                        s.config.clone(),
                        self.point.clone(),
                        ev,
                        s.remaining - 1,
                        counts,
                        Some(accepted),
                    );
                }
                self.has_reason
            }
        };
        let alpha = self.alpha / 2.0;
        let action = if alpha >= 1e-6 {
            s.clone().request(alpha, counts, has_reason)?
        } else if has_reason {
            Action::Done(Status::InfeasibleTrial)
        } else if s.active.is_empty() {
            Action::Done(Status::LineSearchStalled)
        } else {
            Action::Done(Status::BoundStall(s.active.clone()))
        };
        Ok(Step {
            accepted: None,
            merit: s.merit,
            counts,
            action,
        })
    }
}

#[cfg(test)]
mod tests;

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};
