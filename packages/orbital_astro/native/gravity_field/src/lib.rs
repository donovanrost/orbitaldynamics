// Prepared real/imaginary coefficient pairs in increasing order then degree.
// Each column starts with its sectoral normalization multiplier.
use rustler::{Binary, Error, NifResult};

fn next(bytes: &mut &[u8]) -> NifResult<f64> {
    let (head, tail) = bytes.split_at_checked(8).ok_or(Error::BadArg)?;
    *bytes = tail;
    Ok(f64::from_ne_bytes(head.try_into().unwrap()))
}

fn packed_size<const N: usize>(degree: usize, order: usize) -> usize {
    (order + 1) * (1 + (degree + 1) * (2 + 2 * N) - order * (1 + N)) * 8
}

fn evaluate<const N: usize>(
    block: Binary,
    degree: usize,
    order: usize,
    radius: f64,
    pos: (f64, f64, f64),
) -> NifResult<[f64; N]> {
    if degree > 362 || order > degree {
        return Err(Error::BadArg);
    }
    let (x, y, z) = pos;
    let r2 = x * x + y * y + z * z;
    let k = radius / r2;
    let (x, y, z, q) = (x * k, y * k, z * k, radius * k);
    // Check the entire packed triangle before the hot loop. Returning
    // a Rustler error per scalar adds branches to the dot products.
    if block.len() != packed_size::<N>(degree, order) {
        return Err(Error::BadArg);
    }
    let mut bytes = block.as_chunks::<8>().0.iter();
    let mut scalar = || f64::from_ne_bytes(*bytes.next().unwrap());
    let mut seed = (radius / r2.sqrt(), 0.);
    let mut sums = [0.; N];
    for m in 0..=order {
        let diagonal = scalar();
        let mut prev = (0., 0.);
        let mut value = seed;
        for n in m..=degree {
            let az = scalar() * z;
            let bq = scalar() * q;
            if n != m {
                let v = (az * value.0 - bq * prev.0, az * value.1 - bq * prev.1);
                prev = value;
                value = v;
            }
            for sum in &mut sums {
                *sum += scalar() * value.0;
                *sum += scalar() * value.1;
            }
        }
        seed = (
            diagonal * (x * seed.0 - y * seed.1),
            diagonal * (x * seed.1 + y * seed.0),
        );
    }
    if !sums.iter().all(|v| v.is_finite()) {
        return Err(Error::BadArg);
    }
    Ok(sums)
}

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
    let [x, y, z] = evaluate(b, n, m, r, p)?;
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
    let channels = evaluate::<8>(b, n, m, r, p)?;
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
    let [x, y, z] = evaluate(b, n, m, r, p)?;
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
    let channels = evaluate::<8>(b, n, m, r, p)?;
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
