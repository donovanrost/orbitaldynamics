//! Regulated and [direct] bus replay. Split half-open intervals at forcing changes.
//! Use elapsed seconds from one declared epoch and scale. Sample geometry
//! at the midpoint, temperatures and heater demand at the start.
//!
//! Use [Replay::replay] for a history or [Replay::propose] for paired
//! updates. Physical limits advance the built-in models. Rejected inputs
//! leave the completed prefix available through [Replay::progress].
pub mod direct;
mod models;
pub use models::{supported_circuit, supported_energy};

/// Generation forcing and held loads on [start_s, end_s).
#[derive(Clone, Copy, Debug)]
pub struct Interval<I> {
    pub start_s: f64,
    pub end_s: f64,
    pub input: I,
    /// Mode demand including any previewed heater draw exactly once.
    pub load_w: Option<f64>,
    pub phase_w: Option<f64>,
    /// Starting cell temperature. Ignored by the energy-only store.
    pub temperature_k: Option<f64>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Span {
    pub start_s: f64,
    pub end_s: f64,
    pub midpoint_s: f64,
}

impl Span {
    pub fn duration_s(&self) -> f64 {
        self.end_s - self.start_s
    }
}

/// Scratch may change during generation. Defer durable changes to commit
/// so an error or a discarded electrical candidate can be retried.
pub trait Generation<I> {
    type Reading;
    type Error;
    fn generate(&mut self, span: Span, input: &I) -> Result<Self::Reading, Self::Error>;
    /// Positive bus generation after conversion.
    fn watts(reading: &Self::Reading) -> f64;
    fn commit(&mut self, _span: Span, _reading: &Self::Reading) {}
}

#[derive(Clone, Copy, Debug)]
pub struct Forcing {
    pub span: Span,
    pub generation_w: f64,
    pub load_w: Option<f64>,
    pub phase_w: Option<f64>,
    pub temperature_k: Option<f64>,
}

impl Forcing {
    /// Positive charges. Models own range checks and missing-input policy.
    pub fn net_w(&self) -> Option<f64> {
        Some((self.generation_w - self.load_w?) - self.phase_w?)
    }
}

/// Immutable model with explicit dynamic state. Only accepted steps are
/// recorded. Use the observer for full history or first-event margins.
pub trait Storage {
    type State: Copy;
    type Step;
    type Error;
    type Evidence: Default + Copy;

    fn step(&self, state: Self::State, forcing: Forcing) -> Result<Self::Step, Self::Error>;
    fn state(step: &Self::Step) -> Self::State;
    /// Signed interval cell heat in joules, absent for unmodelled heat.
    fn heat_j(_step: &Self::Step) -> Option<f64> {
        None
    }
    fn record(
        &self,
        _evidence: &mut Self::Evidence,
        _index: usize,
        _previous: Self::State,
        _span: Span,
        _step: &Self::Step,
    ) {
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Error<G, S> {
    Timeline,
    EpochResolution,
    Generation(G),
    Storage(S),
}

impl<G: core::fmt::Display, S: core::fmt::Display> core::fmt::Display for Error<G, S> {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Timeline => f.write_str("invalid power timeline"),
            Self::EpochResolution => f.write_str("insufficient power epoch resolution"),
            Self::Generation(_) => f.write_str("power generation failed"),
            Self::Storage(_) => f.write_str("power storage failed"),
        }
    }
}

impl<G: core::error::Error + 'static, S: core::error::Error + 'static> core::error::Error
    for Error<G, S>
{
    fn source(&self) -> Option<&(dyn core::error::Error + 'static)> {
        match self {
            Self::Generation(cause) => Some(cause),
            Self::Storage(cause) => Some(cause),
            Self::Timeline | Self::EpochResolution => None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Progress<T, E> {
    pub state: T,
    pub evidence: E,
    /// Global zero-based index of the next (possibly rejected) interval.
    pub completed: usize,
    pub last_end_s: Option<f64>,
}

/// A pending electrical step or the first reason for stopping.
pub type Proposal<'a, I, G, S> =
    Result<Candidate<'a, I, G, S>, Error<<G as Generation<I>>::Error, <S as Storage>::Error>>;

pub struct Replay<'a, S: Storage> {
    model: &'a S,
    progress: Progress<S::State, S::Evidence>,
}

impl<'a, S: Storage> Replay<'a, S> {
    pub fn new(model: &'a S, state: S::State) -> Self {
        Self::resume(
            model,
            Progress {
                state,
                evidence: Default::default(),
                completed: 0,
                last_end_s: None,
            },
        )
    }

    /// Resume on unchanged boundaries with the same model configuration.
    /// Restore any stateful generator separately at the same boundary.
    pub fn resume(model: &'a S, progress: Progress<S::State, S::Evidence>) -> Self {
        Self { model, progress }
    }

    pub fn progress(&self) -> Progress<S::State, S::Evidence> {
        self.progress
    }

    /// Check time, evaluate generation, then ask storage for a candidate.
    /// Dropping the candidate rolls back this interval.
    #[inline(always)]
    pub fn propose<'b, I, G: Generation<I>>(
        &'b mut self,
        generator: &'b mut G,
        row: &Interval<I>,
    ) -> Proposal<'b, I, G, S> {
        let (a, b) = (row.start_s, row.end_s);
        let dt = b - a;
        if !dt.is_finite()
            || dt <= 0.
            || self.progress.last_end_s.is_some_and(|end| end != a)
            || self.progress.completed == usize::MAX
        {
            return Err(Error::Timeline);
        }
        let midpoint_s = a + dt / 2.;
        if !(a < midpoint_s && midpoint_s < b) {
            return Err(Error::EpochResolution);
        }
        let span = Span {
            start_s: a,
            end_s: b,
            midpoint_s,
        };
        let reading = generator
            .generate(span, &row.input)
            .map_err(Error::Generation)?;
        let forcing = Forcing {
            span,
            generation_w: G::watts(&reading),
            load_w: row.load_w,
            phase_w: row.phase_w,
            temperature_k: row.temperature_k,
        };
        let step = self
            .model
            .step(self.progress.state, forcing)
            .map_err(Error::Storage)?;
        Ok(Candidate {
            model: self.model,
            progress: &mut self.progress,
            generator,
            span,
            reading,
            step,
        })
    }

    /// Consume lazily, observing only committed intervals in global index order.
    #[inline]
    pub fn replay<I, G: Generation<I>>(
        &mut self,
        generator: &mut G,
        rows: impl IntoIterator<Item = Interval<I>>,
        mut observe: impl FnMut(usize, Span, &G::Reading, &S::Step),
    ) -> Result<(), Error<G::Error, S::Error>> {
        for row in rows {
            let proposal = self.propose(generator, &row)?;
            let index = proposal.progress.completed;
            let span = proposal.span;
            let (reading, step) = proposal.commit();
            observe(index, span, &reading, &step);
        }
        Ok(())
    }
}

/// The cursor and generator are exclusively borrowed until commit or drop.
///
/// Even a different generator cannot advance the cursor underneath a proposal.
///
/// ```compile_fail,E0499
/// use orbital_mission_analysis_power_loop::{Generation, Interval, Replay, Storage};
/// fn stale<I, G: Generation<I>, S: Storage>(
///     cursor: &mut Replay<'_, S>, a: &mut G, b: &mut G, row: &Interval<I>,
/// ) {
///     let first = cursor.propose(a, row).ok().unwrap();
///     let _second = cursor.propose(b, row);
///     first.commit();
/// }
/// ```
///
/// Committing consumes the proposal.
///
/// ```compile_fail,E0382
/// use orbital_mission_analysis_power_loop::{Candidate, Generation, Storage};
/// fn twice<I, G: Generation<I>, S: Storage>(c: Candidate<'_, I, G, S>) {
///     c.commit();
///     c.commit(); // consumed by the first commit
/// }
/// ```
#[must_use = "dropping a candidate discards the proposed interval"]
pub struct Candidate<'a, I, G: Generation<I>, S: Storage> {
    model: &'a S,
    progress: &'a mut Progress<S::State, S::Evidence>,
    generator: &'a mut G,
    span: Span,
    reading: G::Reading,
    step: S::Step,
}

impl<I, G: Generation<I>, S: Storage> Candidate<'_, I, G, S> {
    pub fn span(&self) -> Span {
        self.span
    }
    pub fn reading(&self) -> &G::Reading {
        &self.reading
    }
    pub fn step(&self) -> &S::Step {
        &self.step
    }
    pub fn state(&self) -> S::State {
        S::state(&self.step)
    }
    /// Divide by the span duration for average cell heat in watts.
    pub fn heat_j(&self) -> Option<f64> {
        S::heat_j(&self.step)
    }

    /// Accept this interval once, after any coupled solve has succeeded.
    pub fn commit(self) -> (G::Reading, S::Step) {
        let p = self.progress;
        self.model
            .record(&mut p.evidence, p.completed, p.state, self.span, &self.step);
        p.state = S::state(&self.step);
        p.last_end_s = Some(self.span.end_s);
        p.completed += 1;
        self.generator.commit(self.span, &self.reading);
        (self.reading, self.step)
    }
}

/// Caller-supplied bus watts. A known zero is distinct from absent coverage.
#[derive(Debug, Default, Clone, Copy)]
pub struct Supplied;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SupplyError {
    Missing,
    Invalid,
}

impl core::fmt::Display for SupplyError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Missing => f.write_str("missing power supply"),
            Self::Invalid => f.write_str("invalid power supply"),
        }
    }
}

impl core::error::Error for SupplyError {}

impl Generation<Option<f64>> for Supplied {
    type Reading = f64;
    type Error = SupplyError;

    fn generate(&mut self, _: Span, input: &Option<f64>) -> Result<f64, SupplyError> {
        let watts = input.ok_or(SupplyError::Missing)?;
        if watts.is_finite() && watts >= 0. {
            Ok(watts)
        } else {
            Err(SupplyError::Invalid)
        }
    }

    fn watts(reading: &f64) -> f64 {
        *reading
    }
}

#[test]
fn supplied_power_requires_known_nonnegative_watts() {
    let span = Span {
        start_s: 0.,
        end_s: 1.,
        midpoint_s: 0.5,
    };
    assert_eq!(Supplied.generate(span, &None), Err(SupplyError::Missing));
    for bad in [-1., f64::NAN, f64::INFINITY] {
        assert_eq!(
            Supplied.generate(span, &Some(bad)),
            Err(SupplyError::Invalid)
        );
    }
    assert_eq!(Supplied.generate(span, &Some(0.)), Ok(0.));
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<direct::Stop>();
    check::<direct::Abort>();
    check::<direct::Failure>();
    check::<Error<core::convert::Infallible, core::convert::Infallible>>();
    check::<SupplyError>();
};
