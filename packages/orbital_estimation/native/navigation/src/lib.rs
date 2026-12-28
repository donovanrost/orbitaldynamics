//! Bounded Earth J₂ orbit estimation. See the package's navigation contract.
#![no_std]
#![forbid(unsafe_code)]

pub mod correlated;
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
}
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

#[derive(Clone, Copy)]
pub struct Navigator<S> {
    profile: Profile,
    estimate: Option<Estimate>,
    math: core::marker::PhantomData<S>,
}

use Status::*;
impl<S: Sqrt> Navigator<S> {
    /// Frozen 60 s navigation experiment.
    pub fn gnss_minute() -> Self {
        Self {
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
            | (true, Expired | NumericalError | NotInitialized | Duplicate | RestartRequired) => {
                Quality::Invalid
            }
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
        self.profile.query::<S>(estimate.orbit.state, elapsed, tag)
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
        let Some(age) = tag.checked_sub(e.orbit.last_accepted) else {
            return InvalidInput.into();
        };
        if !self.profile.predict::<S>(&mut e.orbit, scratch) {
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
