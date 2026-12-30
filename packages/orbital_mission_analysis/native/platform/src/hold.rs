//! ABI 11 fixed-attitude replay. Inputs and diagnostic doubles are native-endian.
use orbital_mission_analysis_hold::limb::{Hold, Rule, Skip, Status, MAX_TICKS};
use orbital_trajectory::OrbitSample;
use orbital_trajectory_nif::reconstruction;
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};
type V = [f64; 3];
fn status(s: Status) -> u8 {
    match s {
        Status::Supported => 0,
        Status::Violated => 1,
        Status::Replay => 2,
    }
}
const ANCHOR: usize = 56;
const ROW: usize = 42;
fn read(b: &[u8], i: usize) -> f64 {
    f64::from_ne_bytes(b[8 * i..8 * i + 8].try_into().unwrap())
}
fn vector(b: &[u8], i: usize) -> V {
    [read(b, i), read(b, i + 1), read(b, i + 2)]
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
    rows: Option<&mut [u8]>,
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

    let hold = Hold {
        start_s: start,
        step_s: step,
        count,
        model,
        radius_km: read(params, 2),
        axis: vector(params, 3),
        low_deg: read(params, 6),
        high_deg: read(params, 7),
        rule: match verdict {
            0 => Rule::Absent,
            1 => Rule::Proved,
            _ => Rule::Unknown,
        },
    };
    let source = anchors
        .as_chunks::<ANCHOR>()
        .0
        .iter()
        .map(|row| OrbitSample::from(std::array::from_fn(|i| read(row, i))));
    let outcome = if let Some(output) = rows {
        let mut chunks = output.as_chunks_mut::<ROW>().0.iter_mut();
        hold.diagnostics(source, |d| {
            let row = chunks.next().unwrap();
            row[0] = status(d.status);
            row[1] = verdict;
            let r = d.position_km;
            for (dst, x) in row[2..].as_chunks_mut::<8>().0.iter_mut().zip([
                r[0],
                r[1],
                r[2],
                d.lower_margin_deg,
                d.upper_margin_deg,
            ]) {
                dst.copy_from_slice(&x.to_ne_bytes())
            }
        })
    } else {
        hold.check(source, (stride != 0).then_some(Skip { offset, stride }))
    }
    .map_err(|_| Error::BadArg)?;
    Ok((outcome.index, status(outcome.status)))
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

#[test]
fn limb_codes_and_invalid_requests() {
    assert_eq!(
        [Status::Supported, Status::Violated, Status::Replay].map(status),
        [0, 1, 2]
    );
    let mut params = [0; 65];
    params[64] = 1;
    for (n, step, count, verdict, skip) in [
        (ANCHOR, 1., 0, 0, (0, 0)),
        (ANCHOR, 1., 1, 0, (2, 2)),
        (0, 1., 1, 0, (0, 0)),
        (ANCHOR, 0., 1, 0, (0, 0)),
        (ANCHOR, 1., 1, 3, (0, 0)),
    ] {
        assert!(matches!(
            scan(
                &[0; ANCHOR][..n],
                &params,
                0.,
                step,
                count,
                verdict,
                skip,
                None
            ),
            Err(Error::BadArg)
        ));
    }
}
