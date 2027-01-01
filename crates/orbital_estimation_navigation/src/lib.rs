//! Bounded Earth orbit estimation with a J₂ baseline. See the package's navigation contract.
#![no_std]
#![forbid(unsafe_code)]

pub mod correlated;
pub mod gravity;

/// Sealed to the baseline and the experimental gravity cache.
pub trait Perturbation: sealed::Sealed + Copy {
    #[doc(hidden)]
    fn refresh<S: Sqrt>(&mut self, _: &Prior) -> bool {
        true
    }
    #[doc(hidden)]
    fn elapsed(&self, _: i64) -> Option<i64> {
        Some(0)
    }
    #[doc(hidden)]
    fn add(&self, _: f64, a: [f64; 3]) -> [f64; 3] {
        a
    }
    #[doc(hidden)]
    fn jerk(&self, _: f64, j: [f64; 3]) -> [f64; 3] {
        j
    }
}
mod sealed {
    pub trait Sealed {}
    impl Sealed for () {}
    impl Sealed for super::gravity::Cache<'_> {}
}
impl Perturbation for () {}

mod kernel;
use kernel::Profile;
pub use kernel::Scratch;

/// Supply correctly rounded binary64 square root (host: f64::sqrt).
pub trait Sqrt {
    fn sqrt(x: f64) -> f64;
}

pub const MINUTE: i64 = 60_000_000_000;
const VALIDITY: i64 = 5 * MINUTE;
use orbital_foundation_estimate_tag::{Gps, Quality, Source, TagV1};
const _: () = assert!(orbital_foundation_estimate_tag::VERSION == 1);
pub const VERSION: u8 = 1;
pub type State = [f64; 6];
/// Row-packed lower Cholesky factor in state coordinates.
pub type Factor = [f64; 21];
pub type Matrix = [State; 6];

#[derive(Clone, Copy, Debug)]
pub struct Prior {
    pub tag: i64,
    pub last_accepted: i64,
    pub state: State,
    pub factor: Factor,
}
#[derive(Clone, Copy, Debug)]
pub struct Fix {
    pub tag: i64,
    pub value: State,
    pub covariance: Matrix,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u8)]
pub enum Status {
    NotInitialized,
    Initialized,
    Accepted,
    Missing,
    InvalidInput,
    Duplicate,
    Late,
    OffGrid,
    NonSpdCovariance,
    InnovationGate,
    NumericalError,
    Expired,
    RestartRequired,
    /// Outside the supplied field's tested interval. No commit was made.
    FieldHorizon,
}

impl core::fmt::Display for Status {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::NotInitialized => f.write_str("navigator not initialized"),
            Self::Initialized => f.write_str("navigator initialized"),
            Self::Accepted => f.write_str("navigation update accepted"),
            Self::Missing => f.write_str("missing navigation data"),
            Self::InvalidInput => f.write_str("invalid navigation input"),
            Self::Duplicate => f.write_str("duplicate navigation update"),
            Self::Late => f.write_str("late navigation update"),
            Self::OffGrid => f.write_str("update outside the time grid"),
            Self::NonSpdCovariance => f.write_str("covariance is not positive definite"),
            Self::InnovationGate => f.write_str("innovation rejected by gate"),
            Self::NumericalError => f.write_str("navigation arithmetic failed"),
            Self::Expired => f.write_str("navigation estimate expired"),
            Self::RestartRequired => f.write_str("navigator restart required"),
            Self::FieldHorizon => f.write_str("epoch outside gravity field coverage"),
        }
    }
}

impl core::error::Error for Status {}

#[derive(Clone, Copy, Debug)]
pub struct Report {
    pub status: Status,
    pub nis: Option<f64>,
}
impl From<Status> for Report {
    fn from(status: Status) -> Self {
        Self { status, nis: None }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Estimate {
    pub version: u8,
    pub orbit: Prior,
    pub valid: bool,
    pub outcome: Report,
    pub accepted: u32,
    pub rejected: u32,
    pub missing: u32,
}

/// Synchronous J2000 estimate in km and seconds. Validity does not extend
/// the one-minute query horizon or permit reuse at a different sample time.
#[derive(Clone, Copy, Debug)]
pub struct Kinematics {
    pub tag: TagV1<Gps>,
    pub r: [f64; 3],
    pub v: [f64; 3],
    pub a: [f64; 3],
    pub j: [f64; 3],
}

/// A failed query never supplies partial derivatives.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Unusable {
    NotInitialized,
    Invalid,
    Early,
    Expired,
    Horizon,
    NumericalError,
}

impl core::fmt::Display for Unusable {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::NotInitialized => f.write_str("navigator not initialized"),
            Self::Invalid => f.write_str("invalid navigation estimate"),
            Self::Early => f.write_str("estimate requested too early"),
            Self::Expired => f.write_str("navigation estimate expired"),
            Self::Horizon => f.write_str("prediction horizon exceeded"),
            Self::NumericalError => f.write_str("kinematics arithmetic failed"),
        }
    }
}

impl core::error::Error for Unusable {}

#[derive(Clone, Copy)]
pub struct Navigator<S, P = ()> {
    perturbation: P,
    profile: Profile,
    estimate: Option<Estimate>,
    math: core::marker::PhantomData<S>,
}

use Status::*;
impl<S: Sqrt> Navigator<S> {
    /// Frozen 60 s navigation experiment.
    pub fn gnss_minute() -> Self {
        Self {
            perturbation: (),
            profile: Profile::new::<S>(60., 2, 1e-11, 398600.4418, 0.00108262668),
            estimate: None,
            math: core::marker::PhantomData,
        }
    }

    /// For unedited comparisons only.
    pub fn gnss_minute_unedited() -> Self {
        let mut nav = Self::gnss_minute();
        nav.profile.edit = false;
        nav
    }

    /// Configure a fresh experimental minute filter before initialization.
    pub fn candidate<'a>(
        cache: gravity::Cache<'a>,
        edit: bool,
    ) -> Navigator<S, gravity::Cache<'a>> {
        Navigator::configured(cache, edit)
    }
}
impl<S: Sqrt, P: Perturbation> Navigator<S, P> {
    fn configured(perturbation: P, edit: bool) -> Self {
        let mut profile = Navigator::<S>::gnss_minute().profile;
        profile.edit = edit;
        Navigator {
            profile,
            perturbation,
            estimate: None,
            math: core::marker::PhantomData,
        }
    }

    /// Read the committed force correction for interval checks and independent replay.
    pub fn perturbation(&self) -> &P {
        &self.perturbation
    }

    pub fn estimate(&self) -> Option<&Estimate> {
        self.estimate.as_ref()
    }

    /// Metadata of the committed orbit. A rejected fix may leave a healthy prediction.
    pub fn tag(&self) -> TagV1<Gps> {
        let source = Source::RecordedEstimate;
        let Some(e) = self.estimate() else {
            return TagV1 {
                sample: Gps(0),
                valid_through: Gps(0),
                quality: Quality::Missing,
                source,
            };
        };
        let quality = match (e.valid, e.outcome.status) {
            (
                true,
                Initialized | Accepted | Missing | InvalidInput | Late | OffGrid | NonSpdCovariance
                | InnovationGate,
            ) => Quality::Valid,
            (false, _)
            | (
                true,
                Expired | NumericalError | NotInitialized | Duplicate | RestartRequired
                | FieldHorizon,
            ) => Quality::Invalid,
        };
        TagV1 {
            sample: Gps(e.orbit.tag),
            valid_through: Gps(e.orbit.last_accepted.saturating_add(VALIDITY)),
            quality,
            source,
        }
    }

    /// Evaluate from the latest commit through the next minute boundary,
    /// inclusive, subject to the original expiry. Step first at joins to see
    /// the correction. Times are nanoseconds since 2000-01-01 noon GPS.
    pub fn kinematics(&self, now: i64) -> Result<Kinematics, Unusable> {
        let estimate = self.estimate().ok_or(Unusable::NotInitialized)?;
        let mut tag = self.tag();
        if tag.quality != Quality::Valid {
            return Err(Unusable::Invalid);
        }
        if now < tag.sample.0 {
            return Err(Unusable::Early);
        }
        if now > tag.valid_through.0 {
            return Err(Unusable::Expired);
        }
        let elapsed = now.abs_diff(tag.sample.0);
        if elapsed > MINUTE as u64 {
            return Err(Unusable::Horizon);
        }
        tag.sample = Gps(now);
        self.perturbation.elapsed(now).ok_or(Unusable::Horizon)?;
        self.profile
            .query::<S>(estimate.orbit.state, elapsed, tag, &self.perturbation)
    }

    /// Replace the entire estimate and reset counts on successful validation.
    pub fn initialize(&mut self, prior: &Prior) -> Result<(), Status> {
        let age = prior
            .tag
            .checked_sub(prior.last_accepted)
            .ok_or(InvalidInput)?;
        if !(0..=VALIDITY).contains(&age)
            || age % MINUTE != 0
            || !prior.state.iter().all(|x| x.is_finite())
            || !valid(&prior.factor)
        {
            return Err(InvalidInput);
        }
        self.perturbation.elapsed(prior.tag).ok_or(FieldHorizon)?;
        let mut cache = self.perturbation;
        if !cache.refresh::<S>(prior) {
            return Err(NumericalError);
        }
        self.perturbation = cache;
        self.estimate = Some(Estimate {
            version: VERSION,
            orbit: *prior,
            valid: true,
            outcome: Initialized.into(),
            accepted: 0,
            rejected: 0,
            missing: 0,
        });
        Ok(())
    }

    /// Advance one consecutive tick. A refused tick leaves the estimate unchanged.
    pub fn step(&mut self, tag: i64, fix: Option<&Fix>, scratch: &mut Scratch) -> Report {
        let Some(e) = &mut self.estimate else {
            return NotInitialized.into();
        };
        if !e.valid {
            return RestartRequired.into();
        }
        match tag.checked_sub(e.orbit.tag) {
            None => return InvalidInput.into(),
            Some(0) => return Duplicate.into(),
            Some(..0) => return Late.into(),
            Some(d) if d != self.profile.period => return OffGrid.into(),
            _ => (),
        }
        if self.perturbation.elapsed(tag).is_none() {
            return FieldHorizon.into();
        }
        let Some(age) = tag.checked_sub(e.orbit.last_accepted) else {
            return InvalidInput.into();
        };
        if !self
            .profile
            .predict::<S>(&mut e.orbit, scratch, &self.perturbation)
        {
            e.valid = false;
            e.outcome = NumericalError.into();
            return e.outcome;
        }
        e.orbit.tag = tag;
        let report = if age > VALIDITY {
            Expired.into()
        } else if let Some(f) = fix {
            if !f
                .value
                .iter()
                .chain(f.covariance.iter().flatten())
                .all(|x| x.is_finite())
            {
                InvalidInput.into()
            } else if f.tag < tag {
                Late.into()
            } else if f.tag > tag {
                OffGrid.into()
            } else {
                self.profile.correct::<S>(&mut e.orbit, f, scratch)
            }
        } else {
            Missing.into()
        };
        e.valid = !matches!(report.status, Expired | NumericalError);
        let count = if report.status == Accepted {
            e.orbit.last_accepted = tag;
            &mut e.accepted
        } else if fix.is_some() {
            &mut e.rejected
        } else {
            &mut e.missing
        };
        *count = count.saturating_add(1);
        if e.valid && !self.perturbation.refresh::<S>(&e.orbit) {
            e.valid = false;
            e.outcome = NumericalError.into();
            return e.outcome;
        }
        e.outcome = report;
        report
    }
}
fn valid(l: &Factor) -> bool {
    l.iter().all(|x| x.is_finite()) && [0, 2, 5, 9, 14, 20].iter().all(|&i| l[i] > 0.)
}

#[cfg(test)]
extern crate std;
#[cfg(test)]
mod references;

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Status>();
    check::<Unusable>();
};
