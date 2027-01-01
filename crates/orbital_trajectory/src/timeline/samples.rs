//! Ordered samples in projected J2000 UTC seconds, in EME2000 axes.
use super::{finite, V};
use orbital_orientation::{NativeRecord, Records};

#[derive(Clone, Copy, Debug)]
#[repr(C)]
pub struct SunSample {
    pub utc_s: f64,
    pub position_km: V,
}

#[derive(Clone, Copy, Debug)]
#[repr(C)]
pub struct OrbitSample {
    pub utc_s: f64,
    pub position_km: V,
    pub velocity_km_s: V,
}

// SAFETY: repr(C) with only consecutive binary64 words, all bits valid.
unsafe impl NativeRecord for SunSample {}
unsafe impl NativeRecord for OrbitSample {}

impl From<[f64; 7]> for OrbitSample {
    fn from([utc_s, x, y, z, u, v, w]: [f64; 7]) -> Self {
        Self {
            utc_s,
            position_km: [x, y, z],
            velocity_km_s: [u, v, w],
        }
    }
}
/// UTC key and lazy payload validation for a trajectory series.
pub trait Sample: NativeRecord {
    fn utc_s(self) -> f64;
    fn finite(self) -> bool;
}
impl Sample for SunSample {
    #[inline]
    fn utc_s(self) -> f64 {
        self.utc_s
    }
    #[inline]
    fn finite(self) -> bool {
        self.utc_s.is_finite() & finite(self.position_km)
    }
}
impl Sample for OrbitSample {
    #[inline]
    fn utc_s(self) -> f64 {
        self.utc_s
    }
    #[inline(always)]
    fn finite(self) -> bool {
        self.utc_s.is_finite() & finite(self.position_km) & finite(self.velocity_km_s)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SampleError {
    TooFew,
    NonfiniteTime(usize),
    TimeOrder(usize),
}

impl core::fmt::Display for SampleError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::TooFew => f.write_str("too few orbit samples"),
            Self::NonfiniteTime(i) => write!(f, "non-finite time at sample {i}"),
            Self::TimeOrder(i) => write!(f, "time out of order at sample {i}"),
        }
    }
}

impl core::error::Error for SampleError {}

/// At least two ordered samples. Payloads are checked lazily at query time.
#[derive(Clone, Copy)]
pub struct Samples<'a, T>(Records<'a, T>);
impl<'a, T: Sample> Samples<'a, T> {
    pub fn new(rows: &'a [T]) -> Result<Self, SampleError> {
        Self::checked(Records::new(rows))
    }
    pub fn checked(rows: Records<'a, T>) -> Result<Self, SampleError> {
        let mut previous = f64::NEG_INFINITY;
        for (i, row) in rows.iter().enumerate() {
            let t = row.utc_s();
            if !t.is_finite() {
                return Err(SampleError::NonfiniteTime(i));
            }
            if t <= previous {
                return Err(SampleError::TimeOrder(i));
            }
            previous = t;
        }
        Self::from_prevalidated_times(rows).ok_or(SampleError::TooFew)
    }
    /// Skip the scan only when the exact immutable rows have already been
    /// checked for finite strictly increasing projected UTC seconds.
    pub fn from_prevalidated_times(rows: Records<'a, T>) -> Option<Self> {
        (rows.len() >= 2).then_some(Self(rows))
    }
    pub(super) fn count(self) -> usize {
        self.0.len()
    }
    #[inline]
    pub(super) fn time(self, i: usize) -> f64 {
        self.0.get(i).unwrap().utc_s()
    }
    #[inline(always)]
    pub(super) fn row(self, i: usize) -> Option<T> {
        let r = self.0.get(i)?;
        r.finite().then_some(r)
    }
    pub(super) fn preceding(self, t: f64) -> Option<usize> {
        let i = self.0.partition_point(|r| r.utc_s() <= t).checked_sub(1)?;
        let end = if i + 1 == self.count() {
            t == self.time(i)
        } else {
            t < self.time(i + 1)
        };
        (end && self.time(i) <= t).then_some(i)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn valid(keys: &[f64]) -> bool {
        let sun: Vec<_> = keys
            .iter()
            .map(|&utc_s| SunSample {
                utc_s,
                position_km: [0.; 3],
            })
            .collect();
        let orbit: Vec<_> = keys
            .iter()
            .map(|&utc_s| OrbitSample {
                utc_s,
                position_km: [0.; 3],
                velocity_km_s: [0.; 3],
            })
            .collect();
        let result = Samples::new(&sun).is_ok();
        assert_eq!(result, Samples::new(&orbit).is_ok());
        result
    }
    #[test]
    fn strict_projected_times_on_both_series() {
        assert!(valid(&[1., 2., 3.]));
        for keys in [
            &[][..],
            &[1.],
            &[-0., 0.],
            &[1., 2., 1.],
            &[1., 2., 2.],
            &[1., 2., -1.],
        ] {
            assert!(!valid(keys))
        }
        for i in 0..3 {
            for bad in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
                let mut keys = [1., 2., 3.];
                keys[i] = bad;
                assert!(!valid(&keys));
            }
        }
    }
}
