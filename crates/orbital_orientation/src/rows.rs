//! Borrowed native records. Never form a reference to an unaligned field.
use super::{InputError, OrientationError, Rotation, V};

/// A plain numeric record suitable for borrowing from native storage.
///
/// # Safety
/// Implementors must have stable, padding-free layout, nonzero size, and
/// accept every bit pattern with no validity or aliasing requirements.
pub unsafe trait NativeRecord: Copy {}
// SAFETY: binary64 values and their arrays accept every bit pattern.
unsafe impl NativeRecord for f64 {}
unsafe impl NativeRecord for V {}

#[derive(Clone, Copy)]
#[repr(C, packed)]
struct Slot<T>(T);

/// Immutable records read by value, even when storage is unaligned.
#[derive(Clone, Copy)]
pub struct Records<'a, T>(&'a [Slot<T>]);

impl<'a, T: NativeRecord> Records<'a, T> {
    pub fn new(rows: &'a [T]) -> Self {
        // SAFETY: Slot has the same stride and field offset as T and alignment
        // one. The shared borrow cannot outlive or mutate the original slice.
        Self(unsafe { std::slice::from_raw_parts(rows.as_ptr().cast(), rows.len()) })
    }

    /// Borrow whole native-endian records at any alignment. Checks shape
    /// only. Use the corresponding checked table constructor for content.
    pub fn from_ne_bytes(bytes: &'a [u8]) -> Option<Self> {
        // SAFETY: Slot<T> has alignment one. NativeRecord guarantees all
        // words are initialized numeric data with no padding or invalid bits.
        let (prefix, rows, tail) = unsafe { bytes.align_to::<Slot<T>>() };
        (prefix.is_empty() && tail.is_empty()).then_some(Self(rows))
    }
    pub fn len(self) -> usize {
        self.0.len()
    }
    pub fn is_empty(self) -> bool {
        self.0.is_empty()
    }
    #[inline]
    pub fn get(self, i: usize) -> Option<T> {
        self.0.get(i).map(|r| r.0)
    }
    #[inline]
    pub fn iter(self) -> impl ExactSizeIterator<Item = T> + 'a {
        self.0.iter().map(|r| r.0)
    }
    #[inline]
    pub fn partition_point(self, mut f: impl FnMut(T) -> bool) -> usize {
        self.0.partition_point(|r| f(r.0))
    }
}

/// Implicit TT grid with two preceding samples and a six-point stencil.
/// CIP samples are X, Y, s in radians. Corrections are xp and yp in
/// arcseconds and UT1 in seconds.
#[derive(Clone, Copy)]
pub struct Grid<'a> {
    pub first_tt_s: f64,
    pub step_s: f64,
    pub samples: Records<'a, V>,
}
impl Grid<'_> {
    pub(super) fn valid(&self) -> bool {
        self.first_tt_s.is_finite()
            && self.step_s.is_finite()
            && self.step_s > 0.
            && self.samples.len() >= 6
    }
    pub(super) fn knots(&self, k: usize) -> Option<impl Iterator<Item = V> + Clone + '_> {
        Some(
            self.samples
                .0
                .get(k..k.checked_add(6)?)?
                .iter()
                .map(|r| r.0),
        )
    }
}

/// Celestial pole grid, closed TT coverage and EME2000 to GCRF bias.
#[derive(Clone, Copy)]
pub struct Pole<'a> {
    pub grid: Grid<'a>,
    pub last_tt_s: f64,
    pub bias: Rotation,
}

#[derive(Clone, Copy, Default)]
pub enum Interpolation {
    #[default]
    Linear,
    Cubic,
}

/// The first and last intervals always use linear interpolation. On interior
/// intervals the outer keys must be ordered even when every group is linear.
#[derive(Clone, Copy, Default)]
pub struct Policy {
    pub ut1: Interpolation,
    pub polar_motion: Interpolation,
    pub celestial_pole: Interpolation,
    pub reject_node: bool,
    pub reject_interval: bool,
}

/// One UTC midnight. All times use J2000 coordinates.
#[repr(transparent)]
#[derive(Clone, Copy)]
pub struct DailyRow([f64; 10]);
// SAFETY: transparent array of ten binary64 values. Flags are read numerically.
unsafe impl NativeRecord for DailyRow {}
impl DailyRow {
    pub fn new(
        utc_s: f64,
        tai_minus_utc_s: f64,
        ut1_minus_tai_s: f64,
        pole_arcsec: [f64; 2],
        offsets_mas: [f64; 2],
        policy: Policy,
    ) -> Self {
        let cubic = |i| u8::from(matches!(i, Interpolation::Cubic));
        let ut = cubic(policy.ut1)
            | u8::from(policy.reject_node) << 1
            | u8::from(policy.reject_interval) << 2;
        Self([
            utc_s,
            tai_minus_utc_s,
            ut1_minus_tai_s,
            pole_arcsec[0],
            pole_arcsec[1],
            offsets_mas[0],
            offsets_mas[1],
            ut.into(),
            cubic(policy.polar_motion).into(),
            cubic(policy.celestial_pole).into(),
        ])
    }
}

/// Nonempty daily series ordered by both UTC and TAI.
pub struct Days<'a>(Records<'a, DailyRow>);
impl<'a> Days<'a> {
    pub fn new(rows: Records<'a, DailyRow>) -> Result<Self, InputError> {
        let mut utc = f64::NEG_INFINITY;
        let mut atomic = f64::NEG_INFINITY;
        for (i, row) in rows.iter().enumerate() {
            let u = row.0[0];
            let t = super::tai(&row.0);
            if !u.is_finite() {
                return Err(InputError::InvalidUtc(i));
            }
            if u <= utc {
                return Err(InputError::UtcOrder(i));
            }
            if !t.is_finite() {
                return Err(InputError::InvalidTai(i));
            }
            if t <= atomic {
                return Err(InputError::TaiOrder(i));
            }
            utc = u;
            atomic = t;
        }
        Self::from_prevalidated_days(rows).ok_or(InputError::EmptyDays)
    }
    /// Only for immutable records whose UTC and UTC + offset keys were
    /// both checked finite and strictly increasing on these exact values.
    pub fn from_prevalidated_days(rows: Records<'a, DailyRow>) -> Option<Self> {
        (!rows.is_empty()).then_some(Self(rows))
    }
    pub(super) fn utc_preceding(&self, t: f64) -> Option<usize> {
        let i = self.0.partition_point(|r| r.0[0] <= t).checked_sub(1)?;
        let start = self.0.get(i)?.0[0];
        let end = self.0.get(i + 1).map_or(t == start, |r| t < r.0[0]);
        (end && start <= t).then_some(i)
    }
    // Split seconds select the row even when the projection rounds up.
    pub(super) fn tai_preceding(&self, sec: i64) -> Option<usize> {
        self.0
            .partition_point(|r| super::tai(&r.0) <= sec as f64)
            .checked_sub(1)
    }
    pub(super) fn count(&self) -> usize {
        self.0.len()
    }
    pub(super) fn row(&self, i: usize) -> Result<[f64; 10], OrientationError> {
        let row = self.0.get(i).ok_or(OrientationError::DayCoverage)?.0;
        row.iter()
            .all(|x| x.is_finite())
            .then_some(row)
            .ok_or(OrientationError::InvalidDay(i))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn day(utc: f64, d: f64) -> DailyRow {
        DailyRow::new(utc, d, -d, [0.; 2], [0.; 2], Policy::default())
    }
    #[test]
    fn daily_checks_both_projected_keys() {
        assert!(Days::new(Records::new(&[])).is_err());
        for (utc, d) in [
            (1., -1.),
            (1., -2.),
            (1e308, 1e308),
            (0., 1.),
            (-1., 2.),
            (1., f64::NAN),
            (1., f64::INFINITY),
            (1., f64::NEG_INFINITY),
        ] {
            assert!(Days::new(Records::new(&[day(0., 0.), day(utc, d)])).is_err());
        }
        for bad in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
            for i in 0..3 {
                let mut rows = [day(0., 0.), day(1., 0.), day(2., 0.)];
                rows[i].0[0] = bad;
                assert!(Days::new(Records::new(&rows)).is_err());
                for flag in 7..10 {
                    rows[i] = day(i as f64, 0.);
                    rows[i].0[flag] = bad;
                    let days = Days::new(Records::new(&rows)).unwrap();
                    assert!(days.row(i).is_err());
                }
            }
        }
    }
    #[test]
    fn closed_span_and_adjacent_queries() {
        let keys = [800000000., 800000060., 800000120.];
        let data = keys.map(|t| day(t, 37.));
        let rows = Days::new(Records::new(&data)).unwrap();
        for (i, t) in keys.into_iter().enumerate() {
            assert_eq!(
                rows.utc_preceding(f64::from_bits(t.to_bits() - 1)),
                i.checked_sub(1)
            );
            assert_eq!(rows.utc_preceding(t), Some(i));
            assert_eq!(
                rows.utc_preceding(f64::from_bits(t.to_bits() + 1)),
                (i < 2).then_some(i)
            );
        }
        for t in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
            assert_eq!(rows.utc_preceding(t), None);
        }
    }
}
