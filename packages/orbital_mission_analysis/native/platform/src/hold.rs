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
use orbital_trajectory_nif::reconstruction;
fn angle(a: V, b: V) -> f64 {
    let cross = [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ];
    norm(cross).atan2(dot(a, b)) * 180.0 / PI
}

#[rustler::nif]
fn check(
    anchors: Binary,
    params: Binary,
    start: f64,
    step: f64,
    count: usize,
    verdict: u8,
    skip: (usize, usize),
) -> NifResult<(usize, u8)> {
    scan(&anchors, &params, start, step, count, verdict, skip, None)
}

#[rustler::nif]
fn diagnostics<'a>(
    env: Env<'a>,
    anchors: Binary<'a>,
    params: Binary<'a>,
    start: f64,
    step: f64,
    count: usize,
    verdict: u8,
) -> NifResult<(usize, Binary<'a>)> {
    if !(1..=MAX_TICKS).contains(&count) {
        return Err(Error::BadArg);
    }
    let mut out = OwnedBinary::new(count * ROW).ok_or(Error::BadArg)?;
    let (first, _) = scan(
        &anchors,
        &params,
        start,
        step,
        count,
        verdict,
        (0, 0),
        Some(out.as_mut_slice()),
    )?;
    Ok((first, Binary::from_owned(out, env)))
}

#[allow(clippy::too_many_arguments)]
fn scan(
    anchors: &[u8],
    params: &[u8],
    start: f64,
    step: f64,
    count: usize,
    verdict: u8,
    (offset, stride): (usize, usize),
    mut rows: Option<&mut [u8]>,
) -> NifResult<(usize, u8)> {
    if !(1..=MAX_TICKS).contains(&count)
        || !((stride == 0 && offset == 0) || ((2..=20).contains(&stride) && offset < stride))
        || anchors.is_empty()
        || !anchors.len().is_multiple_of(ANCHOR)
        || anchors.len() > ANCHOR * (MAX_TICKS + 2)
        || params.len() != 65
        || verdict > 2
        || !start.is_finite()
        || !(step > 0.0 && step.is_finite())
    {
        return Err(Error::BadArg);
    }
    let mu = read(params, 0);
    let zonal = read(params, 1);
    let model = reconstruction((params[64], mu, zonal)).ok_or(Error::BadArg)?;
    let radius = read(params, 2);
    let axis = vector(params, 3);
    let low = read(params, 6);
    let high = read(params, 7);
    let mut source = anchors;
    let mut first = (count, 0);
    let mut next_skip = if stride == 0 { count } else { offset };
    for i in 0..count {
        if i == next_skip {
            next_skip += stride;
            continue;
        }
        let t = start + (i as f64) * step;
        while source.len() > ANCHOR && read(&source[ANCHOR..], 0) <= t {
            source = &source[ANCHOR..];
        }
        let h = t - read(source, 0);
        let r = model
            .position(std::array::from_fn(|j| read(source, j)).into(), t, || {
                (source.len() > ANCHOR).then(|| std::array::from_fn(|j| read(source, j + 7)).into())
            })
            // A rounded slice may miss a cubic bracket. A zero radius
            // requests scalar review and leaves zero diagnostic coordinates.
            .unwrap_or([0.0; 3]);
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
        // 0 supported, 1 violated, 2 replay. Extra rule: 0 absent, 1 proved, 2 unknown.
        if first.0 == count && (code != 0 || verdict == 2) {
            first = (i, if verdict == 2 { 2 } else { code });
            if rows.is_none() {
                return Ok(first);
            }
        }
        let Some(output) = rows.as_deref_mut() else {
            continue;
        };
        let row = &mut output[i * ROW..(i + 1) * ROW];
        row[0] = code;
        row[1] = verdict;
        for (dst, x) in row[2..]
            .as_chunks_mut::<8>()
            .0
            .iter_mut()
            .zip([r[0], r[1], r[2], lo, hi])
        {
            dst.copy_from_slice(&x.to_ne_bytes());
        }
    }
    Ok(first)
}

#[test]
fn missing_cubic_bracket_requests_scalar_review() {
    let anchors: Vec<_> = [1.0_f64, 2.0]
        .into_iter()
        .flat_map(|t| [t, 7000., 0., 0., 0., 7., 0.])
        .flat_map(f64::to_ne_bytes)
        .collect();
    let mut params: Vec<_> = [0., 0., 6378., 0., 1., 0., -180., 180.]
        .into_iter()
        .flat_map(f64::to_ne_bytes)
        .collect();
    params.push(1);
    for t in [1.0_f64.next_down(), 2.0_f64.next_up()] {
        let mut row = [255; ROW];
        assert!(matches!(
            scan(&anchors, &params, t, 1., 1, 0, (0, 0), Some(&mut row)),
            Ok((0, 2))
        ));
        assert_eq!(row[0], 2);
        assert!(row[1..].iter().all(|x| *x == 0));
    }
}

#[test]
fn replay_preserves_zonal_diagnostic_coordinates() {
    let mut params: Vec<_> = [398600.4418_f64, 0., 6378., 0., 1., 0., -180., 180.]
        .into_iter()
        .flat_map(f64::to_ne_bytes)
        .collect();
    params.push(0);
    for (start, x) in [(0., 7000.), (2., f64::NAN)] {
        let anchors: Vec<_> = [1., x, 0., 0., 0., 7., 0.]
            .into_iter()
            .flat_map(f64::to_ne_bytes)
            .collect();
        let mut row = [0; ROW];
        assert!(matches!(
            scan(&anchors, &params, start, 1., 1, 0, (0, 0), Some(&mut row)),
            Ok((0, 2))
        ));
        let actual = read(&row[2..], 0);
        if x.is_nan() {
            assert!(actual.is_nan())
        } else {
            assert_eq!(actual, x)
        }
    }
}
