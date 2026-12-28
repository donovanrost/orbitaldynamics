//! Estimate metadata only. The caller supplies the time origin and owns delivery.
#![no_std]
#![forbid(unsafe_code)]
#![deny(clippy::float_arithmetic)]

pub const VERSION: u8 = 1;

/// Signed nanoseconds since 2000-01-01 12:00 GPS.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct Gps(pub i64);

/// Nanoseconds since the caller's scenario epoch.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct Scenario(pub u64);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u8)]
pub enum Quality {
    Missing = 0,
    Invalid = 1,
    Valid = 2,
}

impl Quality {
    pub const fn from_code(code: u8) -> Option<Self> {
        match code {
            0 => Some(Self::Missing),
            1 => Some(Self::Invalid),
            2 => Some(Self::Valid),
            _ => None,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u8)]
pub enum Source {
    RecordedEstimate = 1,
    ReferenceStandIn = 2,
}

impl Source {
    pub const fn from_code(code: u8) -> Option<Self> {
        match code {
            1 => Some(Self::RecordedEstimate),
            2 => Some(Self::ReferenceStandIn),
            _ => None,
        }
    }
}

/// Both times use the same basis. Missing samples carry no meaningful times.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct TagV1<T> {
    pub sample: T,
    pub valid_through: T,
    pub quality: Quality,
    pub source: Source,
}

impl<T: Ord> TagV1<T> {
    /// Inclusive validity for channels with an explicit expiry.
    pub fn covers(&self, now: T) -> bool {
        self.quality == Quality::Valid && self.sample <= now && now <= self.valid_through
    }
}

impl TagV1<Scenario> {
    /// Invalid samples still have an age. Missing and future samples do not.
    pub fn age_at(&self, now: Scenario) -> Option<u64> {
        if self.quality == Quality::Missing {
            return None;
        }
        now.0.checked_sub(self.sample.0)
    }
}

impl TagV1<Gps> {
    pub fn age_at(&self, now: Gps) -> Option<u64> {
        (self.quality != Quality::Missing && now >= self.sample)
            .then(|| now.0.abs_diff(self.sample.0))
    }
}

/// GPS instant at scenario time zero.
#[derive(Clone, Copy, Debug)]
pub struct ScenarioEpoch(pub Gps);

impl ScenarioEpoch {
    pub fn to_scenario(self, time: Gps) -> Option<Scenario> {
        let Gps(epoch) = self.0;
        (time.0 >= epoch).then(|| Scenario(time.0.abs_diff(epoch)))
    }

    /// None means a present timestamp precedes the epoch, distinct from Missing.
    pub fn map(self, tag: TagV1<Gps>) -> Option<TagV1<Scenario>> {
        let (sample, valid_through) = if tag.quality == Quality::Missing {
            (Scenario(0), Scenario(0))
        } else {
            (
                self.to_scenario(tag.sample)?,
                self.to_scenario(tag.valid_through)?,
            )
        };
        Some(TagV1 {
            sample,
            valid_through,
            quality: tag.quality,
            source: tag.source,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn full_range_and_inclusive_expiry() {
        let epoch = ScenarioEpoch(Gps(i64::MIN));
        assert_eq!(epoch.to_scenario(Gps(i64::MAX)), Some(Scenario(u64::MAX)));
        let epoch = ScenarioEpoch(Gps(-1));
        assert_eq!(epoch.to_scenario(Gps(-2)), None);
        let tag = TagV1 {
            sample: Gps(-1),
            valid_through: Gps(299_999_999_999),
            quality: Quality::Valid,
            source: Source::RecordedEstimate,
        };
        let mapped = epoch.map(tag).unwrap();
        assert_eq!(mapped.sample, Scenario(0));
        assert!(mapped.covers(Scenario(300_000_000_000)));
        assert!(!mapped.covers(Scenario(300_000_000_001)));
        assert!(!tag.covers(Gps(-2)));
        assert_eq!(tag.age_at(Gps(-2)), None);
        assert_eq!(
            epoch
                .map(TagV1 {
                    valid_through: Gps(i64::MAX),
                    ..tag
                })
                .unwrap()
                .valid_through,
            Scenario(1 << 63)
        );
    }

    #[test]
    fn absence_is_distinct_from_bad_time_and_bad_quality() {
        let epoch = ScenarioEpoch(Gps(1));
        let tag = TagV1 {
            sample: Gps(2),
            valid_through: Gps(3),
            quality: Quality::Invalid,
            source: Source::ReferenceStandIn,
        };
        let mapped = epoch.map(tag).unwrap();
        assert_eq!(mapped.age_at(Scenario(2)), Some(1));
        assert_eq!(mapped.age_at(Scenario(0)), None);
        assert!(!mapped.covers(Scenario(2)));
        assert_eq!(
            epoch.map(TagV1 {
                sample: Gps(0),
                ..tag
            }),
            None
        );
        assert_eq!(
            epoch.map(TagV1 {
                valid_through: Gps(0),
                ..tag
            }),
            None
        );
        let missing = epoch
            .map(TagV1 {
                quality: Quality::Missing,
                sample: Gps(0),
                ..tag
            })
            .unwrap();
        assert_eq!(
            (missing.sample, missing.valid_through),
            (Scenario(0), Scenario(0))
        );
        assert_eq!(missing.age_at(Scenario(1)), None);
        assert_eq!(missing.source, tag.source);
    }
}
