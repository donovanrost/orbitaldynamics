//! One ground batch orbit-determination iteration, with explicit trial state,
//! variational samples and evaluated measurement residuals. All matrices are
//! row-major. Lower factors contain each row through its diagonal. Cartesian
//! columns (km, km/s) precede force parameters then measurement parameters.
//!
//! Use [run] for an evaluated arc or [Iteration] to stop before the next
//! callback on failure. A snapshot contains no propagation or model code.
mod qr;
use qr::{dot, sandwich_rows, Factor};
use std::sync::Arc;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Stage {
    Prior,
    Whitening,
    Distance,
    Raw,
    Design,
    Scale,
    Fold,
    Tail,
    Solve,
    Cost,
    Update,
    Covariance,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Cause {
    Overflow(Stage),
    InvalidPartials,
    RankDeficient,
    Malformed,
}

impl core::fmt::Display for Cause {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Overflow(stage) => write!(f, "fit overflow at stage {stage:?}"),
            Self::InvalidPartials => f.write_str("invalid fit partial derivatives"),
            Self::RankDeficient => f.write_str("rank-deficient fit"),
            Self::Malformed => f.write_str("malformed fit input"),
        }
    }
}

impl core::error::Error for Cause {}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Failure {
    /// Zero-based observation position. Prior and final failures have no index.
    pub index: Option<usize>,
    pub cause: Cause,
}
impl From<Cause> for Failure {
    fn from(cause: Cause) -> Self {
        Self { index: None, cause }
    }
}
impl std::fmt::Display for Failure {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        if let Some(i) = self.index {
            write!(f, "observation {i}: ")?;
        }
        write!(f, "{:?}", self.cause)
    }
}
impl std::error::Error for Failure {}

fn finite(x: f64, stage: Stage) -> Result<f64, Cause> {
    if x.is_finite() {
        Ok(x)
    } else {
        Err(Cause::Overflow(stage))
    }
}
fn require(ok: bool) -> Result<(), Cause> {
    if ok {
        Ok(())
    } else {
        Err(Cause::Malformed)
    }
}
fn valid(v: &[f64]) -> bool {
    v.iter().all(|x| x.is_finite())
}
fn positive(v: f64) -> bool {
    v.is_finite() && v > 0.
}

#[derive(Debug)]
pub struct Prior {
    pub mean: Vec<f64>,
    pub lower: Vec<f64>,
    /// Dense inverse lower factor, prepared once by forward substitution.
    pub rows: Vec<f64>,
}
#[derive(Debug)]
pub enum Whitening {
    /// Reciprocal standard deviations for diagonal *design* whitening.
    Diagonal(Vec<f64>),
    Lower,
}
#[derive(Debug)]
pub struct Noise {
    pub lower: Vec<f64>,
    pub whitening: Whitening,
    /// Squared distance limit. None disables editing for this observation.
    pub threshold: Option<f64>,
    pub raw_transform: Option<Vec<f64>>,
    pub raw_lower: Option<Vec<f64>>,
}
#[derive(Debug)]
pub struct Problem {
    pub scales: Vec<f64>,
    pub force_count: usize,
    pub prior: Option<Prior>,
    pub observations: Vec<Noise>,
    pub editing: bool,
    pub warmup: u64,
    pub tolerance: f64,
    pub divergence_limit: u64,
    pub max_iterations: u64,
}
#[derive(Debug)]
pub struct Previous {
    pub accepted: Vec<usize>,
    pub cost: f64,
    pub norm: f64,
    pub increases: u64,
}
#[derive(Debug)]
pub struct Trial {
    pub x: Vec<f64>,
    /// Consecutive 6 × (6 + force_count) samples, indexed by slot.
    pub transitions: Vec<f64>,
    pub reports: Vec<usize>,
    pub updates: u64,
    pub previous: Option<Previous>,
}
#[derive(Debug, Clone, Copy)]
pub enum Design<'a> {
    /// First m rows of one sample, when there are no measurement parameters.
    Cartesian(usize),
    /// Each block has m × 6 entries. Direct columns are column-major,
    /// one vector per measurement parameter, zeros for absent partials.
    Blocks {
        blocks: &'a [(usize, Vec<f64>)],
        direct: &'a [f64],
    },
    /// A deferred validation failure. An edited observation needs no design.
    Invalid,
}
#[derive(Debug, Clone, Copy)]
pub enum Evaluation<'a> {
    Disabled,
    Invalid,
    /// Observed minus predicted, after any angular or modulus wrap.
    Measured {
        residual: &'a [f64],
        design: Design<'a>,
    },
}
#[derive(Debug, PartialEq)]
pub enum RowOutcome {
    Disabled,
    Invalid,
    Measured {
        edited: bool,
        distance: f64,
        raw: Vec<f64>,
        whitened: Vec<f64>,
    },
}
#[derive(Debug, PartialEq, Eq, Clone, Copy)]
pub enum Decision {
    Continue,
    Converged,
    MaxIterations,
    Diverged,
}
#[derive(Debug, PartialEq)]
pub struct Uncertainty {
    pub covariance: Vec<f64>,
    pub correlation: Vec<f64>,
    pub mapped: Vec<Vec<f64>>,
}
#[derive(Debug, PartialEq)]
pub struct Outcome {
    pub decision: Decision,
    /// Next trial on continuation, otherwise the last evaluated point.
    pub state: Vec<f64>,
    pub step: Vec<f64>,
    pub norm: f64,
    pub cost: f64,
    pub prior_cost: f64,
    pub wrms: Option<f64>,
    pub increases: u64,
    pub accepted: usize,
    pub edited: usize,
    pub invalid: usize,
    pub uncertainty: Option<Uncertainty>,
}

fn check_lower(l: &[f64], n: usize) -> Result<(), Cause> {
    require(l.len() == n * (n + 1) / 2 && valid(l) && (1..=n).all(|i| l[i * (i + 1) / 2 - 1] > 0.))
}
fn forward(l: &[f64], b: &[f64], stage: Stage) -> Result<Vec<f64>, Cause> {
    check_lower(l, b.len())?;
    let mut x = Vec::with_capacity(b.len());
    for (i, y) in b.iter().enumerate() {
        let offset = i * (i + 1) / 2;
        x.push(finite(
            (y - dot(&l[offset..offset + i], &x)) / l[offset + i],
            stage,
        )?);
    }
    Ok(x)
}

impl Trial {
    fn sample(&self, slot: usize, w: usize) -> Option<&[f64]> {
        self.transitions.chunks_exact(6 * w).nth(slot)
    }
}

impl Design<'_> {
    fn project(self, t: &Trial, m: usize, n: usize, w: usize) -> Result<Vec<f64>, Cause> {
        let invalid = Cause::InvalidPartials;
        match self {
            Self::Invalid => Err(invalid),
            Self::Cartesian(slot) => {
                if m > 6 || w != n {
                    return Err(invalid);
                }
                Ok(t.sample(slot, w).ok_or(invalid)?[..m * w].to_vec())
            }
            Self::Blocks { blocks, direct } => {
                if direct.len() != m * (n - w)
                    || !valid(direct)
                    || blocks.iter().any(|(slot, b)| {
                        b.len() != m * 6 || !valid(b) || t.sample(*slot, w).is_none()
                    })
                {
                    return Err(invalid);
                }
                let mut h = vec![0.; m * n];
                for (slot, b) in blocks {
                    let stm = t.sample(*slot, w).ok_or(invalid)?;
                    for (row, partials) in h.chunks_exact_mut(n).zip(b.as_chunks::<6>().0) {
                        for j in 0..w {
                            let value = (0..6).fold(0., |s, k| s + partials[k] * stm[k * w + j]);
                            row[j] = finite(row[j] + value, Stage::Design)?;
                        }
                    }
                }
                for (j, col) in direct.chunks_exact(m).enumerate() {
                    for (i, x) in col.iter().enumerate() {
                        h[i * n + w + j] = *x;
                    }
                }
                Ok(h)
            }
        }
    }
}

impl Noise {
    fn whiten(&self, h: &mut [f64], n: usize) -> Result<(), Cause> {
        match &self.whitening {
            Whitening::Diagonal(inv) => {
                require(inv.len() == h.len() / n && inv.iter().copied().all(positive))?;
                for (row, s) in h.chunks_exact_mut(n).zip(inv) {
                    for x in row {
                        *x = finite(*x * s, Stage::Whitening)?;
                    }
                }
            }
            Whitening::Lower => {
                for i in 0..h.len() / n {
                    let offset = i * (i + 1) / 2;
                    for j in 0..n {
                        let sum = (0..i).fold(0., |s, k| s + self.lower[offset + k] * h[k * n + j]);
                        h[i * n + j] = finite(
                            (h[i * n + j] - sum) / self.lower[offset + i],
                            Stage::Whitening,
                        )?;
                    }
                }
            }
        }
        Ok(())
    }
}

#[derive(Clone)]
pub struct Iteration {
    problem: Arc<Problem>,
    trial: Arc<Trial>,
    factor: Factor,
    prior_cost: f64,
    sum: f64,
    count: usize,
    cursor: usize,
    stable: bool,
    accepted: usize,
    edited: usize,
    invalid: usize,
    failed: Option<Failure>,
}
impl Iteration {
    /// Settle the prior before asking the caller for any observation.
    pub fn begin(problem: Arc<Problem>, trial: Trial) -> Result<Self, Failure> {
        let p = &problem;
        let n = p.scales.len();
        require(
            n >= 6
                && p.force_count <= n - 6
                && p.scales.iter().copied().all(positive)
                && positive(p.tolerance)
                && p.warmup > 0
                && p.divergence_limit > 0
                && p.max_iterations > 0
                && trial.x.len() == n
                && valid(&trial.x)
                && trial
                    .transitions
                    .len()
                    .is_multiple_of(6 * (6 + p.force_count))
                && valid(&trial.transitions),
        )?;
        if let Some(prev) = &trial.previous {
            require(
                prev.cost.is_finite()
                    && prev.norm.is_finite()
                    && prev.cost >= 0.
                    && prev.norm >= 0.,
            )?;
        }
        let mut factor = Factor::new(n);
        let mut prior_cost = 0.;
        if let Some(prior) = &p.prior {
            require(
                prior.mean.len() == n
                    && prior.rows.len() == n * n
                    && valid(&prior.mean)
                    && valid(&prior.rows),
            )?;
            let delta: Vec<_> = prior
                .mean
                .iter()
                .zip(&trial.x)
                .map(|(a, b)| a - b)
                .collect();
            let white = forward(&prior.lower, &delta, Stage::Prior)?;
            for (row, y) in prior.rows.chunks_exact(n).zip(&white) {
                factor.add(row, &p.scales, *y)?;
            }
            prior_cost = finite(dot(&white, &white), Stage::Prior)?;
        }
        Ok(Self {
            problem,
            stable: trial.previous.is_some(),
            trial: Arc::new(trial),
            factor,
            prior_cost,
            sum: 0.,
            count: 0,
            cursor: 0,
            accepted: 0,
            edited: 0,
            invalid: 0,
            failed: None,
        })
    }

    /// Consume exactly one observation in input order. The first error is sticky.
    pub fn push(&mut self, row: Evaluation<'_>) -> Result<RowOutcome, Failure> {
        if let Some(e) = self.failed {
            return Err(e);
        }
        match self.process(row) {
            Ok(out) => {
                self.cursor += 1;
                Ok(out)
            }
            Err(cause) => {
                let e = Failure {
                    index: Some(self.cursor),
                    cause,
                };
                self.failed = Some(e);
                Err(e)
            }
        }
    }

    fn process(&mut self, row: Evaluation<'_>) -> Result<RowOutcome, Cause> {
        let p = &self.problem;
        let noise = p.observations.get(self.cursor).ok_or(Cause::Malformed)?;
        let (r, design) = match row {
            Evaluation::Disabled => return Ok(RowOutcome::Disabled),
            Evaluation::Invalid => {
                self.invalid += 1;
                return Ok(RowOutcome::Invalid);
            }
            Evaluation::Measured { residual, design } => (residual, design),
        };
        let m = r.len();
        require(m > 0 && valid(r))?;
        let white = forward(&noise.lower, r, Stage::Whitening)?;
        let distance = finite(dot(&white, &white), Stage::Distance)?;
        let raw = if let Some(a) = &noise.raw_transform {
            require(!a.is_empty() && a.len().is_multiple_of(m) && valid(a))?;
            a.chunks_exact(m)
                .map(|row| finite(dot(row, r), Stage::Raw))
                .collect::<Result<Vec<_>, _>>()?
        } else {
            r.to_vec()
        };
        let whitened = if let Some(l) = &noise.raw_lower {
            forward(l, &raw, Stage::Raw)?
        } else {
            white.clone()
        };
        require(noise.threshold.is_none_or(positive))?;
        let edited = p.editing
            && self.trial.updates >= p.warmup
            && noise.threshold.is_some_and(|t| distance > t);
        if edited {
            self.edited += 1;
        } else {
            let n = p.scales.len();
            let mut h = design.project(&self.trial, m, n, 6 + p.force_count)?;
            noise.whiten(&mut h, n)?;
            for (row, y) in h.chunks_exact(n).zip(white) {
                self.factor.add(row, &p.scales, y)?;
            }
            self.sum = finite(self.sum + distance, Stage::Cost)?;
            self.count += m;
            self.stable &= self
                .trial
                .previous
                .as_ref()
                .and_then(|s| s.accepted.get(self.accepted))
                == Some(&self.cursor);
            self.accepted += 1;
        }
        Ok(RowOutcome::Measured {
            edited,
            distance,
            raw,
            whitened,
        })
    }

    /// Solve only after all callbacks have succeeded. Divergence has priority
    /// over convergence, which has priority over the update limit.
    pub fn finish(mut self) -> Result<Outcome, Failure> {
        if let Some(e) = self.failed {
            return Err(e);
        }
        let p = &self.problem;
        let t = &self.trial;
        require(self.cursor == p.observations.len())?;
        let cost = finite(self.sum + self.prior_cost, Stage::Cost)?;
        let (step, norm) = self.factor.solve()?;
        let mut increases = 0;
        if let Some(prev) = &t.previous {
            self.stable &= prev.accepted.len() == self.accepted;
            if self.stable
                && prev.norm >= 1.
                && cost > finite(prev.cost * (1. + 1e-12), Stage::Cost)?
            {
                increases = prev.increases.saturating_add(1);
            }
        }
        let decision = if increases >= p.divergence_limit {
            Decision::Diverged
        } else if self.stable && norm < p.tolerance && (!p.editing || t.updates >= p.warmup) {
            Decision::Converged
        } else if t.updates >= p.max_iterations {
            Decision::MaxIterations
        } else {
            Decision::Continue
        };
        let mut state = t.x.clone();
        let uncertainty = match decision {
            Decision::Continue => {
                for ((x, s), d) in state.iter_mut().zip(&p.scales).zip(&step) {
                    *x = finite(*x + s * d, Stage::Update)?;
                }
                None
            }
            Decision::Diverged => None,
            _ => Some(self.uncertainty()?),
        };
        Ok(Outcome {
            decision,
            state,
            step,
            norm,
            cost,
            prior_cost: self.prior_cost,
            wrms: (self.count > 0).then(|| (self.sum / self.count as f64).sqrt()),
            increases,
            accepted: self.accepted,
            edited: self.edited,
            invalid: self.invalid,
            uncertainty,
        })
    }

    fn uncertainty(&self) -> Result<Uncertainty, Cause> {
        let p = &self.problem;
        let n = p.scales.len();
        let w = 6 + p.force_count;
        let covariance = self.factor.covariance(&p.scales)?;
        let mut mapped = Vec::with_capacity(self.trial.reports.len());
        for &slot in &self.trial.reports {
            let stm = self.trial.sample(slot, w).ok_or(Cause::Malformed)?;
            let mut transition = vec![0.; n * n];
            for (row, src) in transition.chunks_exact_mut(n).zip(stm.chunks_exact(w)) {
                row[..w].copy_from_slice(src);
            }
            for i in 6..n {
                transition[i * n + i] = 1.;
            }
            // P = physical * physical^T is symmetric by construction.
            let left = sandwich_rows(&transition, &covariance, n)?;
            mapped.push(sandwich_rows(&left, &transition, n)?);
        }
        let sigma: Vec<_> = (0..n).map(|i| covariance[i * n + i].sqrt()).collect();
        let correlation = covariance
            .iter()
            .enumerate()
            .map(|(i, v)| {
                finite(
                    v / finite(sigma[i / n] * sigma[i % n], Stage::Covariance)?,
                    Stage::Covariance,
                )
            })
            .collect::<Result<Vec<_>, _>>()?;
        Ok(Uncertainty {
            covariance,
            correlation,
            mapped,
        })
    }
}

/// Evaluate a complete prepared iteration in observation order.
pub fn run(
    problem: Arc<Problem>,
    trial: Trial,
    rows: &[Evaluation<'_>],
) -> Result<(Vec<RowOutcome>, Outcome), Failure> {
    let mut iteration = Iteration::begin(problem, trial)?;
    let records = rows
        .iter()
        .map(|&row| iteration.push(row))
        .collect::<Result<_, _>>()?;
    Ok((records, iteration.finish()?))
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Cause>();
    check::<Failure>();
};
