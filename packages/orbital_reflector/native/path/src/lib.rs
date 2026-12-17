//! Compact fixed-attitude replay. All buffers contain native-endian f64s.
//! Keep operation order in sync with Numerical.Gravity and Numerical.RK4.
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};
use std::f64::consts::PI;
type V = [f64; 3];
const MAX_TICKS: usize = 512;
const ANCHOR: usize = 56;
const ROW: usize = 42;
const KM_BAND: f64 = 1e-8;
const DEG_BAND: f64 = 1e-10;

fn read(b: &[u8], i: usize) -> f64 {
    f64::from_ne_bytes(b[8 * i..8 * i + 8].try_into().unwrap())
}
fn vector(b: &[u8], i: usize) -> V {
    [read(b, i), read(b, i + 1), read(b, i + 2)]
}
fn dot(a: V, b: V) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
fn norm(a: V) -> f64 {
    dot(a, a).sqrt()
}
fn add(a: V, b: V, h: f64) -> V {
    std::array::from_fn(|i| a[i] + b[i] * h)
}
fn acceleration(r: V, mu: f64, zonal: f64) -> V {
    let d = norm(r);
    // Gravity uses :math.pow, not repeated multiplication.
    let pm = -mu / d.powf(std::hint::black_box(3.0));
    let k = zonal / d.powf(std::hint::black_box(5.0));
    let q = 5.0 * (r[2] * r[2] / (d * d));
    std::array::from_fn(|i| r[i] * pm + k * r[i] * (q - if i == 2 { 3.0 } else { 1.0 }))
}
fn position(r: V, v: V, h: f64, mu: f64, zonal: f64) -> V {
    if h <= 1e-12 {
        return r;
    }
    let half = h / 2.0;
    let v2 = add(v, acceleration(r, mu, zonal), half);
    let v3 = add(v, acceleration(add(r, v, half), mu, zonal), half);
    let v4 = add(v, acceleration(add(r, v2, half), mu, zonal), h);
    // Only the velocity update would need the fourth acceleration.
    std::array::from_fn(|i| r[i] + (v[i] + v2[i] * 2.0 + v3[i] * 2.0 + v4[i]) * (h / 6.0))
}
fn angle(a: V, b: V) -> f64 {
    let cross = [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ];
    norm(cross).atan2(dot(a, b)) * 180.0 / PI
}

#[rustler::nif]
fn abi_version() -> u32 {
    1
}

#[rustler::nif]
fn sample<'a>(
    env: Env<'a>,
    anchors: Binary<'a>,
    params: Binary<'a>,
    start: f64,
    step: f64,
    count: usize,
    optics: u8,
) -> NifResult<(usize, Binary<'a>)> {
    if !(1..=MAX_TICKS).contains(&count)
        || anchors.is_empty()
        || !anchors.len().is_multiple_of(ANCHOR)
        || anchors.len() > ANCHOR * (MAX_TICKS + 1)
        || params.len() != 64
        || optics > 2
        || !start.is_finite()
        || !(step > 0.0 && step.is_finite())
    {
        return Err(Error::BadArg);
    }
    let mu = read(&params, 0);
    let zonal = read(&params, 1);
    let radius = read(&params, 2);
    let axis = vector(&params, 3);
    let low = read(&params, 6);
    let high = read(&params, 7);
    let mut out = OwnedBinary::new(count * ROW).ok_or(Error::BadArg)?;
    let mut source = &anchors[..];
    let mut first = count;
    for (i, row) in out
        .as_mut_slice()
        .as_chunks_mut::<ROW>()
        .0
        .iter_mut()
        .enumerate()
    {
        let t = start + (i as f64) * step;
        while source.len() > ANCHOR && read(&source[ANCHOR..], 0) <= t {
            source = &source[ANCHOR..];
        }
        let h = t - read(source, 0);
        let r = position(vector(source, 1), vector(source, 4), h, mu, zonal);
        let d = norm(r);
        let (code, lo, hi) = if h < 0.0 || !d.is_finite() || d <= radius + KM_BAND {
            (2, 0.0, 0.0)
        } else {
            let nadir = r.map(|x| -x * (1.0 / d));
            let clearance = angle(axis, nadir) - (radius / d).asin() * 180.0 / PI;
            let (lo, hi) = (clearance - low, high - clearance);
            let code = if !lo.is_finite()
                || !hi.is_finite()
                || lo.abs() <= DEG_BAND
                || hi.abs() <= DEG_BAND
            {
                2
            } else if lo < 0.0 || hi < 0.0 {
                1
            } else {
                0
            };
            (code, lo, hi)
        };
        // 0 supported, 1 violated, 2 replay. Optics: 0 absent, 1 blocked, 2 unknown.
        row[0] = code;
        row[1] = optics;
        if code != 0 || optics == 2 {
            first = first.min(i);
        }
        for (dst, x) in row[2..]
            .as_chunks_mut::<8>()
            .0
            .iter_mut()
            .zip([r[0], r[1], r[2], lo, hi])
        {
            dst.copy_from_slice(&x.to_ne_bytes());
        }
    }
    Ok((first, Binary::from_owned(out, env)))
}
rustler::init!("Elixir.Orbital.Reflector.Path.Native.V1");
