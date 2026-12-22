// Fixed-frame position and unit Sun vector, epoch seconds, and the inertial-to-fixed matrix.
use super::{degrees, dot, geometry, norm, read, V};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};

const STATE: usize = 16 * 8;
const SITE: usize = 20 * 8;
const WORK: usize = 12;
pub(super) const OUTPUT: usize = 5 + (20 + 1 + 9) * 8;
const NONE: u32 = u32::MAX;
const LIMIT: usize = 4096;

fn inertial(s: &[u8], v: V) -> V {
    std::array::from_fn(|j| dot([read(s, 7 + j), read(s, 10 + j), read(s, 13 + j)], v))
}

fn sample(state: &[u8], site: [f64; 15]) -> Option<[f64; 20]> {
    let pos = [read(state, 0), read(state, 1), read(state, 2)];
    let sun = [read(state, 3), read(state, 4), read(state, 5)];
    if !(0..16).all(|i| read(state, i).is_finite())
        || (dot(sun, sun) - 1.0).abs() > 1e-10
        || norm(pos) <= site[6]
    {
        return None;
    }
    let mut g = geometry(state, site)?;
    let dir = inertial(state, [g[4], g[5], g[6]]);
    let normal = inertial(state, [g[7], g[8], g[9]]);
    g[4..7].copy_from_slice(&dir);
    g[7..10].copy_from_slice(&normal);
    g.iter().all(|n| n.is_finite()).then_some(g)
}

fn tracking(a: &[f64; 20], b: &[f64; 20], dt: f64) -> Option<f64> {
    if dt <= 0.0 || a[10] < 0.0 || b[10] < 0.0 {
        return None;
    }
    let [x, y, z] = [a[7], a[8], a[9]];
    let [u, v, w] = [b[7], b[8], b[9]];
    Some(
        degrees(
            norm([y * w - z * v, z * u - x * w, x * v - y * u]).atan2(dot([x, y, z], [u, v, w])),
        ) / dt,
    )
}

pub(super) fn item(current: &[u8], prior: Option<&[u8]>, site: &[u8], dst: &mut [u8]) {
    dst.fill(0);
    if !(0..20).all(|i| read(site, i).is_finite()) || read(site, 6) <= 0.0 || read(site, 7) <= 0.0 {
        dst[0] = 3;
        return;
    }
    let c = std::array::from_fn(|i| read(site, i));
    let Some(mut g) = sample(current, c) else {
        dst[0] = 1;
        return;
    };
    let rate = match prior {
        Some(p) => {
            let Some(old) = sample(p, c) else {
                dst[0] = 2;
                return;
            };
            let dt = read(current, 6) - read(p, 6);
            if dt <= 0.0 {
                dst[0] = 2;
                return;
            }
            tracking(&old, &g, dt)
        }
        None => None,
    };
    let radius = read(site, 19);
    let short = radius * g[13];
    let (a, b) = if g[19] < 0. {
        (radius, short)
    } else {
        (short, radius)
    };
    g[19] = g[16] * super::overlap::fraction(a, b, g[14] / 2000., g[19].abs());
    let dimension = read(site, 18);
    let limit = 0.05 * g[14];
    let mut ratio_margin = 0.05 - dimension / g[14];
    if (ratio_margin >= 0.0) != (dimension <= limit) {
        ratio_margin = (limit - dimension) / g[14];
    }
    let mut margins = [
        g[18],
        g[17],
        read(site, 15) - g[2],
        g[11],
        g[10],
        read(site, 16) - g[12],
        if rate.is_some() { 1.0 } else { 0.0 },
        rate.map_or(0.0, |v| read(site, 17) - v),
        ratio_margin,
    ];
    if !margins.iter().all(|n| n.is_finite()) || rate.is_some_and(|n| !n.is_finite()) {
        dst[0] = 1;
        return;
    }
    let mut known: u16 = 0x1ff;
    if rate.is_none() {
        known &= !(3 << 6);
    }
    for (i, margin) in margins.iter_mut().enumerate() {
        if known & (1 << i) == 0 {
            *margin = 0.0;
        }
    }
    let mut passed = 0u16;
    for (i, m) in margins.iter().enumerate() {
        if known & (1 << i) != 0 && (if i == 0 { *m > 0.0 } else { *m >= 0.0 }) {
            passed |= 1 << i;
        }
    }
    dst[1..3].copy_from_slice(&known.to_be_bytes());
    dst[3..5].copy_from_slice(&passed.to_be_bytes());
    for (bytes, v) in dst[5..]
        .as_chunks_mut::<8>()
        .0
        .iter_mut()
        .zip(g.into_iter().chain([rate.unwrap_or(0.0)]).chain(margins))
    {
        bytes.copy_from_slice(&v.to_be_bytes());
    }
}

fn table(data: &[u8], stride: usize, index: u32) -> NifResult<&[u8]> {
    let i = index as usize;
    if i >= data.len() / stride {
        return Err(Error::BadArg);
    }
    Ok(&data[i * stride..(i + 1) * stride])
}

#[rustler::nif(schedule = "DirtyCpu")]
fn evaluate_indexed<'a>(
    env: Env<'a>,
    states: Binary<'a>,
    sites: Binary<'a>,
    work: Binary<'a>,
) -> NifResult<Binary<'a>> {
    run(env, states, sites, work)
}

#[rustler::nif]
fn evaluate_one<'a>(
    env: Env<'a>,
    states: Binary<'a>,
    sites: Binary<'a>,
    work: Binary<'a>,
) -> NifResult<Binary<'a>> {
    if work.len() != WORK {
        return Err(Error::BadArg);
    }
    run(env, states, sites, work)
}

fn run<'a>(
    env: Env<'a>,
    states: Binary<'a>,
    sites: Binary<'a>,
    work: Binary<'a>,
) -> NifResult<Binary<'a>> {
    if !states.len().is_multiple_of(STATE)
        || !sites.len().is_multiple_of(SITE)
        || !work.len().is_multiple_of(WORK)
        || work.len() / WORK > LIMIT
        || states.len() / STATE > 2 * LIMIT
        || sites.len() / SITE > LIMIT
    {
        return Err(Error::BadArg);
    }
    let mut out = OwnedBinary::new(work.len() / WORK * OUTPUT).ok_or(Error::BadArg)?;
    for (indices, dst) in work
        .as_chunks::<WORK>()
        .0
        .iter()
        .zip(out.as_mut_slice().as_chunks_mut::<OUTPUT>().0)
    {
        let index = |i: usize| u32::from_be_bytes(indices[4 * i..4 * i + 4].try_into().unwrap());
        let prior = match index(2) {
            NONE => None,
            i => Some(table(&states, STATE, i)?),
        };
        item(
            table(&states, STATE, index(0))?,
            prior,
            table(&sites, SITE, index(1))?,
            dst,
        );
    }
    Ok(Binary::from_owned(out, env))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn floats(xs: &[f64]) -> Vec<u8> {
        xs.iter().flat_map(|x| x.to_be_bytes()).collect()
    }

    fn state(p: V, sun: V, epoch: f64) -> Vec<u8> {
        let mut values = Vec::from(p);
        values.extend(sun);
        values.extend([epoch, 1., 0., 0., 0., 1., 0., 0., 0., 1.]);
        floats(&values)
    }

    fn site() -> [f64; 20] {
        [
            1., 0., 0., 6378., 0., 0., 6378., 0.005, 1361., 400., 0.9, 0.8, 3., 0.25, 0.0001, 20.,
            88., 1., 1., 0.1,
        ]
    }

    fn result(s: &[u8], p: Option<&[u8]>, c: [f64; 20]) -> (u8, u16, u16, Vec<f64>) {
        let mut dst = [0; OUTPUT];
        item(s, p, &floats(&c), &mut dst);
        (
            dst[0],
            u16::from_be_bytes([dst[1], dst[2]]),
            u16::from_be_bytes([dst[3], dst[4]]),
            (0..9).map(|i| read(&dst[5..], 21 + i)).collect(),
        )
    }

    #[test]
    fn shadow_boundary_and_degenerate_reflection_have_independent_masks() {
        let radius: f64 = 6378.;
        for (y, lit) in [
            (radius.next_down(), false),
            (radius, true),
            (radius.next_up(), true),
        ] {
            let row = state([-200., y, 0.], [1., 0., 0.], 1.);
            let (status, k, p, m) = result(&row, None, site());
            assert_eq!(status, 0);
            assert_eq!(m[3] >= 0., lit);
            assert_eq!(p & 8 != 0, lit);
            assert_eq!(k & 192, 0);
        }
        let row = state([7000., 0., 0.], [1., 0., 0.], 1.);
        let (_, k, p, m) = result(&row, None, site());
        assert!(k & 16 != 0 && p & 16 == 0 && m[4] < 0.);
    }

    #[test]
    fn strict_and_inclusive_checks_at_adjacent_elevations() {
        let row = state([6800., 1200., 0.], [0., 1., 0.], 2.);
        let mut c = site();
        c[12] = 0.;
        let elevation = result(&row, None, c).3[1];
        for limit in [elevation.next_down(), elevation, elevation.next_up()] {
            c[12] = limit;
            c[13] = limit;
            let (_, _, pass, _) = result(&row, None, c);
            assert_eq!(pass & 1 != 0, elevation > limit);
            assert_eq!(pass & 2 != 0, elevation >= limit);
        }
    }

    #[test]
    fn item_errors_clear_all_output_and_distinguish_prior() {
        let good = state([6900., 0., 0.], [0., 1., 0.], 2.);
        let bad = state([0.; 3], [0., 1., 0.], 1.);
        for (s, p, status) in [
            (&bad, None, 1),
            (&good, Some(bad.as_slice()), 2),
            (&good, Some(good.as_slice()), 2),
        ] {
            let (actual, k, b, m) = result(s, p, site());
            assert_eq!((actual, k, b), (status, 0, 0));
            assert!(m.iter().all(|n| *n == 0.));
        }
    }
}
