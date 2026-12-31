//! Ground term conversion for one prepared state arc or one retained query.
mod wire;
use orbital_astro_ephemeris::Error as BodyError;
use orbital_astro_forces::Failure;
use orbital_astro_numerical::{
    sample_packed, Cartesian, ContactError, Cursor, Dynamics, Error, GravityError, Settings,
    StepLength, StepSource,
};
use orbital_astro_surface_forces::{drag::DragError, pressure::PressureError};
use rustler::{Atom, Binary, Encoder, Env, NifMap, OwnedBinary, Term};

rustler::init!("Elixir.Orbital.Astro.Propagators.Numerical.Native");
rustler::atoms! {
    invalid_configuration,
    invalid_position,
    numerical_overflow,
    max_steps_exceeded,
    step_size_underflow,
    retained_step_limit,
    invalid_dense_history,
    initial_step_s,
    min_step_s,
    max_step_s,
    computed,
    ok,
    error,
    scalar,
    invalid_state,
    altitude_km,
    environment_provider_error,
    atmosphere_density_arithmetic,
    observer_inside_occultation_body,
    occultation_depth_order_unresolved,
    outside_ephemeris_coverage,
    third_body_encounter,
    zero_third_body_range,
    not_bracketed,
    root_epoch_resolution_insufficient,
    root_refinement_not_converged
}

type Triple = (f64, f64, f64);
type Pair = (Triple, Triple);

#[derive(NifMap)]
struct Options {
    abs_position_km: f64,
    abs_velocity_km_s: f64,
    rel: f64,
    min_step_s: f64,
    max_step_s: f64,
    initial_step_s: Option<f64>,
    max_steps: u64,
    retain_steps: u64,
    locate_contacts: bool,
}

#[derive(NifMap)]
struct Counts {
    accepted: u64,
    rejected: u64,
    stage_rhs: u64,
    dense_rhs: u64,
    initial_rhs: u64,
    min_h: Option<(Atom, f64)>,
    max_h: Option<(Atom, f64)>,
}

fn length(step: StepLength) -> (Atom, f64) {
    let key = match step.source {
        StepSource::Initial => initial_step_s(),
        StepSource::Minimum => min_step_s(),
        StepSource::Maximum => max_step_s(),
        StepSource::Adaptive | StepSource::Landing => computed(),
    };
    (key, step.seconds)
}

fn pair(y: Cartesian) -> Pair {
    (y.position_km.into(), y.velocity_km_s.into())
}

#[derive(NifMap)]
struct Refinement {
    root_iterations: u32,
    remaining_event_time_bracket_s: f64,
}

fn reason<E>(env: Env<'_>, e: Error<E>, failure: fn(E) -> Failure) -> Term<'_> {
    let atom = match e {
        Error::InvalidInput => invalid_configuration(),
        Error::NumericalOverflow => numerical_overflow(),
        Error::MaxStepsExceeded => max_steps_exceeded(),
        Error::StepSizeUnderflow => step_size_underflow(),
        Error::RetainedStepLimit => retained_step_limit(),
        Error::Contact(ContactError::NotBracketed) => not_bracketed(),
        Error::Contact(ContactError::EpochResolution) => root_epoch_resolution_insufficient(),
        Error::Contact(ContactError::NotConverged {
            iterations,
            remaining_s,
        }) => {
            return (
                root_refinement_not_converged(),
                Refinement {
                    root_iterations: iterations,
                    remaining_event_time_bracket_s: remaining_s,
                },
            )
                .encode(env)
        }
        Error::Force(f) => match failure(f) {
            Failure::Gravity(GravityError::ZeroRadius) => invalid_position(),
            Failure::Drag(DragError::NegativeAltitude) => {
                return (invalid_state(), altitude_km()).encode(env)
            }
            Failure::Drag(DragError::DensityArithmetic | DragError::NonFinite) => {
                return (
                    environment_provider_error(),
                    atmosphere_density_arithmetic(),
                )
                    .encode(env)
            }
            Failure::Pressure(PressureError::InsideBody) => observer_inside_occultation_body(),
            Failure::Pressure(PressureError::DepthUnresolved) => {
                occultation_depth_order_unresolved()
            }
            Failure::Ephemeris(BodyError::Coverage {
                target,
                observer,
                at,
            }) => return (outside_ephemeris_coverage(), target, observer, at.0).encode(env),
            Failure::Ephemeris(BodyError::Encounter) => third_body_encounter(),
            Failure::Ephemeris(BodyError::ZeroRange) => zero_third_body_range(),
            Failure::Overflow
            | Failure::Gravity(_)
            | Failure::Pressure(PressureError::NonFinite)
            | Failure::Ephemeris(BodyError::NonFinite) => numerical_overflow(),
            _ => invalid_configuration(),
        },
    };
    atom.encode(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn propagate<'a>(
    env: Env<'a>,
    initial: Pair,
    clock: (f64, f64),
    models: Term<'a>,
    opts: Options,
    stops: Vec<f64>,
    targets: Vec<f64>,
) -> Term<'a> {
    if targets.is_empty()
        || targets.len() > 65536
        || stops.len() > 100000
        || !targets.is_sorted()
        || targets.iter().any(|&t| !(t >= 0. && t <= clock.1))
    {
        return (error(), invalid_configuration()).encode(env);
    }
    let settings = Settings {
        abs_position_km: opts.abs_position_km,
        abs_velocity_km_s: opts.abs_velocity_km_s,
        rel: opts.rel,
        min_step_s: opts.min_step_s,
        max_step_s: opts.max_step_s,
        initial_step_s: opts.initial_step_s,
        max_steps: opts.max_steps,
        retain_steps: opts.retain_steps,
    };
    let y = Cartesian {
        position_km: initial.0.into(),
        velocity_km_s: initial.1.into(),
    };
    let arc = Arc {
        y,
        clock,
        settings,
        stops,
        targets,
    };
    if let Ok(pair) = models.decode::<(f64, Option<f64>)>() {
        return arc
            .run(env, wire::central(pair), Failure::Gravity)
            .encode(env);
    }
    let Some(prepared) = wire::Prepared::decode(models) else {
        return scalar().encode(env);
    };
    let Some(plan) = prepared.plan(clock.0) else {
        return scalar().encode(env);
    };
    let Ok(forces) = plan.bind(opts.locate_contacts) else {
        return scalar().encode(env);
    };
    // Keep the selected mode private to the wire, outside public evidence.
    match arc.run(env, forces, std::convert::identity) {
        Ok(result) => (ok(), result, plan.shared()).encode(env),
        Err(reason) => (error(), reason).encode(env),
    }
}

struct Arc {
    y: Cartesian,
    clock: (f64, f64),
    settings: Settings,
    stops: Vec<f64>,
    targets: Vec<f64>,
}

impl Arc {
    fn run<'a, D: Dynamics>(
        self,
        env: Env<'a>,
        force: D,
        failure: fn(D::Error) -> Failure,
    ) -> Result<(Vec<Pair>, Counts, Option<Binary<'a>>), Term<'a>> {
        let Self {
            y,
            clock,
            settings,
            stops,
            targets,
        } = self;
        let reason = |e| reason(env, e, failure);
        let mut arc = Cursor::new(force, y, clock.0, clock.1, settings, &stops).map_err(reason)?;
        let mut states = Vec::with_capacity(targets.len());
        for t in targets {
            states.push(pair(arc.sample(t).map_err(reason)?));
        }
        let stats = arc.stats();
        let counts = Counts {
            accepted: stats.accepted,
            rejected: stats.rejected,
            stage_rhs: stats.stage_rhs,
            dense_rhs: stats.dense_rhs,
            initial_rhs: stats.initial_rhs,
            min_h: stats.min_h.map(length),
            max_h: stats.max_h.map(length),
        };
        let history = if let Some(h) = arc.history() {
            let bytes = h.packed();
            let mut bin =
                OwnedBinary::new(bytes.len()).ok_or_else(|| numerical_overflow().encode(env))?;
            bin.as_mut_slice().copy_from_slice(bytes);
            Some(bin.release(env))
        } else {
            None
        };
        Ok((states, counts, history))
    }
}

#[rustler::nif]
fn interpolate(rows: Binary, t: f64) -> Result<Pair, Atom> {
    sample_packed(&rows, t)
        .map(pair)
        .ok_or_else(invalid_dense_history)
}
