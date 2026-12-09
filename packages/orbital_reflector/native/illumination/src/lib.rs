mod interval;
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};
use std::f64::consts::PI;

type V = [f64; 3];
fn dot(a: V, b: V) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
fn norm(a: V) -> f64 {
    dot(a, a).sqrt()
}
fn scale(a: V, k: f64) -> V {
    a.map(|x| x * k)
}
fn sub(a: V, b: V) -> V {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}
// Separate calls mirror the scalar reference. Darwin's combined sincos routine
// can differ by an ulp and change margins exactly at a decision threshold.
#[inline(never)]
fn longitude_sine(x: f64) -> f64 {
    x.sin()
}
fn degrees(x: f64) -> f64 {
    x * 180.0 / PI
}

// Rows hold position in km, unit Sun vector, Earth rotation angle in radians.
// The second binary holds the static site and optics fields documented by the packer.
#[rustler::nif(schedule = "DirtyCpu")]
fn evaluate<'a>(env: Env<'a>, states: Binary<'a>, constants: Binary<'a>) -> NifResult<Binary<'a>> {
    const WIDTH: usize = 7 * 8;
    const OUTPUT: usize = 20;
    if states.len() % WIDTH != 0
        || states.len() / WIDTH > 4096
        || (constants.len() != 13 * 8 && constants.len() != states.len() / WIDTH * 13 * 8)
    {
        return Err(Error::BadArg);
    }
    let read = |b: &[u8], i: usize| f64::from_be_bytes(b[8 * i..8 * i + 8].try_into().unwrap());
    let mut out = OwnedBinary::new(states.len() / WIDTH * OUTPUT * 8).ok_or(Error::BadArg)?;
    for (idx, (row, dst)) in states
        .chunks_exact(WIDTH)
        .zip(out.as_mut_slice().chunks_exact_mut(OUTPUT * 8))
        .enumerate()
    {
        let offset = if constants.len() == 13 * 8 {
            0
        } else {
            idx * 13
        };
        let c: [f64; 13] = std::array::from_fn(|i| read(&constants, offset + i));
        let [coslat, sinlat, longitude, ground_radius, radius, diameter_factor, flux, area, reflectivity, transmission, min_elev, solar_half, min_irradiance] =
            c;
        let p = [read(row, 0), read(row, 1), read(row, 2)];
        let sun = [read(row, 3), read(row, 4), read(row, 5)];
        let lambda = longitude + read(row, 6);
        let up = [
            coslat * lambda.cos(),
            coslat * longitude_sine(lambda),
            sinlat,
        ];
        let v = sub(p, scale(up, ground_radius));
        let range = norm(v);
        if range <= 0.0 {
            return Err(Error::BadArg);
        }
        let elevation = degrees((dot(v, up) / range).clamp(-1.0, 1.0).asin());
        let target_sun = degrees(dot(up, sun).clamp(-1.0, 1.0).asin());
        let direction = scale(v, -1.0 / range);
        let nadir = scale(scale(p, -1.0), 1.0 / norm(p));
        let off_nadir = degrees(dot(direction, nadir).clamp(-1.0, 1.0).acos());
        let axial = dot(p, sun);
        let shadow = axial.max(norm(sub(p, scale(sun, axial))) - radius);
        let vector = [
            sun[0] + direction[0],
            sun[1] + direction[1],
            sun[2] + direction[2],
        ];
        let n = norm(vector);
        let normal = if n < 1.0e-12 {
            [0.0; 3]
        } else {
            scale(vector, 1.0 / n)
        };
        let cosine = dot(normal, sun).max(0.0);
        let incidence = degrees(cosine.clamp(-1.0, 1.0).acos());
        let diameter = 2.0 * range * 1000.0 * diameter_factor;
        let power = if shadow >= 0.0 {
            flux * area * cosine * reflectivity * transmission
        } else {
            0.0
        };
        let ground_cosine = (elevation * PI / 180.0).sin().max(0.0);
        let irradiance = power * ground_cosine / (PI * (diameter / 2.0).powi(2));
        let output = [
            range,
            elevation,
            target_sun,
            off_nadir,
            direction[0],
            direction[1],
            direction[2],
            normal[0],
            normal[1],
            normal[2],
            n - 1.0e-12,
            shadow,
            incidence,
            ground_cosine,
            diameter,
            power,
            irradiance,
            elevation - min_elev,
            elevation - solar_half,
            irradiance - min_irradiance,
        ];
        for (bytes, val) in dst.chunks_exact_mut(8).zip(output) {
            if !val.is_finite() {
                return Err(Error::BadArg);
            }
            bytes.copy_from_slice(&val.to_be_bytes());
        }
    }
    Ok(Binary::from_owned(out, env))
}

#[rustler::nif]
fn abi_version() -> u32 {
    2
}

rustler::init!("Elixir.Orbital.Reflector.Models.Illumination.Native");
