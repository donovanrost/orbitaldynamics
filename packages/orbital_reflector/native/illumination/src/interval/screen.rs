use crate::read;
use orbital_reflector_illumination::interval::screen::{Request, Screen};
use orbital_trajectory_nif::{decode, Handle};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};
fn numbers(dst: &mut Vec<u8>, values: &[f64]) {
    for v in values {
        dst.extend(v.to_be_bytes())
    }
}
fn emit(buf: &mut Vec<u8>, index: usize, a: f64, b: f64) {
    buf.extend((index as u32).to_be_bytes());
    numbers(buf, &[a, b]);
}
fn binary<'a>(env: Env<'a>, v: &[u8]) -> NifResult<Binary<'a>> {
    let mut out = OwnedBinary::new(v.len()).ok_or(Error::BadArg)?;
    out.copy_from_slice(v);
    Ok(out.release(env))
}
type Output<'a> = (Binary<'a>, Binary<'a>, Binary<'a>);
#[rustler::nif(schedule = "DirtyCpu")]
fn screen<'a>(
    env: Env<'a>,
    src: Handle<'a>,
    params: Binary<'a>,
    sites: Binary<'a>,
    first: usize,
) -> NifResult<Option<Output<'a>>> {
    let src = decode(src)?;
    if params.len() != 40
        || !sites.len().is_multiple_of(112)
        || sites.len() > 4096 * 112
        || first >= src.anchor_count() - 1
    {
        return Err(Error::BadArg);
    }

    let s = Screen {
        source: &src,
        omega_rad_s: read(&params, 0),
        sun_rate_rad_s: read(&params, 1),
        acceleration_km_s2: read(&params, 2),
        radius_km: read(&params, 3),
        lookback_s: read(&params, 4),
    };
    let rows = sites.as_chunks::<112>().0.iter().map(|row| Request {
        site: super::site(std::array::from_fn(|j| read(row, j))),
        start_s: read(row, 12),
        end_s: read(row, 13),
    });
    let Some(report) = s.evaluate(first, rows) else {
        return Ok(None);
    };
    let mut levels = Vec::with_capacity(report.levels.len() * 81);
    for e in report.levels {
        numbers(&mut levels, &[e.start_s, e.end_s]);
        numbers(&mut levels, &e.center_km);
        numbers(&mut levels, &[e.reach_km]);
        numbers(&mut levels, &e.fixed_sun);
        numbers(&mut levels, &[e.drift_rad]);
        levels.push(e.dark as u8);
    }
    let mut hits = Vec::with_capacity(report.hits.len() * 20);
    let mut certs = Vec::with_capacity(report.certificates.len() * 20);
    for (rows, out) in [(report.hits, &mut hits), (report.certificates, &mut certs)] {
        for r in rows {
            emit(out, r.index, r.start_s, r.end_s)
        }
    }
    Ok(Some((
        binary(env, &levels)?,
        binary(env, &hits)?,
        binary(env, &certs)?,
    )))
}
