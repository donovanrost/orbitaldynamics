//! Stateless SGP4 queries on a closed split UTC interval. UTC labels count
//! calendar seconds (86400 per day), not SI time across a leap transition.
use orbital_orientation::{rotate, Earth, Epoch as EarthEpoch};
use orbital_sgp4_model::{Elements, Error, Model};
pub use orbital_sgp4_model::{Gravity, Mode};
use orbital_trajectory::ephemeris::*;
use std::f64::consts::{PI, TAU};

const CLOCK: Clock = Clock::J2000(Scale::Utc);
const LIMIT: i64 = 120_000_000;

/// Vallado mean elements. The separate UTC label supplies both time paths.
#[derive(Clone, Copy, Debug)]
pub struct MeanElements {
    /// Inverse Earth radii.
    pub bstar: f64,
    pub eccentricity: f64,
    pub argument_of_perigee_rad: f64,
    pub inclination_rad: f64,
    pub mean_anomaly_rad: f64,
    pub mean_motion_rad_per_min: f64,
    pub raan_rad: f64,
}

fn days(epoch: Instant) -> f64 {
    // Match ground initialization: round the Julian date before changing origin.
    let utc = epoch.project();
    let whole = (utc / 86400.).floor();
    let fraction = (utc - whole * 86400.) / 86400.;
    2451545. + whole + fraction - 2433281.5
}
fn key(t: Instant) -> (i64, i64) {
    (t.sec, t.fs)
}

fn code(error: Error) -> u8 {
    match error {
        Error::MeanEccentricity => 1,
        Error::MeanMotion => 2,
        Error::PerturbedEccentricity => 3,
        Error::SemilatusRectum => 4,
        Error::Decayed => 6,
        Error::NonFinite => 254,
        Error::OutOfRange => 255,
    }
}

pub struct Sgp4 {
    model: Model,
    epoch: Instant,
    bounds: [Instant; 2],
}
impl Sgp4 {
    /// Declare the UTC span explicitly, at most two million calendar minutes
    /// either side of epoch. Decay and other propagation errors can occur inside it.
    /// Invalid elements or bounds and nonfinite recovered model parameters
    /// return `OrbitError::InvalidQuery`.
    pub fn new(
        mean: MeanElements,
        epoch: Instant,
        gravity: Gravity,
        mode: Mode,
        bounds: [Instant; 2],
    ) -> Result<Self, OrbitError> {
        let [start, end] = bounds;
        if !valid_label(epoch)
            || !valid_label(start)
            || !valid_label(end)
            || key(start) > key(end)
            || key(start) < (epoch.sec - LIMIT, epoch.fs)
            || key(end) > (epoch.sec + LIMIT, epoch.fs)
            || !(0.0..1.).contains(&mean.eccentricity)
            || mean.mean_motion_rad_per_min <= 0.
            || !(0.0..=PI).contains(&mean.inclination_rad)
            || [
                mean.argument_of_perigee_rad,
                mean.mean_anomaly_rad,
                mean.raan_rad,
            ]
            .iter()
            .any(|x| !(0.0..=TAU).contains(x))
        {
            return Err(OrbitError::InvalidQuery);
        }
        let elements = Elements {
            epoch_days: days(epoch),
            bstar: mean.bstar,
            eccentricity: mean.eccentricity,
            argument_of_perigee_rad: mean.argument_of_perigee_rad,
            inclination_rad: mean.inclination_rad,
            mean_anomaly_rad: mean.mean_anomaly_rad,
            mean_motion_rad_per_min: mean.mean_motion_rad_per_min,
            raan_rad: mean.raan_rad,
        };
        let model = Model::new(&elements, gravity, mode).map_err(|_| OrbitError::InvalidQuery)?;
        Ok(Self {
            model,
            epoch,
            bounds,
        })
    }
    /// A failure at initialization time need not affect other samples.
    pub fn epoch_status(&self) -> Option<Error> {
        self.model.epoch_status()
    }

    /// Bind the same Earth publication used for station geometry. Frame
    /// coverage is checked at each query, including refinement trials.
    pub fn gcrf<'a>(&'a self, earth: &'a Earth<'a>) -> Gcrf<'a> {
        Gcrf { orbit: self, earth }
    }

    fn sample(&self, at: Epoch) -> Result<(Instant, [f64; 6]), OrbitError> {
        let label = at.dated(CLOCK)?;
        if key(label) < key(self.bounds[0]) || key(label) > key(self.bounds[1]) {
            return Err(OrbitError::OutsideSpan(at));
        }
        let minutes = gap(self.epoch, label).ok_or(OrbitError::Resolution(at))? / 60.;
        let state = self
            .model
            .propagate(minutes)
            .map_err(|e| OrbitError::Propagation(at, code(e)))?;
        Ok((label, state))
    }
}
impl Ephemeris for Sgp4 {
    fn domain(&self) -> Domain {
        let [start, end] = self
            .bounds
            .map(|t| CLOCK.split(t).expect("validated UTC bound"));
        Domain {
            frame: Frame::Teme,
            clock: CLOCK,
            span: Span {
                start,
                end,
                include_start: true,
                include_end: true,
            },
        }
    }
    fn position_at(&self, at: Epoch) -> Result<Position, OrbitError> {
        Ok(self.state_at(at)?.position)
    }
}
impl StateEphemeris for Sgp4 {
    fn state_at(&self, at: Epoch) -> Result<State, OrbitError> {
        let (t, [x, y, z, u, v, w]) = self.sample(at)?;
        Ok(State {
            position: Position {
                epoch: CLOCK.split(t)?,
                position_km: [x, y, z],
            },
            velocity_km_s: [u, v, w],
        })
    }
}

/// GCRF of a TEME orbit, with both legs evaluated at the effective UTC sample.
pub struct Gcrf<'a> {
    orbit: &'a Sgp4,
    earth: &'a Earth<'a>,
}
impl Ephemeris for Gcrf<'_> {
    fn domain(&self) -> Domain {
        Domain {
            frame: Frame::Gcrf,
            ..self.orbit.domain()
        }
    }
    fn position_at(&self, at: Epoch) -> Result<Position, OrbitError> {
        let (label, [x, y, z, ..]) = self.orbit.sample(at)?;
        let matrix = self
            .earth
            .teme_to_gcrf_matrix(EarthEpoch {
                label,
                scale: Scale::Utc,
            })
            .map_err(|e| OrbitError::Frame(at, e))?;
        let position_km = rotate(matrix, [x, y, z]);
        if !position_km.iter().all(|x| x.is_finite()) {
            return Err(OrbitError::NumericalRange(at));
        }
        Ok(Position {
            epoch: CLOCK.split(label)?,
            position_km,
        })
    }
}
impl StateEphemeris for Gcrf<'_> {
    fn state_at(&self, at: Epoch) -> Result<State, OrbitError> {
        let (label, [x, y, z, u, v, w]) = self.orbit.sample(at)?;
        let transform = self
            .earth
            .teme_to_gcrf(EarthEpoch {
                label,
                scale: Scale::Utc,
            })
            .map_err(|e| OrbitError::Frame(at, e))?;
        let (position_km, velocity_km_s) = transform.apply([x, y, z], [u, v, w]);
        if !position_km
            .iter()
            .chain(&velocity_km_s)
            .all(|x| x.is_finite())
        {
            return Err(OrbitError::NumericalRange(at));
        }
        Ok(State {
            position: Position {
                epoch: CLOCK.split(label)?,
                position_km,
            },
            velocity_km_s,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ground_initialization_and_calendar_offsets() {
        // Sgp4.init for verification blocks 0, 1 and 3. The Julian date
        // addition rounds differently from adding a single origin offset.
        for (sec, fs, expected) in [
            (15403819, 733568000000000, 18441.78495062003_f64),
            (128857885, 308576000000000, 19754.910709590185),
            (204494298, 143616000000000, 20630.332154440228),
        ] {
            assert_eq!(days(Instant { sec, fs }).to_bits(), expected.to_bits());
        }
        // Negative UTC epoch. Compare the adapter's integral branch and
        // the two borrow directions independently of gap().
        let epoch = Instant {
            sec: -2,
            fs: 750_000_000_000_000,
        };
        assert_eq!(days(epoch), 2451544. + (86400. - 1.25) / 86400. - 2433281.5);
        for (sec, fs, dt) in [
            (-1, 0, 0.25_f64),
            (-3, 875_000_000_000_000, -0.875),
            (58, epoch.fs, 60.),
        ] {
            let t = Instant { sec, fs };
            assert_eq!(
                (gap(epoch, t).unwrap() / 60.).to_bits(),
                (dt / 60.).to_bits()
            );
        }
    }
}
