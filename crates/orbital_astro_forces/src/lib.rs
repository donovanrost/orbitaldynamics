//! Ordered Earth-centred EME2000 dynamics. Construct once per arc from
//! prepared models and immutable geometric sources. No provider callbacks.
use orbital_astro_ephemeris::{self as eph, third_body::ThirdBody, Source, StagePlan, Tdb, V};
use orbital_astro_numerical::{self as ode, ordered, Dynamics, Gravity, Stage};
use orbital_astro_surface_forces::{
    drag::{DragError, ExponentialDrag},
    pressure::{CannonballPressure, PressureError},
};
use orbital_trajectory::ephemeris::{instant, Clock, Scale};
use std::cell::Cell;

/// Space reserved on the stack for one shared evaluation.
pub const MAX_SOURCES: usize = 16;

pub enum Model<'a> {
    Gravity(Gravity),
    Drag(ExponentialDrag),
    Bodies(ThirdBody<'a>),
    Pressure {
        law: CannonballPressure,
        sun: &'a Source,
    },
}

#[derive(Debug, PartialEq)]
pub enum Failure {
    Gravity(ode::GravityError),
    Drag(DragError),
    Ephemeris(eph::Error),
    Pressure(PressureError),
    Overflow,
}

impl core::fmt::Display for Failure {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Gravity(_) => f.write_str("gravity evaluation failed"),
            Self::Drag(_) => f.write_str("drag evaluation failed"),
            Self::Ephemeris(_) => f.write_str("ephemeris evaluation failed"),
            Self::Pressure(_) => f.write_str("radiation pressure evaluation failed"),
            Self::Overflow => f.write_str("force arithmetic overflow"),
        }
    }
}

impl core::error::Error for Failure {
    fn source(&self) -> Option<&(dyn core::error::Error + 'static)> {
        match self {
            Self::Gravity(cause) => Some(cause),
            Self::Drag(cause) => Some(cause),
            Self::Ephemeris(cause) => Some(cause),
            Self::Pressure(cause) => Some(cause),
            Self::Overflow => None,
        }
    }
}

pub struct Plan<'a> {
    models: Vec<Model<'a>>,
    positions: StagePlan<'a>,
    shared: bool,
    pressure: Option<(CannonballPressure, &'a Source)>,
}

impl<'a> Plan<'a> {
    /// Only timed models require J2000 TDB. Bind the absolute origin
    /// without rounding the individual solver stages through split time.
    pub fn new(models: Vec<Model<'a>>, clock: Clock, origin: f64) -> Result<Self, eph::Error> {
        if models.is_empty() {
            return Err(eph::Error::InvalidPlan);
        }
        let mut requests = Vec::new();
        let mut pressure = None;
        for model in &models {
            match model {
                Model::Bodies(b) => requests.extend(b.bodies().map(|b| b.source)),
                Model::Pressure { law, sun } => {
                    sun.sun()?;
                    if pressure.replace((*law, *sun)).is_some() {
                        return Err(eph::Error::InvalidPlan);
                    }
                    requests.push(*sun);
                }
                _ => {}
            }
        }
        if !requests.is_empty() && (clock != Clock::J2000(Scale::Tdb) || instant(origin).is_err()) {
            return Err(eph::Error::InvalidPlan);
        }
        let n = requests.len();
        let positions = StagePlan::new(requests)?;
        if positions.slots() > MAX_SOURCES {
            return Err(eph::Error::InvalidPlan);
        }
        let shared = models.len() > 1 && positions.slots() < n;
        Ok(Self {
            models,
            positions,
            shared,
            pressure,
        })
    }

    pub fn shared(&self) -> bool {
        self.shared
    }
    pub fn slots(&self) -> usize {
        self.positions.slots()
    }

    /// Resolve all indices once. The resulting dynamics borrow this plan.
    pub fn bind(&self, locate_contacts: bool) -> Result<Forces<'_>, eph::Error> {
        let mut forces = Vec::with_capacity(self.models.len());
        for model in &self.models {
            forces.push(match model {
                Model::Gravity(g) => Bound::Gravity(*g),
                Model::Drag(d) => Bound::Drag(*d),
                Model::Bodies(b) if self.shared => Bound::SharedBodies(b.bind(&self.positions)?),
                Model::Bodies(b) => Bound::Bodies(b),
                Model::Pressure { law, sun } if self.shared => {
                    Bound::SharedPressure(*law, self.positions.bind_sun(sun)?)
                }
                Model::Pressure { law, sun } => Bound::Pressure(*law, sun),
            });
        }
        Ok(Forces {
            forces,
            positions: self.shared.then_some(&self.positions),
            switch: if locate_contacts { self.pressure } else { None },
        })
    }
}

enum Bound<'a> {
    Gravity(Gravity),
    Drag(ExponentialDrag),
    Bodies(&'a ThirdBody<'a>),
    SharedBodies(eph::third_body::Bound<'a>),
    Pressure(CannonballPressure, &'a Source),
    SharedPressure(CannonballPressure, eph::BoundSun<'a>),
}

pub struct Forces<'a> {
    forces: Vec<Bound<'a>>,
    positions: Option<&'a StagePlan<'a>>,
    switch: Option<(CannonballPressure, &'a Source)>,
}

impl Bound<'_> {
    fn acceleration(&self, s: Stage, positions: Option<&eph::Stage<'_>>) -> Result<V, Failure> {
        let r = s.state.position_km;
        let at = Tdb(s.model_seconds);
        let shared = || positions.ok_or(Failure::Ephemeris(eph::Error::InvalidPlan));
        match self {
            Self::Gravity(g) => g.acceleration(s).map_err(Failure::Gravity),
            Self::Drag(d) => d
                .acceleration(r, s.state.velocity_km_s)
                .map_err(Failure::Drag),
            Self::Bodies(b) => b.acceleration(at, r).map_err(Failure::Ephemeris),
            Self::SharedBodies(b) => b.acceleration(shared()?, r).map_err(Failure::Ephemeris),
            Self::Pressure(law, sun) => law
                .acceleration(r, sun.position(at).map_err(Failure::Ephemeris)?)
                .map_err(Failure::Pressure),
            Self::SharedPressure(law, sun) => law
                .acceleration(r, sun.position(shared()?).map_err(Failure::Ephemeris)?)
                .map_err(Failure::Pressure),
        }
    }
}

impl Dynamics for Forces<'_> {
    type Error = Failure;
    fn acceleration(&self, stage: Stage) -> Result<V, Failure> {
        let mut scratch = [[0.; 3]; MAX_SOURCES];
        // Transfer the unique borrow to the single setup invocation.
        let storage = Cell::new(Some(scratch.as_mut_slice()));
        let setup = |s: Stage| {
            let plan = self
                .positions
                .ok_or(Failure::Ephemeris(eph::Error::InvalidPlan))?;
            let buf = storage
                .take()
                .ok_or(Failure::Ephemeris(eph::Error::InvalidPlan))?;
            plan.evaluate(Tdb(s.model_seconds), buf)
                .map_err(Failure::Ephemeris)
        };
        ordered(
            stage,
            if self.positions.is_some() {
                Some(&setup)
            } else {
                None
            },
            &self.forces,
            |f, s, p| f.acceleration(s, p),
        )
        .map_err(|e| match e {
            ode::Error::Force(reason) => reason,
            _ => Failure::Overflow,
        })
    }

    fn switching_margins(&self, s: Stage) -> Result<Option<V>, Failure> {
        let Some((law, sun)) = self.switch else {
            return Ok(None);
        };
        let v = sun
            .position(Tdb(s.model_seconds))
            .map_err(Failure::Ephemeris)?;
        law.switching_margins(s.state.position_km, v)
            .map(Some)
            .map_err(Failure::Pressure)
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Failure>();
};
