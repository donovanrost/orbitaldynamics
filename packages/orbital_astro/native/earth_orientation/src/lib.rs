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

use orbital_orientation::{era, rotate, Table};
use rustler::{Env, NewBinary};

const UNIT: i64 = 1_000_000_000_000_000;
#[derive(Clone, Copy)]
struct Instant {
    sec: i64,
    fs: i64,
}
impl Instant {
    fn add(self, seconds: i64, fraction: i64) -> Self {
        let fs = self.fs + fraction;
        Self {
            sec: self.sec + seconds + fs.div_euclid(UNIT),
            fs: fs.rem_euclid(UNIT),
        }
    }
    fn project(self) -> f64 {
        if self.sec < 0 && self.fs > 0 {
            (self.sec + 1) as f64 + (self.fs - UNIT) as f64 / UNIT as f64
        } else {
            self.sec as f64 + self.fs as f64 / UNIT as f64
        }
    }
}

fn integer(bytes: &[u8]) -> i64 {
    i64::from_ne_bytes(bytes[..8].try_into().unwrap())
}

// Rows in reverse date order, supplied by the selected leap publication.
// Historical UTC and unrepresentable civil instants use the scalar resolver.
fn offset(entries: &[u8], sec: i64, utc: bool) -> Option<i64> {
    let mut next = None;
    for r in entries.chunks_exact(24) {
        let start = integer(&r[if utc { 0 } else { 8 }..]);
        let d = integer(&r[16..]);
        if d.unsigned_abs() > 86400 {
            return None;
        }
        if sec >= start {
            if let Some((limit, after)) = next {
                if sec == limit - 1 && (if utc { d > after } else { d < after }) {
                    return None;
                }
            }
            return Some(d);
        }
        next = Some((start, d));
    }
    None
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
    if n > limit
        || times.len() != n * 16
        || points.len() != if matrices { 0 } else { 24 * n }
        || leaps.len() % 24 != 0
        || leaps.len() > 24000
    {
        return Err(Error::BadArg);
    }
    let table = Table::new(&header, &cip, &days).ok_or(Error::BadArg)?;
    let fixed = match fixed.len() {
        0 => None,
        40 => Some(row::<5>(&fixed)),
        _ => return Err(Error::BadArg),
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
        if !(0..UNIT).contains(&epoch.fs) || epoch.sec.unsigned_abs() > 1 << 52 {
            return Ok(None);
        }
        let utc = scale == 0;
        let tai = match scale {
            0 => {
                let Some(d) = offset(&leaps, epoch.sec, true) else {
                    return Ok(None);
                };
                epoch.add(d, 0)
            }
            1 => epoch,
            2 => epoch.add(-32, -184_000_000_000_000),
            _ => return Ok(None),
        };
        let tt = tai.add(32, 184_000_000_000_000).project();
        let (d, p) = if let Some(p) = fixed {
            let d = if utc {
                0
            } else {
                let Some(d) = offset(&leaps, tai.sec, false) else {
                    return Ok(None);
                };
                d
            };
            (d, p)
        } else {
            let Some(pair) = table.daily(tai.sec, tai.fs, tai.project(), reject) else {
                return Ok(None);
            };
            pair
        };
        if d.unsigned_abs() > 86400 || !p[0].is_finite() || p[0].abs() >= 0.9 {
            return Ok(None);
        }
        let angle = if utc {
            era(epoch.project(), p[0])
        } else {
            let ut1 = tai.add(-d, (p[0] * UNIT as f64).round() as i64);
            era(ut1.project(), 0.)
        };
        let Some(m) = table.matrix(tt, angle, p, eme, inverse) else {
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
