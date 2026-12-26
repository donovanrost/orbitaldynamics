// One bounded call per epoch or site. All buffers contain native-endian f64s.
use rustler::{Binary, Env, Error, NewBinary, NifResult};

const N: usize = 342;
type Six = (f64, f64, f64, f64, f64, f64);
type Triple = (f64, f64, f64);

fn read(row: &[u8], i: usize) -> f64 {
    f64::from_ne_bytes(row[i * 8..i * 8 + 8].try_into().unwrap())
}

fn dot(row: &[u8], a: Six) -> f64 {
    read(row, 0) * a.0
        + read(row, 1) * a.1
        + read(row, 2) * a.2
        + read(row, 3) * a.3
        + read(row, 4) * a.4
        + read(row, 5) * a.5
}

#[rustler::nif]
fn phases<'a>(env: Env<'a>, table: Binary, angles: Six, rates: Six) -> NifResult<Binary<'a>> {
    if table.len() != N * 56 {
        return Err(Error::BadArg);
    }
    let mut result = NewBinary::new(env, N * 32);
    for (row, out) in table
        .chunks_exact(56)
        .zip(result.as_mut_slice().chunks_exact_mut(32))
    {
        let (s, c) = (dot(row, angles) + read(row, 6)).sin_cos();
        let rate = dot(row, rates);
        for (dst, v) in out.chunks_exact_mut(8).zip([c, s, -s * rate, c * rate]) {
            dst.copy_from_slice(&v.to_ne_bytes());
        }
    }
    Ok(result.into())
}

#[rustler::nif]
fn sum(coeff: Binary, phases: Binary) -> NifResult<(Triple, Triple)> {
    if coeff.len() != N * 48 || phases.len() != N * 32 {
        return Err(Error::BadArg);
    }
    let mut pos = [0.; 3];
    let mut vel = [0.; 3];
    for (row, p) in coeff.chunks_exact(48).zip(phases.chunks_exact(32)) {
        for i in 0..3 {
            let (a, b) = (read(row, 2 * i), read(row, 2 * i + 1));
            pos[i] += a * read(p, 0) + b * read(p, 1);
            vel[i] += a * read(p, 2) + b * read(p, 3);
        }
    }
    Ok(((pos[0], pos[1], pos[2]), (vel[0], vel[1], vel[2])))
}

#[rustler::nif]
fn loaded() -> bool {
    true
}

rustler::init!("Elixir.Orbital.Astro.StationMotion.Native");
