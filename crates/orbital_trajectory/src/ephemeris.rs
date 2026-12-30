//! Geocentric orbit clocks. These operations use coordinate seconds, including
//! 86400 labels per UTC day. They do not convert scales or compute SI elapsed time.
pub use orbital_orientation::{Instant, Scale};

const FS: i64 = 1_000_000_000_000_000;
const ZERO: Instant = Instant { sec: 0, fs: 0 };

/// The split coordinate range supported by the orbit interpolators.
#[inline]
pub fn valid_label(a: Instant) -> bool {
    a.sec.unsigned_abs() <= 1 << 52 && (0..FS).contains(&a.fs)
}

/// Shift a split label, rounding only the fractional offset to femtoseconds.
#[inline]
pub fn shifted(a: Instant, t: f64) -> Option<Instant> {
    if !valid_label(a) || !t.is_finite() || t.abs() > (1_u64 << 54) as f64 {
        return None;
    }
    let fs = a.fs + (t.fract() * FS as f64).round() as i64;
    let result = Instant {
        sec: a.sec + t.trunc() as i64 + fs.div_euclid(FS),
        fs: fs.rem_euclid(FS),
    };
    valid_label(result).then_some(result)
}

/// Recover a split coordinate label from native seconds.
#[inline]
pub fn instant(t: f64) -> Option<Instant> {
    shifted(ZERO, t)
}

/// Signed b − a, borrowing before projection (also for negative offsets).
#[inline]
pub fn gap(a: Instant, b: Instant) -> Option<f64> {
    if !valid_label(a) || !valid_label(b) {
        return None;
    }
    let s = b.sec - a.sec;
    let f = b.fs - a.fs;
    Some(if s > 0 && f < 0 {
        (s - 1) as f64 + (f + FS) as f64 / FS as f64
    } else if s < 0 && f > 0 {
        (s + 1) as f64 + (f - FS) as f64 / FS as f64
    } else {
        s as f64 + f as f64 / FS as f64
    })
}
