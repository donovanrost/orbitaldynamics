//! Decode immutable handles once. The ground owner selects model variants.
use super::Triple;
use orbital_astro_ephemeris::{
    third_body::{Body, ThirdBody},
    Source,
};
use orbital_astro_forces::{Model, Plan, MAX_SOURCES};
use orbital_astro_numerical::{Gravity, Zonal};
use orbital_astro_surface_forces::{
    drag::{DragInputs, ExponentialAtmosphere, ExponentialDrag},
    pressure::{CannonballPressure, PressureInputs},
};
use orbital_trajectory::ephemeris::{Clock, Scale};
use rustler::{Atom, Term};

rustler::atoms! {environment, gravity, drag, bodies, pressure}

pub fn central((mu_km3_s2, coefficient): (f64, Option<f64>)) -> Gravity {
    Gravity {
        mu_km3_s2,
        zonal: coefficient.map(|km5_s2| Zonal { km5_s2 }),
    }
}

pub struct Prepared<'a> {
    sources: Vec<Source>,
    models: Vec<(Atom, Term<'a>)>,
}
impl<'a> Prepared<'a> {
    pub fn decode(term: Term<'a>) -> Option<Self> {
        let (tag, handles, models): (Atom, Vec<Term>, Vec<(Atom, Term)>) = term.decode().ok()?;
        if tag != environment() || handles.len() > MAX_SOURCES {
            return None;
        }
        let sources = handles
            .into_iter()
            .map(orbital_ephemeris_wire::source)
            .collect::<Result<_, _>>()
            .ok()?;
        Some(Self { sources, models })
    }

    pub fn plan(&self, origin: f64) -> Option<Plan<'_>> {
        let models = self
            .models
            .iter()
            .map(|&(tag, p)| self.model(tag, p))
            .collect::<Option<Vec<_>>>()?;
        Plan::new(models, Clock::J2000(Scale::Tdb), origin).ok()
    }

    fn model(&self, tag: Atom, p: Term<'a>) -> Option<Model<'_>> {
        if tag == gravity() {
            return Some(Model::Gravity(central(p.decode().ok()?)));
        }
        if tag == drag() {
            let (
                (reference_altitude_km, reference_density_kg_m3, scale_height_km),
                (body_radius_km, rotation_rad_s),
                (mass_kg, area_m2, cd),
            ): (Triple, (f64, f64), Triple) = p.decode().ok()?;
            return Some(Model::Drag(
                ExponentialDrag::new(DragInputs {
                    atmosphere: ExponentialAtmosphere {
                        reference_altitude_km,
                        reference_density_kg_m3,
                        scale_height_km,
                    },
                    body_radius_km,
                    rotation_rad_s,
                    mass_kg,
                    area_m2,
                    cd,
                })
                .ok()?,
            ));
        }
        if tag == bodies() {
            let rows: Vec<(usize, f64, &str)> = p.decode().ok()?;
            let bodies = rows
                .into_iter()
                .map(|(i, gm, gm_source)| {
                    Some(Body {
                        source: self.sources.get(i)?,
                        gm,
                        gm_source,
                    })
                })
                .collect::<Option<_>>()?;
            return Some(Model::Bodies(ThirdBody::new(bodies).ok()?));
        }
        if tag == pressure() {
            let (i, pressure_pa, cr, area_m2, mass_kg, earth_radius_km, sun_radius_km): (
                usize,
                f64,
                f64,
                f64,
                f64,
                f64,
                f64,
            ) = p.decode().ok()?;
            let law = CannonballPressure::new(PressureInputs {
                pressure_pa,
                cr,
                area_m2,
                mass_kg,
                earth_radius_km,
                sun_radius_km,
                au_km: 149597870.7,
            })
            .ok()?;
            return Some(Model::Pressure {
                law,
                sun: self.sources.get(i)?,
            });
        }
        None
    }
}
