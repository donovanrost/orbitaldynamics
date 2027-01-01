//! Hard numerical constraints for one spacecraft, in caller order.
//! Callers bind validated evidence to candidates and enforce any additional policy.
//! Missing checks, invalid checks and measured threshold failures remain distinct.
//! Both checks validate thresholds before evidence. A non-finite required
//! volume is a threshold error and returns [`Error::NonFiniteThreshold`].
#![forbid(unsafe_code)]

use orbital_data_storage_recorder::megabytes;

/// Fractions in chronological order. Each pair is (before, after) one activity.
#[derive(Clone, Copy, Debug)]
pub struct ChargeTrace<'a> {
    pub initial: f64,
    pub rows: &'a [(f64, f64)],
    pub final_soc: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Position {
    Initial,
    Before(usize),
    After(usize),
    Final,
}

#[derive(Clone, Copy, Debug)]
pub enum Capacity {
    /// Integrated pass capacity in net information bits.
    SupportedBits(f64),
    /// Link budget in decimal megabytes.
    SupportedVolumeMb(f64),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Metric {
    CompletionFraction,
    ShortfallMb,
}

#[derive(Clone, Copy, Debug)]
pub struct Downlink {
    pub capacity: Capacity,
    pub required_volume_mb: f64,
    pub metric: Metric,
    /// Minimum completion fraction or maximum shortfall in decimal MB.
    pub threshold: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    NonFiniteThreshold,
    ThresholdOutOfDomain,
    NonFiniteEvidence,
    EvidenceOutOfDomain,
    Overflow,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::NonFiniteThreshold => f.write_str("non-finite feasibility threshold"),
            Self::ThresholdOutOfDomain => f.write_str("feasibility threshold outside domain"),
            Self::NonFiniteEvidence => f.write_str("non-finite feasibility evidence"),
            Self::EvidenceOutOfDomain => f.write_str("feasibility evidence outside domain"),
            Self::Overflow => f.write_str("feasibility arithmetic overflow"),
        }
    }
}

impl core::error::Error for Error {}

/// Signed slack is positive on the satisfying side, zero at equality.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Check {
    pub actual: f64,
    pub threshold: f64,
    pub margin: f64,
    pub passed: bool,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ChargeOutcome {
    pub minimum_soc: Check,
    /// First minimum in trace order. Row indices start at zero.
    pub limiting: Position,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct DownlinkOutcome {
    pub supported_volume_mb: f64,
    pub required_volume_mb: f64,
    pub metric: Metric,
    pub check: Check,
}

impl ChargeTrace<'_> {
    pub fn check(self, threshold: f64) -> Result<ChargeOutcome, Error> {
        if !threshold.is_finite() {
            return Err(Error::NonFiniteThreshold);
        }
        if !(0.0..=1.0).contains(&threshold) {
            return Err(Error::ThresholdOutOfDomain);
        }
        let mut actual = f64::INFINITY;
        let mut limiting = Position::Initial;
        let mut visit = |soc: f64, pos| {
            if !soc.is_finite() {
                return Err(Error::NonFiniteEvidence);
            }
            if !(0.0..=1.0).contains(&soc) {
                return Err(Error::EvidenceOutOfDomain);
            }
            if soc < actual {
                actual = soc;
                limiting = pos;
            }
            Ok(())
        };
        visit(self.initial, Position::Initial)?;
        for (i, &(before, after)) in self.rows.iter().enumerate() {
            visit(before, Position::Before(i))?;
            visit(after, Position::After(i))?;
        }
        visit(self.final_soc, Position::Final)?;
        Ok(ChargeOutcome {
            limiting,
            minimum_soc: Check {
                actual,
                threshold,
                margin: actual - threshold,
                passed: actual >= threshold,
            },
        })
    }
}

impl Downlink {
    pub fn check(self) -> Result<DownlinkOutcome, Error> {
        let Self {
            capacity,
            required_volume_mb: q,
            metric,
            threshold,
        } = self;
        if !threshold.is_finite() || !q.is_finite() {
            return Err(Error::NonFiniteThreshold);
        }
        if q <= 0.0 || threshold < 0.0 || (metric == Metric::CompletionFraction && threshold > 1.0)
        {
            return Err(Error::ThresholdOutOfDomain);
        }
        let raw = match capacity {
            Capacity::SupportedBits(v) | Capacity::SupportedVolumeMb(v) => v,
        };
        if !raw.is_finite() {
            return Err(Error::NonFiniteEvidence);
        }
        if raw < 0.0 {
            return Err(Error::EvidenceOutOfDomain);
        }
        let supported_volume_mb = match capacity {
            Capacity::SupportedBits(bits) => megabytes(bits),
            Capacity::SupportedVolumeMb(mb) => mb,
        };
        let check = match metric {
            Metric::CompletionFraction => {
                // An overflowing division invalidates the measurement before clipping.
                let ratio = supported_volume_mb / q;
                if !ratio.is_finite() {
                    return Err(Error::Overflow);
                }
                let actual = ratio.min(1.0);
                Check {
                    actual,
                    threshold,
                    margin: actual - threshold,
                    passed: actual >= threshold,
                }
            }
            Metric::ShortfallMb => {
                let actual = (q - supported_volume_mb).max(0.0);
                Check {
                    actual,
                    threshold,
                    margin: threshold - actual,
                    passed: actual <= threshold,
                }
            }
        };
        Ok(DownlinkOutcome {
            supported_volume_mb,
            required_volume_mb: q,
            metric,
            check,
        })
    }
}

#[derive(Clone, Copy, Debug, Default)]
pub struct Candidate<'a> {
    /// Trace and minimum acceptable fraction.
    pub charge: Option<(ChargeTrace<'a>, f64)>,
    pub downlink: Option<Downlink>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Outcome {
    pub charge: Option<Result<ChargeOutcome, Error>>,
    pub downlink: Option<Result<DownlinkOutcome, Error>>,
}

impl Outcome {
    /// Numeric eligibility only. Both constraints must be present and satisfied.
    pub fn eligible(&self) -> bool {
        matches!(self.charge,Some(Ok(c)) if c.minimum_soc.passed)
            && matches!(self.downlink,Some(Ok(d)) if d.check.passed)
    }
}

/// Evaluate both constraints independently, retaining every input position.
pub fn evaluate<'a>(
    candidates: impl IntoIterator<Item = Candidate<'a>> + 'a,
) -> impl Iterator<Item = Outcome> + 'a {
    candidates.into_iter().map(|c| Outcome {
        charge: c.charge.map(|(trace, t)| trace.check(t)),
        downlink: c.downlink.map(Downlink::check),
    })
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};
