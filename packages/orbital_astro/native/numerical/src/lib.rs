//! Ground term conversion for one prepared state arc or one retained query.
use orbital_astro_numerical::{
    sample_packed, Cartesian, Cursor, Error, Gravity, GravityError, Settings, StepLength,
    StepSource,
};
use rustler::{Atom, Binary, Env, NifMap, OwnedBinary};

rustler::init!("Elixir.Orbital.Astro.Propagators.Numerical.Native");
rustler::atoms! {invalid_configuration,invalid_position,numerical_overflow,max_steps_exceeded,step_size_underflow,retained_step_limit,invalid_dense_history, initial_step_s, min_step_s, max_step_s, computed}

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

fn reason(e: Error<GravityError>) -> Atom {
    match e {
        Error::InvalidInput | Error::Contact(_) => invalid_configuration(),
        Error::Force(GravityError::ZeroRadius) => invalid_position(),
        Error::Force(GravityError::InvalidParameter | GravityError::NumericalRange)
        | Error::NumericalOverflow => numerical_overflow(),
        Error::MaxStepsExceeded => max_steps_exceeded(),
        Error::StepSizeUnderflow => step_size_underflow(),
        Error::RetainedStepLimit => retained_step_limit(),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn propagate<'a>(
    env: Env<'a>,
    initial: Pair,
    clock: (f64, f64),
    gravity: (f64, Option<f64>),
    opts: Options,
    stops: Vec<f64>,
    targets: Vec<f64>,
) -> Result<(Vec<Pair>, Counts, Option<Binary<'a>>), Atom> {
    if targets.is_empty()
        || targets.len() > 65536
        || stops.len() > 100000
        || !targets.is_sorted()
        || targets.iter().any(|&t| !(t >= 0. && t <= clock.1))
    {
        return Err(invalid_configuration());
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
    let force = Gravity {
        mu_km3_s2: gravity.0,
        zonal: gravity
            .1
            .map(|km5_s2| orbital_astro_numerical::Zonal { km5_s2 }),
    };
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
        let mut bin = OwnedBinary::new(bytes.len()).ok_or_else(numerical_overflow)?;
        bin.as_mut_slice().copy_from_slice(bytes);
        Some(bin.release(env))
    } else {
        None
    };
    Ok((states, counts, history))
}

#[rustler::nif]
fn interpolate(rows: Binary, t: f64) -> Result<Pair, Atom> {
    sample_packed(&rows, t)
        .map(pair)
        .ok_or_else(invalid_dense_history)
}
