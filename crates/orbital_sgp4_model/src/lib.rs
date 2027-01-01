//! Host SGP4/SDP4 propagation of Earth-centered TLE or OMM mean elements.
//! Returns TEME of date `[x, y, z, vx, vy, vz]` in km and km/s. The caller
//! supplies time and handles frame changes and Earth orientation.
//!
//! [Vallado et al.](https://celestrak.org/publications/AIAA/2006-6753/)
//! verification uses WGS-72 and improved mode. The
//! [CelesTrak FAQ](https://celestrak.org/publications/AIAA/2006-6753/faq.php)
//! recommends WGS-72 and AFSPC for compatibility with operational elements.
//! This host implementation makes no embedded or flight suitability claim.

// Keep the translated equations, constants and branching in reference order.
#[allow(
    clippy::approx_constant,
    clippy::assign_op_pattern,
    clippy::excessive_precision,
    clippy::manual_range_contains,
    clippy::needless_late_init,
    clippy::too_many_arguments
)]
mod vallado;
use core::fmt;
use vallado::ElsetRec;

/// Gravity constants used during preparation and propagation.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Gravity {
    Wgs72Old,
    Wgs72,
    Wgs84,
}

/// AFSPC changes node wrapping for low-inclination deep-space orbits.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mode {
    Improved,
    Afspc,
}

/// Vallado mean elements. Supply eccentricity in `[0, 1)`, positive mean motion,
/// inclination in `[0, π]` and other angles in `[0, 2π]`. The TLE mean motion
/// derivatives are unused. Validate physical ranges before calling the model.
#[derive(Debug, Clone, Copy)]
pub struct Elements {
    /// UTC days since 1949-12-31 00:00. Add Julian day and fraction before
    /// subtracting 2433281.5. Sidereal time uses UTC as a proxy for UT1.
    pub epoch_days: f64,
    /// Drag coefficient in inverse Earth radii.
    pub bstar: f64,
    pub eccentricity: f64,
    pub argument_of_perigee_rad: f64,
    pub inclination_rad: f64,
    pub mean_anomaly_rad: f64,
    /// Kozai mean motion in radians per minute.
    pub mean_motion_rad_per_min: f64,
    /// Right ascension of the ascending node.
    pub raan_rad: f64,
}

/// Preparation failures, distinct from the status of a sample at epoch.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InitError {
    NonFiniteInput,
    NonFiniteModel,
}

impl fmt::Display for InitError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Self::NonFiniteInput => "non-finite SGP4 input",
            Self::NonFiniteModel => "non-finite recovered mean motion or sidereal angle",
        })
    }
}

impl std::error::Error for InitError {}

/// Failure at the requested offset. Code 5 is reserved by Vallado.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Error {
    /// Vallado 1.
    MeanEccentricity,
    /// Vallado 2.
    MeanMotion,
    /// Vallado 3.
    PerturbedEccentricity,
    /// Vallado 4.
    SemilatusRectum,
    /// Vallado 6.
    Decayed,
    /// A position or velocity component was non-finite.
    NonFinite,
    /// Non-finite offset or beyond ±2,000,000 minutes.
    OutOfRange,
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Self::MeanEccentricity => "invalid mean eccentricity (Vallado 1)",
            Self::MeanMotion => "nonpositive mean motion (Vallado 2)",
            Self::PerturbedEccentricity => "invalid perturbed eccentricity (Vallado 3)",
            Self::SemilatusRectum => "negative semilatus rectum (Vallado 4)",
            Self::Decayed => "orbit has decayed (Vallado 6)",
            Self::NonFinite => "non-finite TEME state",
            Self::OutOfRange => "offset must be within ±2,000,000 minutes",
        })
    }
}

impl std::error::Error for Error {}

/// Initialization diagnostics in Vallado conventions.
#[derive(Debug, Clone, Copy)]
pub struct Diagnostics {
    /// Recovered mean motion, rad/min.
    pub no_unkozai: f64,
    /// Greenwich sidereal angle at epoch, radians.
    pub gsto: f64,
    pub deep_space: bool,
    /// 0 for none, 1 for synchronous, 2 for half-day resonance.
    pub resonance: i32,
    pub simplified: bool,
}

/// Immutable coefficients shared by independent callers.
pub struct Model {
    record: ElsetRec,
    epoch_status: Option<Error>,
}

impl fmt::Debug for Model {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Model")
            .field("diagnostics", &self.diagnostics())
            .field("epoch_status", &self.epoch_status)
            .finish_non_exhaustive()
    }
}

impl Model {
    /// Checks input finiteness and the recovered motion and sidereal angle.
    /// A Vallado error at zero minutes remains available via [Self::epoch_status].
    #[inline]
    pub fn new(e: &Elements, gravity: Gravity, mode: Mode) -> Result<Self, InitError> {
        let Elements {
            epoch_days,
            bstar,
            eccentricity,
            argument_of_perigee_rad,
            inclination_rad,
            mean_anomaly_rad,
            mean_motion_rad_per_min,
            raan_rad,
        } = *e;
        if ![
            epoch_days,
            bstar,
            eccentricity,
            argument_of_perigee_rad,
            inclination_rad,
            mean_anomaly_rad,
            mean_motion_rad_per_min,
            raan_rad,
        ]
        .iter()
        .all(|x| x.is_finite())
        {
            return Err(InitError::NonFiniteInput);
        }
        let mut record = ElsetRec::default();
        let mode = match mode {
            Mode::Afspc => b'a',
            Mode::Improved => b'i',
        };
        let status = vallado::sgp4init(
            gravity,
            mode,
            epoch_days,
            bstar,
            eccentricity,
            argument_of_perigee_rad,
            inclination_rad,
            mean_anomaly_rad,
            mean_motion_rad_per_min,
            raan_rad,
            &mut record,
        );
        if !record.no_unkozai.is_finite() || !record.gsto.is_finite() {
            return Err(InitError::NonFiniteModel);
        }
        Ok(Self {
            record,
            epoch_status: status,
        })
    }

    /// Vallado error from the initialization sample. Later samples may succeed.
    pub fn epoch_status(&self) -> Option<Error> {
        self.epoch_status
    }

    #[inline]
    pub fn diagnostics(&self) -> Diagnostics {
        let r = &self.record;
        Diagnostics {
            no_unkozai: r.no_unkozai,
            gsto: r.gsto,
            deep_space: r.method == b'd',
            resonance: r.irez,
            simplified: r.isimp != 0,
        }
    }

    /// Evaluate TEME position and velocity at UTC minutes from epoch (86,400 s/day).
    /// The inclusive ±2,000,000 minute limit bounds work, not prediction accuracy.
    pub fn propagate(&self, minutes: f64) -> Result<[f64; 6], Error> {
        self.cursor().propagate(minutes)
    }

    /// Start an independent series of queries at epoch.
    #[inline]
    pub fn cursor(&self) -> Cursor<'_> {
        Cursor {
            record: &self.record,
            state: Resonance {
                atime: self.record.atime,
                xli: self.record.xli,
                xni: self.record.xni,
            },
        }
    }
}

#[derive(Default)]
struct Resonance {
    atime: f64,
    xli: f64,
    xni: f64,
}

fn restart(t: f64, atime: f64) -> bool {
    atime == 0.0 || t * atime <= 0.0 || t.abs() < atime.abs()
}

fn valid(t: f64) -> bool {
    t.abs() <= 2_000_000.0
}

/// Reuses only complete 720-minute integration steps. A reversal across epoch
/// or a query closer than the cached step restarts the recurrence. Reordered
/// and repeated queries yield the same results as [Model::propagate].
pub struct Cursor<'a> {
    record: &'a ElsetRec,
    state: Resonance,
}

impl Cursor<'_> {
    /// Full resonance steps needed for the next query, zero for invalid offsets.
    #[inline]
    pub fn resonance_steps(&self, minutes: f64) -> usize {
        if self.record.irez == 0 || !valid(minutes) {
            return 0;
        }
        let start = if restart(minutes, self.state.atime) {
            0.0
        } else {
            self.state.atime
        };
        ((minutes - start).abs() / 720.0) as usize
    }

    /// Same units, limits and errors as [Model::propagate].
    #[inline]
    pub fn propagate(&mut self, minutes: f64) -> Result<[f64; 6], Error> {
        if !valid(minutes) {
            return Err(Error::OutOfRange);
        }
        let (mut r, mut v) = ([0.0; 3], [0.0; 3]);
        vallado::sgp4(self.record, &mut self.state, minutes, &mut r, &mut v)?;
        let state = [r[0], r[1], r[2], v[0], v[1], v[2]];
        if state.iter().all(|x| x.is_finite()) {
            Ok(state)
        } else {
            Err(Error::NonFinite)
        }
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<InitError>();
    check::<Error>();
};
