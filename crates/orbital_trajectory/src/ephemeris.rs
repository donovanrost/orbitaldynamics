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

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TimeError {
    InvalidLabel,
    NonfiniteOffset,
    OutOfRange,
}

impl core::fmt::Display for TimeError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidLabel => f.write_str("invalid time label"),
            Self::NonfiniteOffset => f.write_str("non-finite time offset"),
            Self::OutOfRange => f.write_str("time out of range"),
        }
    }
}

impl core::error::Error for TimeError {}

/// Shift a split label, rounding only the fractional offset to femtoseconds.
#[inline]
pub fn shifted(a: Instant, t: f64) -> Result<Instant, TimeError> {
    if !valid_label(a) {
        return Err(TimeError::InvalidLabel);
    }
    if !t.is_finite() {
        return Err(TimeError::NonfiniteOffset);
    }
    if t.abs() > (1_u64 << 54) as f64 {
        return Err(TimeError::OutOfRange);
    }
    let fs = a.fs + (t.fract() * FS as f64).round() as i64;
    let result = Instant {
        sec: a.sec + t.trunc() as i64 + fs.div_euclid(FS),
        fs: fs.rem_euclid(FS),
    };
    valid_label(result)
        .then_some(result)
        .ok_or(TimeError::OutOfRange)
}

/// Recover a split coordinate label from native seconds.
#[inline]
pub fn instant(t: f64) -> Result<Instant, TimeError> {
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

/// Geocentric axes. Naming a frame does not perform a transformation.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[non_exhaustive]
pub enum Frame {
    Eme2000,
    Gcrf,
    Teme,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Clock {
    /// Noon on 2000-01-01 in the given scale.
    J2000(Scale),
    /// A dated zero in the given scale.
    Relative { zero: Instant, scale: Scale },
    /// Undated coordinates, usable with matching synthetic rotation only.
    Local,
}

/// Native seconds are always in the provider's clock. Split inputs also retain
/// their original label and clock, even when two labels project to one float.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Epoch {
    coordinate_s: f64,
    split: Option<(Clock, Instant)>,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Span {
    pub start: Epoch,
    pub end: Epoch,
    pub include_start: bool,
    pub include_end: bool,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Domain {
    pub frame: Frame,
    pub clock: Clock,
    pub span: Span,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Position {
    pub epoch: Epoch,
    pub position_km: [f64; 3],
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct State {
    pub position: Position,
    pub velocity_km_s: [f64; 3],
}

#[derive(Debug, Clone, Copy, PartialEq)]
#[non_exhaustive]
pub enum OrbitError {
    InvalidQuery,
    Mismatch,
    OutsideSpan(Epoch),
    Gap(Epoch),
    InvalidData(Epoch),
    Stencil(Epoch),
    Resolution(Epoch),
    /// Provider status at the requested epoch. SGP4 uses Vallado codes
    /// 1–4 and 6, 254 for nonfinite output and 255 for an invalid offset.
    Propagation(Epoch, u8),
    /// Earth orientation failed while transforming an orbit sample.
    Frame(Epoch, orbital_orientation::OrientationError),
    NumericalRange(Epoch),
}

impl core::fmt::Display for OrbitError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidQuery => f.write_str("invalid orbit query"),
            Self::Mismatch => f.write_str("incompatible orbit query"),
            Self::OutsideSpan(epoch) => {
                write!(f, "outside orbit span at {} s", epoch.coordinate_s())
            }
            Self::Gap(epoch) => write!(f, "gap in orbit data at {} s", epoch.coordinate_s()),
            Self::InvalidData(epoch) => {
                write!(f, "invalid orbit data at {} s", epoch.coordinate_s())
            }
            Self::Stencil(epoch) => {
                write!(f, "invalid orbit stencil at {} s", epoch.coordinate_s())
            }
            Self::Resolution(epoch) => write!(
                f,
                "insufficient orbit resolution at {} s",
                epoch.coordinate_s()
            ),
            Self::Propagation(epoch, code) => write!(
                f,
                "propagation failed with status {code} at {} s",
                epoch.coordinate_s()
            ),
            Self::Frame(epoch, _) => write!(
                f,
                "orbit frame transformation failed at {} s",
                epoch.coordinate_s()
            ),
            Self::NumericalRange(epoch) => write!(
                f,
                "orbit arithmetic out of range at {} s",
                epoch.coordinate_s()
            ),
        }
    }
}

impl core::error::Error for OrbitError {
    fn source(&self) -> Option<&(dyn core::error::Error + 'static)> {
        match self {
            Self::Frame(_, cause) => Some(cause),
            Self::InvalidQuery
            | Self::Mismatch
            | Self::OutsideSpan(..)
            | Self::Gap(..)
            | Self::InvalidData(..)
            | Self::Stencil(..)
            | Self::Resolution(..)
            | Self::Propagation(..)
            | Self::NumericalRange(..) => None,
        }
    }
}

/// Bind the consumer's frame and clock once before projecting queries.
/// The span describes nominal bounds. It can have holes, and the provider's
/// own arithmetic determines admission at rounded endpoints.
pub trait Ephemeris {
    fn domain(&self) -> Domain;
    fn position_at(&self, at: Epoch) -> Result<Position, OrbitError>;
}

/// Both paths must return the same position bits and effective epoch on success.
pub trait StateEphemeris: Ephemeris {
    fn state_at(&self, at: Epoch) -> Result<State, OrbitError>;
}

impl Domain {
    pub fn bind(&self, frame: Frame, clock: Clock) -> Result<(), OrbitError> {
        if self.frame == frame && self.clock == clock {
            Ok(())
        } else {
            Err(OrbitError::Mismatch)
        }
    }
}

impl Clock {
    fn zero(self) -> Instant {
        match self {
            Self::Relative { zero, .. } => zero,
            _ => ZERO,
        }
    }

    /// A Local split is a coordinate label only. No scale conversion is implied.
    #[inline]
    pub fn split(self, label: Instant) -> Result<Epoch, OrbitError> {
        let coordinate_s = gap(self.zero(), label).ok_or(OrbitError::InvalidQuery)?;
        Ok(Epoch {
            coordinate_s,
            split: Some((self, label)),
        })
    }
}

impl Epoch {
    #[inline]
    pub fn native(coordinate_s: f64) -> Result<Self, OrbitError> {
        if coordinate_s.is_finite() {
            Ok(Self {
                coordinate_s,
                split: None,
            })
        } else {
            Err(OrbitError::InvalidQuery)
        }
    }

    /// Retain the supplied coordinate, including sub-femtosecond floats.
    #[inline]
    pub fn coordinate_s(self) -> f64 {
        self.coordinate_s
    }

    /// Check provenance without rounding the original split (for split providers).
    #[inline]
    pub fn original(self, clock: Clock) -> Result<Option<Instant>, OrbitError> {
        match self.split {
            Some((c, _)) if c != clock => Err(OrbitError::Mismatch),
            Some((_, label)) => Ok(Some(label)),
            None => Ok(None),
        }
    }

    /// A physical instant requires a dated clock.
    pub fn dated(self, clock: Clock) -> Result<Instant, OrbitError> {
        if clock == Clock::Local {
            return Err(OrbitError::Mismatch);
        }
        match self.original(clock)? {
            Some(label) => Ok(label),
            None => {
                shifted(clock.zero(), self.coordinate_s).map_err(|_| OrbitError::Resolution(self))
            }
        }
    }

    /// For a binary64 interpolator, refuse to date a result with a split that
    /// the polynomial coordinate cannot recover. Exact split knots may instead
    /// be matched against their stored label before calling this method.
    #[inline]
    pub fn projected(self, clock: Clock) -> Result<f64, OrbitError> {
        if let Some(label) = self.original(clock)? {
            if shifted(clock.zero(), self.coordinate_s) != Ok(label) {
                return Err(OrbitError::Resolution(self));
            }
        }
        Ok(self.coordinate_s)
    }
}

#[test]
fn frame_failure_retains_epoch_and_orientation_error() {
    use core::error::Error as _;
    use orbital_orientation::OrientationError;
    let error = OrbitError::Frame(
        Epoch::native(-1.25).unwrap(),
        OrientationError::MissingRate(4),
    );
    assert_eq!(
        error.to_string(),
        "orbit frame transformation failed at -1.25 s"
    );
    let cause = error.source().unwrap();
    assert_eq!(
        cause.downcast_ref::<OrientationError>(),
        Some(&OrientationError::MissingRate(4))
    );
    assert_eq!(cause.to_string(), "missing rate at row 4");
    assert!(cause.source().is_none());
}
