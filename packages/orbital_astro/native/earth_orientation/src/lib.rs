// Single-epoch series and small batches have fixed normal-scheduler bounds.
use rustler::{Binary, Error, NifResult};

// LLVM may contract sin and cos to a paired routine with different last
// bits on Darwin. Use the same separate libm operations as the BEAM.
fn sine(angle: f64) -> f64 {
    std::hint::black_box(angle).sin()
}

type Five = (f64, f64, f64, f64, f64);
type Four = (f64, f64, f64, f64);

fn row<const N: usize>(bytes: &[u8]) -> [f64; N] {
    std::array::from_fn(|i| f64::from_ne_bytes(bytes[i * 8..i * 8 + 8].try_into().unwrap()))
}

// The pinned ERFA tables arrive in summation order. Keep the two reductions
// separate and retain the rounding order of each value even when differentiating.
#[rustler::nif]
fn nutation(
    t: f64,
    lunar: Five,
    rates: Option<Five>,
    planets: (Four, Four, Five),
    ls: Binary,
    pl: Binary,
) -> NifResult<(Four, Four)> {
    if ls.len() != 678 * 88 || pl.len() != 687 * 144 {
        return Err(Error::BadArg);
    }
    let (l, lp, f, d, om) = lunar;
    let (dl, dlp, df, dd, dom) = rates.unwrap_or_default();
    let (mut p, mut e, mut dp, mut de) = (0., 0., 0., 0.);
    for bytes in ls.chunks_exact(88) {
        let [nl, nlp, nf, nd, nom, sp, spt, cp, ce, cet, se] = row(bytes);
        let a = nl * l + nlp * lp + nf * f + nd * d + nom * om;
        let (s, c) = (sine(a), a.cos());
        let ps = sp + spt * t;
        let ec = ce + cet * t;
        p = p + ps * s + cp * c;
        e = e + ec * c + se * s;
        if rates.is_some() {
            let da = nl * dl + nlp * dlp + nf * df + nd * dd + nom * dom;
            dp = dp + spt * s + (ps * c - cp * s) * da;
            de = de + cet * c + (se * c - ec * s) * da;
        }
    }
    let luni_solar = (p, e, dp, de);
    let ((l, f, d, om), (me, ve, ea, ma), (ju, sa, ur, ne, pa)) = planets;
    let pa_rate = 0.024381750 + 2. * 0.00000538691 * t;
    let (mut p, mut e, mut dp, mut de) = (0., 0., 0., 0.);
    for bytes in pl.chunks_exact(144) {
        let [nl, nf, nd, nom, nme, nve, nea, nma, nju, nsa, nur, nne, npa, sp, cp, se, ce, frequency] =
            row(bytes);
        let a = nl * l
            + nf * f
            + nd * d
            + nom * om
            + nme * me
            + nve * ve
            + nea * ea
            + nma * ma
            + nju * ju
            + nsa * sa
            + nur * ur
            + nne * ne
            + npa * pa;
        let (s, c) = (sine(a), a.cos());
        p = p + sp * s + cp * c;
        e = e + se * s + ce * c;
        if rates.is_some() {
            let da = frequency + npa * pa_rate;
            dp += (sp * c - cp * s) * da;
            de += (se * c - ce * s) * da;
        }
    }
    Ok((luni_solar, (p, e, dp, de)))
}

rustler::init!("Elixir.Orbital.Astro.EarthOrientation.Native");

type Vec3 = (f64, f64, f64);
type Matrix = (Vec3, Vec3, Vec3);

// CIO locator s + XY/2, in arcseconds and arcseconds per TT century.
#[rustler::nif]
fn locator(
    t: f64,
    lunar: Five,
    rates: Option<Five>,
    planets: Vec3,
    series: Binary,
) -> NifResult<(f64, f64)> {
    let orders = [
        (27.98e-6, 1),
        (-72574.11e-6, 4),
        (-122.68e-6, 25),
        (3808.65e-6, 3),
        (94.00e-6, 33),
    ];
    if series.len() != 66 * 80 {
        return Err(Error::BadArg);
    }
    let (l, lp, f, d, om) = lunar;
    let (ve, ea, pa) = planets;
    let (dl, dlp, df, dd, dom) = rates.unwrap_or_default();
    let mut rows = series.chunks_exact(80);
    let (mut sum, mut slope) = (15.62e-6, 0.);
    for (mut w, n) in orders {
        let mut dw = 0.;
        for bytes in rows.by_ref().take(n) {
            let [nl, nlp, nf, nd, nom, nve, nea, npa, s, c] = row(bytes);
            let a = nl * l + nlp * lp + nf * f + nd * d + nom * om + nve * ve + nea * ea + npa * pa;
            let (si, co) = (sine(a), a.cos());
            w = w + s * si + c * co;
            if rates.is_some() {
                let da = nl * dl
                    + nlp * dlp
                    + nf * df
                    + nd * dd
                    + nom * dom
                    + nve * 1021.3285546211
                    + nea * 628.3075849991
                    + npa * (0.024381750 + 2. * 0.00000538691 * t);
                dw += (s * co - c * si) * da;
            }
        }
        slope = dw + sum + t * slope;
        sum = w + t * sum;
    }
    Ok((sum, slope))
}

#[rustler::nif]
fn polar(angles: Vec3) -> Matrix {
    orbital_orientation::polar(angles)
}
#[rustler::nif]
fn celestial(angles: Vec3) -> Matrix {
    orbital_orientation::celestial(angles)
}
#[rustler::nif]
fn compose(
    cip: Vec3,
    era: f64,
    pole: Vec3,
    rates: Option<(Vec3, Four, f64, f64)>,
) -> (Matrix, Matrix, Option<Vec3>) {
    orbital_orientation::compose(cip, era, pole, rates)
}

use orbital_orientation::{rotate, Axes, Direction, Instant, Predicted};
use orbital_orientation_wire as wire;
use rustler::{Env, NewBinary};

fn integer(bytes: &[u8]) -> i64 {
    i64::from_ne_bytes(bytes[..8].try_into().unwrap())
}

type Packed<'a> = (Binary<'a>, Binary<'a>, Binary<'a>, Binary<'a>, Binary<'a>);
type Options = (u8, bool, bool, bool, bool);

fn run<'a>(
    env: Env<'a>,
    (header, cip, days, fixed, leaps): Packed<'a>,
    times: Binary,
    points: Binary,
    (scale, eme, inverse, matrices, reject): Options,
    limit: usize,
) -> NifResult<Option<Binary<'a>>> {
    let n = times.len() / 16;
    if n > limit || times.len() != n * 16 || points.len() != if matrices { 0 } else { 24 * n } {
        return Err(Error::BadArg);
    }
    let leaps = wire::leaps(&leaps).ok_or(Error::BadArg)?;
    let table = wire::table(&header, &cip, &days).ok_or(Error::BadArg)?;
    let fixed = wire::fixed(&fixed).ok_or(Error::BadArg)?;
    // Other frame scales require the scalar resolver for this chunk.
    let Some(scale) = wire::scale(scale) else {
        return Ok(None);
    };
    let predicted = if reject {
        Predicted::Reject
    } else {
        Predicted::Accept
    };
    let axes = if eme { Axes::Eme2000 } else { Axes::Gcrf };
    let direction = if inverse {
        Direction::Inverse
    } else {
        Direction::Forward
    };
    let width = if matrices { 72 } else { 24 };
    let mut output = NewBinary::new(env, n * width);
    for (i, (t, out)) in times
        .chunks_exact(16)
        .zip(output.as_mut_slice().chunks_exact_mut(width))
        .enumerate()
    {
        let epoch = Instant {
            sec: integer(t),
            fs: integer(&t[8..]),
        };
        let Ok(resolved) = table.resolve(epoch, scale, fixed, &leaps, predicted) else {
            return Ok(None);
        };
        let Ok(m) = table.matrix(resolved, axes, direction) else {
            return Ok(None);
        };
        if matrices {
            for (dst, v) in out.chunks_exact_mut(8).zip(m.into_iter().flatten()) {
                dst.copy_from_slice(&v.to_ne_bytes())
            }
        } else {
            let v = rotate(m, row(&points[i * 24..]));
            for (dst, x) in out.chunks_exact_mut(8).zip(v) {
                if !x.is_finite() {
                    return Ok(None);
                }
                dst.copy_from_slice(&x.to_ne_bytes())
            }
        }
    }
    Ok(Some(output.into()))
}
#[rustler::nif]
fn small<'a>(
    env: Env<'a>,
    data: Packed<'a>,
    times: Binary,
    points: Binary,
    opts: Options,
) -> NifResult<Option<Binary<'a>>> {
    run(env, data, times, points, opts, 128)
}
#[rustler::nif(schedule = "DirtyCpu")]
fn batch<'a>(
    env: Env<'a>,
    data: Packed<'a>,
    times: Binary,
    points: Binary,
    opts: Options,
) -> NifResult<Option<Binary<'a>>> {
    run(env, data, times, points, opts, 4096)
}

mod state;
