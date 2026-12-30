use super::{era, NativeRecord, Records, Table};
use super::{Eop, InputError, OrientationError, Predicted, Resolved};
/// Epoch scale of J2000 seconds. TDB uses the geocentric Circular 179 approximation.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Scale {
    Utc,
    Tai,
    Tt,
    Tdb,
}
const UNIT: i64 = 1_000_000_000_000_000;
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Instant {
    pub sec: i64,
    pub fs: i64,
}
impl Instant {
    fn add(self, seconds: i64, fraction: i64) -> Self {
        let fs = self.fs + fraction;
        Self {
            sec: self.sec + seconds + fs.div_euclid(UNIT),
            fs: fs.rem_euclid(UNIT),
        }
    }
    pub fn project(self) -> f64 {
        if self.sec < 0 && self.fs > 0 {
            (self.sec + 1) as f64 + (self.fs - UNIT) as f64 / UNIT as f64
        } else {
            self.sec as f64 + self.fs as f64 / UNIT as f64
        }
    }
}

/// Effective UTC and TAI starts in J2000 seconds.
#[repr(C)]
#[derive(Clone, Copy)]
pub struct Leap {
    utc_start_s: i64,
    tai_start_s: i64,
    tai_minus_utc_s: i64,
}
// SAFETY: three consecutive i64s, no padding or restricted bit patterns.
unsafe impl NativeRecord for Leap {}
impl Leap {
    pub fn new(utc_start_s: i64, tai_minus_utc_s: i64) -> Result<Self, InputError> {
        if tai_minus_utc_s.unsigned_abs() > 86400 {
            return Err(InputError::LeapOffset);
        }
        Ok(Self {
            utc_start_s,
            tai_start_s: utc_start_s
                .checked_add(tai_minus_utc_s)
                .ok_or(InputError::LeapOverflow)?,
            tai_minus_utc_s,
        })
    }
}

/// Reverse chronological offset publication. Empty means no UTC conversion.
#[derive(Clone, Copy)]
pub struct Leaps<'a>(Records<'a, Leap>);
impl<'a> Leaps<'a> {
    pub fn new(rows: Records<'a, Leap>) -> Result<Self, InputError> {
        let mut previous: Option<Leap> = None;
        for (i, r) in rows.iter().enumerate() {
            let expected = Leap::new(r.utc_start_s, r.tai_minus_utc_s)?;
            if expected.tai_start_s != r.tai_start_s {
                return Err(InputError::InconsistentLeap(i));
            }
            if let Some(p) = previous {
                if r.utc_start_s >= p.utc_start_s {
                    return Err(InputError::UtcOrder(i));
                }
                if r.tai_start_s >= p.tai_start_s {
                    return Err(InputError::TaiOrder(i));
                }
            }
            previous = Some(r);
        }
        Ok(Self(rows))
    }
    /// Only for immutable publications with strictly descending UTC and TAI
    /// starts, TAI = UTC + offset and offsets bounded by one day.
    pub fn from_prevalidated_entries(rows: Records<'a, Leap>) -> Self {
        Self(rows)
    }
}

// Historical UTC and unrepresentable civil instants use the scalar resolver.
fn offset(entries: &Leaps<'_>, sec: i64, utc: bool) -> Result<i64, OrientationError> {
    let mut next = None;
    for r in entries.0.iter() {
        let start = if utc { r.utc_start_s } else { r.tai_start_s };
        let d = r.tai_minus_utc_s;
        if d.unsigned_abs() > 86400 {
            return Err(OrientationError::InvalidOffset);
        }
        if sec >= start {
            if let Some((limit, after)) = next {
                if sec == limit - 1 && (if utc { d > after } else { d < after }) {
                    return Err(OrientationError::CivilDiscontinuity);
                }
            }
            return Ok(d);
        }
        next = Some((start, d));
    }
    Err(OrientationError::LeapCoverage)
}

// Same one-step inverse as Foundation.TimeScale.
fn tdb_minus_tt(s: f64) -> f64 {
    let t = s / 3_155_760_000.;
    0.001657 * (628.3076 * t + 6.2401).sin()
        + 0.000022 * (575.3385 * t + 4.2970).sin()
        + 0.000014 * (1256.6152 * t + 6.1969).sin()
        + 0.000005 * (606.9777 * t + 4.0212).sin()
        + 0.000005 * (52.9691 * t + 0.4444).sin()
        + 0.000002 * (21.3299 * t + 5.5431).sin()
        + 0.000010 * t * (628.3076 * t + 4.2490).sin()
}
impl Table<'_> {
    /// Resolve TT seconds, ERA radians and EOP. A daily non-UTC query
    /// does not require a leap lookup. Missing civil labels require scalar resolution.
    pub fn resolve(
        &self,
        epoch: Instant,
        scale: Scale,
        fixed: Option<Eop>,
        leaps: &Leaps<'_>,
        predicted: Predicted,
    ) -> Result<Resolved, OrientationError> {
        if !(0..UNIT).contains(&epoch.fs) || epoch.sec.unsigned_abs() > 1 << 52 {
            return Err(OrientationError::InvalidEpoch);
        }
        let utc = scale == Scale::Utc;
        let tai = match scale {
            Scale::Utc => {
                let d = offset(leaps, epoch.sec, true)?;
                epoch.add(d, 0)
            }
            Scale::Tai => epoch,
            Scale::Tt => epoch.add(-32, -184_000_000_000_000),
            Scale::Tdb => epoch.add(
                -32,
                -184_000_000_000_000 - (tdb_minus_tt(epoch.project()) * UNIT as f64).round() as i64,
            ),
        };
        let tt = tai.add(32, 184_000_000_000_000).project();
        let (d, p) = if let Some(p) = fixed {
            let d = if utc {
                0
            } else {
                offset(leaps, tai.sec, false)?
            };
            if !p.finite() {
                return Err(OrientationError::InvalidEop);
            }
            if p.ut1_minus_utc_s.abs() >= 0.9 {
                return Err(OrientationError::Ut1Range);
            }
            (d, p)
        } else {
            self.daily(tai.sec, tai.fs, tai.project(), predicted)?
        };
        if d.unsigned_abs() > 86400 {
            return Err(OrientationError::InvalidOffset);
        }
        let angle = if utc {
            era(epoch.project(), p.ut1_minus_utc_s)
        } else {
            let ut1 = tai.add(-d, (p.ut1_minus_utc_s * UNIT as f64).round() as i64);
            era(ut1.project(), 0.)
        };
        Ok(Resolved {
            tt_s: tt,
            era_rad: angle,
            eop: p,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn publication_requires_consistent_strictly_descending_starts() {
        let row = |u, d| Leap::new(u, d).unwrap();
        let valid = |rows: &[Leap]| Leaps::new(Records::new(rows)).is_ok();
        assert!(valid(&[]));
        assert!(valid(&[row(0, 37), row(-86400, 36)]));
        for older in [row(0, 36), row(1, 35), row(-1, 38), row(-1, 39)] {
            assert!(!valid(&[row(0, 37), older]));
        }
        assert!(!valid(&[Leap {
            tai_start_s: 38,
            ..row(0, 37)
        }]));
        for d in [86401, -86401, i64::MIN, i64::MAX] {
            assert!(Leap::new(0, d).is_err());
            assert!(!valid(&[Leap {
                tai_minus_utc_s: d,
                ..row(0, 37)
            }]));
        }
        for d in [-86400, 86400] {
            assert!(valid(&[row(0, d)]))
        }
        assert!(Leap::new(i64::MAX, 1).is_err());
        assert!(Leap::new(i64::MIN, -1).is_err());
    }
    #[test]
    fn civil_discontinuities_use_the_correct_axis() {
        // 2017-01-01 00:00 UTC, after the 2016-12-31 insertion.
        let u = 536_500_800;
        for (before, after) in [(36, 37), (37, 36)] {
            let entries = [Leap::new(u, after).unwrap(), Leap::new(0, before).unwrap()];
            let leaps = Leaps::new(Records::new(&entries)).unwrap();
            for utc in [true, false] {
                let start = if utc { u } else { u + after };
                let missing = if utc { before > after } else { before < after };
                assert_eq!(offset(&leaps, start - 2, utc), Ok(before));
                assert_eq!(
                    offset(&leaps, start - 1, utc),
                    if missing {
                        Err(OrientationError::CivilDiscontinuity)
                    } else {
                        Ok(before)
                    }
                );
                assert_eq!(offset(&leaps, start, utc), Ok(after));
                assert_eq!(offset(&leaps, start + 1, utc), Ok(after));
                assert_eq!(
                    offset(&leaps, -1_000_000_000, utc),
                    Err(OrientationError::LeapCoverage)
                );
            }
        }
    }
}
