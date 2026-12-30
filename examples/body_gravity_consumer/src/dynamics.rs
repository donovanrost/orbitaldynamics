//! Composition at supplied stages only. No time conversion or integration.
use orbital_astro_ephemeris::{
    Error, StagePlan, Tdb, V,
    third_body::{Bound, ThirdBody},
};
use orbital_astro_numerical::{self as numerical, Dynamics, Gravity, Stage, ordered};
use orbital_trajectory::ephemeris::{Clock, Scale};
use std::cell::Cell;

pub struct ArcForces<'a> {
    model: &'a ThirdBody<'a>,
    shared: Option<(&'a StagePlan<'a>, Bound<'a>)>,
}

impl<'a> ArcForces<'a> {
    pub fn bind(
        clock: Clock,
        model: &'a ThirdBody<'a>,
        plan: Option<&'a StagePlan<'a>>,
    ) -> Result<Self, Error> {
        if clock != Clock::J2000(Scale::Tdb) {
            return Err(Error::InvalidPlan);
        }
        let shared = plan
            .map(|p| model.bind(p).map(|bound| (p, bound)))
            .transpose()?;
        Ok(Self { model, shared })
    }
}

#[derive(Debug, PartialEq)]
pub enum Failure {
    Earth(numerical::GravityError),
    Bodies(Error),
}
impl From<Error> for Failure {
    fn from(error: Error) -> Self {
        Self::Bodies(error)
    }
}
enum Force {
    Earth,
    Bodies,
}
impl Dynamics for ArcForces<'_> {
    type Error = numerical::Error<Failure>;
    fn acceleration(&self, stage: Stage) -> Result<V, Self::Error> {
        let earth = Gravity {
            mu_km3_s2: 398_600.441_8,
            zonal_km5_s2: None,
        };
        let mut scratch = [[0.; 3]; 2];
        // ordered calls setup once. Transfer the unique scratch borrow
        // into the returned stage, which lives only for this invocation.
        let storage = Cell::new(Some(scratch.as_mut_slice()));
        let setup = |s: Stage| {
            let (plan, _) = self.shared.as_ref().ok_or(Error::InvalidPlan)?;
            plan.evaluate(
                Tdb(s.model_seconds),
                storage.take().ok_or(Error::InvalidPlan)?,
            )
            .map_err(Failure::Bodies)
        };
        ordered(
            stage,
            if self.shared.is_some() {
                Some(&setup)
            } else {
                None
            },
            [Force::Earth, Force::Bodies],
            |force, s, positions| match force {
                Force::Earth => earth.acceleration(s).map_err(Failure::Earth),
                Force::Bodies => match (&self.shared, positions) {
                    (Some((_, bound)), Some(values)) => {
                        bound.acceleration(values, s.state.position_km)
                    }
                    (None, None) => self
                        .model
                        .acceleration(Tdb(s.model_seconds), s.state.position_km),
                    _ => Err(Error::InvalidPlan),
                }
                .map_err(Failure::Bodies),
            },
        )
    }
}
