//! Host-only study. The caller supplies a resolved TAI epoch and a context revision.
mod gravity;
use frame_study::{At, Frame, Key, PointKm, Stamp, State, V, VelocityKmPerS};
use gravity::{Jet, MuKm3PerS2 as Parameter, PositionKm};
use orbital_astro_numerical::{Cartesian, Dynamics, Stage};
use orbital_trajectory::ephemeris::{Clock, Instant, OrbitError, Scale, valid_label};

const FS: i128 = 1_000_000_000_000_000;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Earth(pub u32);
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Gcrf;
pub type Space = Frame<Earth, Gcrf>;
pub type Sample = At<Space, State>;

#[derive(Clone, Copy, Debug)]
pub struct MuKm3PerS2(pub f64); // km³/s²
#[derive(Clone, Copy, Debug)]
pub struct Tai(Instant);
#[derive(Clone, Copy, Debug)]
pub struct Span(i128);

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum ForceError {
    Origin,
    Range,
}
#[derive(Debug, PartialEq)]
pub enum Error {
    Parameter,
    Label,
    Duration,
    Precision,
    Mismatch(frame_study::Error),
    State,
    Force(ForceError),
    Solver(orbital_astro_numerical::Error<ForceError>),
}

impl Tai {
    pub fn new(sec: i64, fs: i64) -> Result<Self, Error> {
        let label = Instant { sec, fs };
        valid_label(label)
            .then_some(Self(label))
            .ok_or(Error::Label)
    }
    fn ticks(self) -> i128 {
        self.0.sec as i128 * FS + self.0.fs as i128
    }
    fn advance(self, span: Span) -> Result<(Self, f64), Error> {
        if span.0 < 0 {
            return Err(Error::Duration);
        }
        let t = self.ticks().checked_add(span.0).ok_or(Error::Label)?;
        let end = Self::new(
            t.div_euclid(FS).try_into().map_err(|_| Error::Label)?,
            t.rem_euclid(FS) as i64,
        )?;
        let clock = Clock::Relative {
            zero: self.0,
            scale: Scale::Tai,
        };
        let seconds = clock
            .split(end.0)
            .and_then(|e| e.projected(clock))
            .map_err(|e| match e {
                OrbitError::Resolution(_) => Error::Precision,
                _ => Error::Label,
            })?;
        Ok((end, seconds))
    }
}
impl Span {
    pub fn seconds(s: i64) -> Self {
        Self(s as i128 * FS)
    }
    pub fn femtoseconds(fs: i128) -> Self {
        Self(fs)
    }
}

#[derive(Clone, Copy, Debug)]
pub struct PointMass(MuKm3PerS2);
impl Dynamics for PointMass {
    type Error = ForceError;
    fn acceleration(&self, stage: Stage) -> Result<[f64; 3], ForceError> {
        let r = stage.state.position_km;
        if r == [0.; 3] {
            return Err(ForceError::Origin);
        }
        let PointMass(MuKm3PerS2(mu)) = *self;
        gravity::acceleration(PositionKm(r), Parameter(mu))
            .map(|a| a.0)
            .ok_or(ForceError::Range)
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Context {
    frame: Space,
    epoch: Tai,
    revision: u64,
    model: PointMass,
}
#[derive(Clone, Copy, Debug)]
pub struct Orbit {
    context: Context,
    state: State,
}

impl Context {
    pub fn new(earth: Earth, revision: u64, epoch: Tai, mu: MuKm3PerS2) -> Result<Self, Error> {
        if !(mu.0.is_finite() && mu.0 > 0.) {
            return Err(Error::Parameter);
        }
        Ok(Self {
            frame: Frame(earth, Gcrf),
            epoch,
            revision,
            model: PointMass(mu),
        })
    }
    fn tag<T>(self, value: T) -> At<Space, T> {
        At {
            frame: self.frame,
            stamp: Stamp {
                tai_fs: self.epoch.ticks(),
                context: self.revision,
            },
            value,
        }
    }
    /// For an independently supplied row, compare metadata before using its components.
    pub fn bind(self, row: Sample) -> Result<Orbit, Error> {
        self.frame.matches(row.frame).map_err(Error::Mismatch)?;
        if row.stamp.tai_fs != self.epoch.ticks() {
            return Err(Error::Mismatch(frame_study::Error::Epoch));
        }
        if row.stamp.context != self.revision {
            return Err(Error::Mismatch(frame_study::Error::Context));
        }
        self.orbit(row.value)
    }
    /// Explicitly declare fresh coordinates in this context.
    pub fn orbit(self, state: State) -> Result<Orbit, Error> {
        let orbit = Orbit {
            context: self,
            state,
        };
        let state = orbit.cartesian();
        if !state
            .velocity_km_s
            .into_iter()
            .chain(state.position_km)
            .all(f64::is_finite)
        {
            return Err(Error::State);
        }
        self.model
            .acceleration(Stage {
                state,
                model_seconds: 0.,
            })
            .map_err(Error::Force)?;
        Ok(orbit)
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Partials {
    pub acceleration_km_s2: [f64; 3],
    pub jacobian_s2_inv: [[f64; 3]; 3],
    /// d²a((1+u)r)/du² at u=0 for dimensionless u.
    pub radial_second_km_s2: [f64; 3],
}

impl Orbit {
    pub fn sample(self) -> Sample {
        self.context.tag(self.state)
    }
    pub fn cartesian(self) -> Cartesian {
        Cartesian {
            position_km: self.state.position_km().0,
            velocity_km_s: self.state.velocity_km_s().0,
        }
    }
    pub fn model(self) -> PointMass {
        self.context.model
    }
    pub fn plan(self, span: Span) -> Result<Plan, Error> {
        let (epoch, seconds) = self.context.epoch.advance(span)?;
        Ok(Plan {
            end: Context {
                epoch,
                ..self.context
            },
            seconds,
        })
    }
    pub fn partials(self) -> Result<At<Space, Partials>, Error> {
        let r = self.state.position_km().0;
        let PointMass(MuKm3PerS2(mu)) = self.model();
        let evaluate = |direction: [f64; 3]| {
            let seed = std::array::from_fn(|i| Jet(r[i], direction[i], 0.));
            gravity::gravity(PositionKm(seed), Parameter(Jet(mu, 0., 0.)))
                .map(|a| a.0)
                .ok_or(Error::Force(ForceError::Range))
        };
        let radial = evaluate(r)?;
        let mut jacobian = [[0.; 3]; 3];
        for j in 0..3 {
            let mut basis = [0.; 3];
            basis[j] = 1.;
            for (row, jet) in jacobian.iter_mut().zip(evaluate(basis)?) {
                row[j] = jet.1;
            }
        }
        Ok(self.context.tag(Partials {
            acceleration_km_s2: radial.map(|x| x.0),
            jacobian_s2_inv: jacobian,
            radial_second_km_s2: radial.map(|x| x.2),
        }))
    }
}

pub struct Plan {
    end: Context,
    seconds: f64,
}
impl Plan {
    pub fn seconds(&self) -> f64 {
        self.seconds
    }
    /// Direct solver callers are responsible for supplying the result at this stop.
    pub fn finish(self, state: Cartesian) -> Result<Orbit, Error> {
        self.end.orbit(State(
            PointKm(V(state.position_km)),
            VelocityKmPerS(V(state.velocity_km_s)),
        ))
    }
}
