//! Isolated time boundaries. No clock reads, allocation, publication or worker state.
#![no_std]
#![forbid(unsafe_code)]

use orbital_foundation_estimate_tag::{Gps, Quality, TagV1};

#[derive(Debug, Copy, Clone, PartialEq, Eq)]
pub enum Error {
    Range,
    Precision,
    Revision,
    Coverage,
    Invalid,
    Future,
    Stale,
    Uncertain,
}

/// One unwrapped hardware counter segment. A reset starts a new generation.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Identity {
    pub clock: u32,
    pub generation: u32,
    pub revision: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Reading {
    pub identity: Identity,
    pub tick: u64,
}

#[derive(Debug, Clone, Copy)]
pub struct Correlation {
    pub identity: Identity,
    pub first: u64,
    pub last: u64,
    pub at_first: Gps,
    pub ns_per_tick: u64,
    pub uncertainty_ns: u64,
}

#[derive(Debug, PartialEq, Eq)]
pub struct Window {
    earliest: Gps,
    latest: Gps,
    reading: Reading,
}

impl Correlation {
    pub fn resolve(&self, reading: Reading) -> Result<Window, Error> {
        if self.identity != reading.identity {
            return Err(Error::Revision);
        }
        if self.ns_per_tick == 0 || self.last < self.first {
            return Err(Error::Invalid);
        }
        if !(self.first..=self.last).contains(&reading.tick) {
            return Err(Error::Coverage);
        }
        let elapsed = (reading.tick - self.first)
            .checked_mul(self.ns_per_tick)
            .ok_or(Error::Range)?;
        let gps = self
            .at_first
            .0
            .checked_add_unsigned(elapsed)
            .ok_or(Error::Range)?;
        Ok(Window {
            earliest: Gps(gps
                .checked_sub_unsigned(self.uncertainty_ns)
                .ok_or(Error::Range)?),
            latest: Gps(gps
                .checked_add_unsigned(self.uncertainty_ns)
                .ok_or(Error::Range)?),
            reading,
        })
    }
}

impl Window {
    pub fn evidence(&self) -> (Reading, Gps, Gps) {
        (self.reading, self.earliest, self.latest)
    }

    /// Only a wholly covered window can support a freshness decision.
    pub fn check(&self, tag: TagV1<Gps>) -> Result<(), Error> {
        if tag.quality != Quality::Valid
            || tag.valid_through < tag.sample
            || self.latest < self.earliest
        {
            Err(Error::Invalid)
        } else if self.latest < tag.sample {
            Err(Error::Future)
        } else if self.earliest > tag.valid_through {
            Err(Error::Stale)
        } else if tag.covers(self.earliest) && tag.covers(self.latest) {
            Ok(())
        } else {
            Err(Error::Uncertain)
        }
    }
}

pub mod atomic {
    use super::{Error, Gps};
    pub(super) const FS_PER_NS: i128 = 1_000_000;
    pub(super) const NS_PER_S: i128 = 1_000_000_000;
    const GPS_TO_TAI_NS: i128 = 19 * NS_PER_S;

    /// TAI femtoseconds from 2000-01-01 noon TAI, after scale resolution.
    #[derive(Debug, Clone, Copy, PartialEq, Eq)]
    pub struct TaiFs(pub i128);

    impl From<Gps> for TaiFs {
        fn from(gps: Gps) -> Self {
            Self((i128::from(gps.0) + GPS_TO_TAI_NS) * FS_PER_NS)
        }
    }

    impl TaiFs {
        pub fn gps(self) -> Result<Gps, Error> {
            if self.0.rem_euclid(FS_PER_NS) != 0 {
                return Err(Error::Precision);
            }
            i64::try_from(self.0 / FS_PER_NS - GPS_TO_TAI_NS)
                .map(Gps)
                .map_err(|_| Error::Range)
        }
    }
}

#[cfg(feature = "external")]
pub mod bridge {
    use super::{
        Error,
        atomic::{FS_PER_NS, NS_PER_S, TaiFs},
    };
    use hifitime::{Duration, Epoch};
    const NOON_TAI_NS: i128 = 3_155_716_800 * NS_PER_S;

    impl TaiFs {
        pub fn split(self) -> Result<Bridge, Error> {
            let ns = self.0.div_euclid(FS_PER_NS) + NOON_TAI_NS;
            let max = Duration::MAX.total_nanoseconds();
            if !(Duration::MIN.total_nanoseconds()..=max).contains(&ns)
                || (ns == max && self.0.rem_euclid(FS_PER_NS) != 0)
            {
                return Err(Error::Range);
            }
            let duration = Duration::from_total_nanoseconds(ns);
            if duration.total_nanoseconds() != ns {
                return Err(Error::Range);
            }
            Ok(Bridge {
                floor: Epoch::from_tai_duration(duration),
                remainder_fs: self.0.rem_euclid(FS_PER_NS) as u32,
            })
        }
    }

    pub struct Bridge {
        floor: Epoch,
        remainder_fs: u32,
    }

    impl Bridge {
        pub fn restore(&self) -> TaiFs {
            let ns = self.floor.to_tai_duration().total_nanoseconds() - NOON_TAI_NS;
            TaiFs(ns * FS_PER_NS + i128::from(self.remainder_fs))
        }

        pub fn exact_epoch(&self) -> Result<Epoch, Error> {
            if self.remainder_fs != 0 {
                Err(Error::Precision)
            } else {
                Ok(self.floor)
            }
        }
    }
}
