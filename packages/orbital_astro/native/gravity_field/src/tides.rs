// Degree-major input. Each wave stores the cosine and sine responses
// of both geopotential coefficients. Stencil nodes hold raw pairs for
// acceleration or the eight derivative channels for partials.

use orbital_astro_gravity::packed::Layout;
use rustler::{Binary, Env, Error, NewBinary, NifResult};

type Pair = [f64; 2];
type Wave<'a> = (usize, usize, Binary<'a>, f64, f64);
type Low = (usize, usize, f64, f64);
fn index(n: usize, m: usize) -> usize {
    n * (n + 1) / 2 + m
}

fn derivative(data: &[Pair], degree: usize, axis: usize) -> Vec<Pair> {
    let mut out = vec![[0.; 2]; index(degree + 2, 0)];
    for n in 2..=degree {
        let ratio = (2 * n + 1) as f64 / (2 * n + 3) as f64;
        for m in 0..=n {
            let [c, s] = data[index(n, m)];
            let i = index(n + 1, m);
            if axis == 2 {
                let k = -(ratio * ((n + 1 - m) * (n + 1 + m)) as f64).sqrt();
                out[i] = [k * c, k * s];
                continue;
            }
            let up = (ratio * ((n + m + 2) * (n + m + 1)) as f64 * if m == 0 { 0.5 } else { 0.25 })
                .sqrt();
            let (u, v) = if axis == 0 { (-c, -s) } else { (s, -c) };
            out[i + 1][0] += up * u;
            out[i + 1][1] += up * v;
            if m > 0 {
                let down =
                    (ratio * ((n - m + 2) * (n - m + 1)) as f64 * if m == 1 { 0.5 } else { 0.25 })
                        .sqrt();
                let (u, v) = if axis == 0 { (c, s) } else { (s, -c) };
                out[i - 1][0] += down * u;
                if m > 1 {
                    out[i - 1][1] += down * v;
                }
            }
        }
    }
    out
}

fn build<'a>(
    env: Env<'a>,
    layout: (usize, usize, f64, f64, bool),
    base: Binary,
    low: Vec<Low>,
    waves: Vec<Wave>,
    small: bool,
) -> NifResult<Binary<'a>> {
    let (degree, order, mu, radius, partials) = layout;
    if degree > 360 || order > degree || (small && (degree > 60 || waves.len() > 64)) {
        return Err(Error::BadArg);
    }
    let mut data = vec![[0.; 2]; index(degree + 1, 0)];
    for (n, m, c, s) in low {
        if n > degree || m > order || m > n {
            return Err(Error::BadArg);
        }
        data[index(n, m)] = [c, s];
    }
    for (n, m, block, x, y) in waves {
        if n > degree || m > order || m > n {
            return Err(Error::BadArg);
        }
        let (rows, tail) = block.as_chunks::<32>();
        let mut rows = rows;
        for j in 2..=n {
            let (row, rest) = rows.split_at_checked(j.min(m) + 1).ok_or(Error::BadArg)?;
            rows = rest;
            for (pair, bytes) in data[index(j, 0)..=index(j, j.min(m))].iter_mut().zip(row) {
                let [a, b, c, d] = bytes
                    .as_chunks::<8>()
                    .0
                    .first_chunk::<4>()
                    .unwrap()
                    .map(f64::from_ne_bytes);
                pair[0] += a * x + c * y;
                pair[1] += b * x + d * y;
            }
        }
        if !rows.is_empty() || !tail.is_empty() {
            return Err(Error::BadArg);
        }
    }
    if base.is_empty() && !partials {
        let mut out = NewBinary::new(env, data.len() * 16);
        for (v, slot) in data
            .iter()
            .flatten()
            .zip(out.as_mut_slice().as_chunks_mut::<8>().0)
        {
            *slot = v.to_ne_bytes();
        }
        return Ok(out.into());
    }
    let mut channels: Vec<_> = (0..3).map(|axis| derivative(&data, degree, axis)).collect();
    if partials {
        for (i, j) in [(0, 0), (0, 1), (0, 2), (1, 1), (1, 2)] {
            channels.push(derivative(&channels[i], degree + 1, j));
        }
    }
    let extra = if partials { 2 } else { 1 };
    let scale = mu / (radius * radius);
    let compact = base.is_empty();
    let (n, m) = (degree + extra, order + extra);
    let size = (m + 1) * (2 * (n + 1) - m) * channels.len() * 8;
    let mut result = NewBinary::new(env, if compact { size } else { base.len() });
    if !compact {
        result.as_mut_slice().copy_from_slice(&base);
    }
    let mut bytes = result.as_mut_slice();
    for m in 0..=order + extra {
        if !compact {
            bytes = bytes.get_mut(8..).ok_or(Error::BadArg)?;
        }
        for n in m..=degree + extra {
            if !compact {
                bytes = bytes.get_mut(16..).ok_or(Error::BadArg)?;
            }
            for (i, ch) in channels.iter().enumerate() {
                let factor = if i < 3 { scale } else { scale / radius };
                let pair = ch.get(index(n, m)).copied().unwrap_or_default();
                for v in pair {
                    let (slot, rest) = bytes.split_at_mut_checked(8).ok_or(Error::BadArg)?;
                    slot.copy_from_slice(&(factor * v).to_ne_bytes());
                    bytes = rest;
                }
            }
        }
    }
    if !bytes.is_empty() {
        return Err(Error::BadArg);
    }
    Ok(result.into())
}

#[rustler::nif]
fn tide_node_small<'a>(
    env: Env<'a>,
    layout: (usize, usize, f64, f64, bool),
    base: Binary,
    low: Vec<Low>,
    waves: Vec<Wave>,
) -> NifResult<Binary<'a>> {
    build(env, layout, base, low, waves, true)
}
#[rustler::nif(schedule = "DirtyCpu")]
fn tide_node<'a>(
    env: Env<'a>,
    layout: (usize, usize, f64, f64, bool),
    base: Binary,
    low: Vec<Low>,
    waves: Vec<Wave>,
) -> NifResult<Binary<'a>> {
    build(env, layout, base, low, waves, false)
}

fn interpolate<const N: usize>(
    nodes: &[(Binary, f64); 6],
    layout: (Binary, usize, usize, f64),
    pos: (f64, f64, f64),
) -> NifResult<[f64; N]> {
    let (base, degree, order, radius) = layout;
    let table = if N == 3 {
        Layout::Acceleration
    } else {
        Layout::Partials
    };
    if degree > 122 || table.packed_len(degree, order) != Ok(base.len()) {
        return Err(Error::BadArg);
    }
    let size = (order + 1) * (2 * (degree + 1) - order) * N * 8;
    let raw = N == 3;
    let size = if raw { index(degree, 0) * 16 } else { size };
    if nodes.iter().any(|(b, _)| b.len() != size) {
        return Err(Error::BadArg);
    }
    let read = |buf: &[u8], i: usize| f64::from_ne_bytes(buf[i..i + 8].try_into().unwrap());
    let weighted = |i| nodes.iter().fold(0., |v, (b, w)| v + read(b, i) * w);
    // Pad the triangle so both adjacent orders can be read even on
    // the diagonal and at m=0. Invalid shifts have zero weight.
    let mut data = vec![];
    if raw {
        data = vec![[0.; 2]; index(degree, 0) + 4];
        for i in 0..index(degree, 0) {
            data[i + 1] = [weighted(i * 16), weighted(i * 16 + 8)];
        }
    }
    let (x, y, z) = pos;
    let r2 = x * x + y * y + z * z;
    let k = radius / r2;
    let (x, y, z, q) = (x * k, y * k, z * k, radius * k);
    let mut seed = (radius / r2.sqrt(), 0.);
    let mut sums = [0.; N];
    let mut at = 0;
    let mut cursor = 0;
    for m in 0..=order {
        let diagonal = read(&base, at);
        at += 8;
        let mut prev = (0., 0.);
        let mut value = seed;
        for n in m..=degree {
            if n != m {
                let az = read(&base, at) * z;
                let bq = read(&base, at + 8) * q;
                let v = (az * value.0 - bq * prev.0, az * value.1 - bq * prev.1);
                prev = value;
                value = v;
            }
            at += 16;
            if raw {
                let i = index(n.saturating_sub(1), m);
                let [c, s] = data[i];
                let [d, t] = data[i + 2];
                let [e, f] = data[i + 1];
                let u = read(&base, at);
                let l = read(&base, at + 8);
                let h = read(&base, at + 16);
                sums[0] += (-u * c + l * d) * value.0 + (-u * s + l * t) * value.1;
                sums[1] += (u * s + l * t) * value.0 + (-u * c - l * d) * value.1;
                sums[2] += h * (e * value.0 + f * value.1);
            } else {
                for sum in &mut sums {
                    *sum += weighted(cursor) * value.0 + weighted(cursor + 8) * value.1;
                    cursor += 16;
                }
            }
            at += 16 * N;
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
fn interpolate_tides<'a>(
    env: Env<'a>,
    nodes: Vec<(Binary, f64)>,
    layout: (Binary, usize, usize, f64),
    pos: (f64, f64, f64),
    partials: bool,
) -> NifResult<rustler::Term<'a>> {
    use rustler::Encoder;
    let nodes = nodes.as_slice().try_into().map_err(|_| Error::BadArg)?;
    if partials {
        let channels = interpolate::<8>(nodes, layout, pos)?;
        Ok(rustler::types::tuple::make_tuple(
            env,
            &channels.map(|v| v.encode(env)),
        ))
    } else {
        let [x, y, z] = interpolate(nodes, layout, pos)?;
        Ok((x, y, z).encode(env))
    }
}
