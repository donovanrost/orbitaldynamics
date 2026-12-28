use orbital_astro_gravity::packed;
use rustler::{Binary, Error, NifResult};

#[rustler::nif]
fn acceleration_small(
    b: Binary,
    n: usize,
    m: usize,
    r: f64,
    p: (f64, f64, f64),
) -> NifResult<(f64, f64, f64)> {
    if n > 122 {
        return Err(Error::BadArg);
    }
    let [x, y, z] = packed::acceleration(&b, n, m, r, p.into()).map_err(|_| Error::BadArg)?;
    Ok((x, y, z))
}

#[rustler::nif]
fn partials_small<'a>(
    env: rustler::Env<'a>,
    b: Binary,
    n: usize,
    m: usize,
    r: f64,
    p: (f64, f64, f64),
) -> NifResult<rustler::Term<'a>> {
    if n > 122 {
        return Err(Error::BadArg);
    }
    use rustler::Encoder;
    let channels = packed::partials(&b, n, m, r, p.into()).map_err(|_| Error::BadArg)?;
    Ok(rustler::types::tuple::make_tuple(
        env,
        &channels.map(|v| v.encode(env)),
    ))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn acceleration(
    b: Binary,
    n: usize,
    m: usize,
    r: f64,
    p: (f64, f64, f64),
) -> NifResult<(f64, f64, f64)> {
    let [x, y, z] = packed::acceleration(&b, n, m, r, p.into()).map_err(|_| Error::BadArg)?;
    Ok((x, y, z))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn partials<'a>(
    env: rustler::Env<'a>,
    b: Binary,
    n: usize,
    m: usize,
    r: f64,
    p: (f64, f64, f64),
) -> NifResult<rustler::Term<'a>> {
    use rustler::Encoder;
    let channels = packed::partials(&b, n, m, r, p.into()).map_err(|_| Error::BadArg)?;
    Ok(rustler::types::tuple::make_tuple(
        env,
        &channels.map(|v| v.encode(env)),
    ))
}

#[rustler::nif]
fn loaded() -> bool {
    true
}

rustler::init!("Elixir.Orbital.Astro.ForceModels.GravityField.Native");
mod tides;
