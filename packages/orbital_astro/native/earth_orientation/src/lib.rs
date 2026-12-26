// One epoch per call. The fixed row counts also bound work on the normal scheduler.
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

fn turn((c, s): (f64, f64), (a, b, last): Matrix) -> Matrix {
    (
        (c * a.0 + s * b.0, c * a.1 + s * b.1, c * a.2 + s * b.2),
        (-s * a.0 + c * b.0, -s * a.1 + c * b.1, -s * a.2 + c * b.2),
        last,
    )
}

fn axial(angle: f64) -> (f64, f64) {
    (angle.cos(), sine(angle))
}

// Preserve the operation order of the packed position sampler in timeline.rs.
fn celestial_axes((x, y, s): Vec3) -> (Matrix, (f64, f64), f64, f64) {
    let z = (1. - x * x - y * y).sqrt();
    let a = 1. / (1. + z);
    let rz = axial(-s);
    let b = (
        (1. - a * x * x, -a * x * y, -x),
        (-a * x * y, 1. - a * y * y, -y),
        (x, y, 1. - a * (x * x + y * y)),
    );
    (turn(rz, b), rz, a, z)
}

// Rx(-yp) Ry(-xp) Rz(s').
fn polar_axes((xp, yp, sp): Vec3) -> (Matrix, f64, f64) {
    let (cx, sx) = axial(xp);
    let (cy, sy) = axial(yp);
    let (c, s) = axial(sp);
    (
        (
            (cx * c, cx * s, sx),
            (sy * sx * c - cy * s, sy * sx * s + cy * c, -sy * cx),
            (-cy * sx * c - sy * s, -cy * sx * s + sy * c, cy * cx),
        ),
        cy,
        sy,
    )
}

#[rustler::nif]
fn polar(angles: Vec3) -> Matrix {
    polar_axes(angles).0
}
#[rustler::nif]
fn celestial(angles: Vec3) -> Matrix {
    celestial_axes(angles).0
}

fn rotate_z((c, s): (f64, f64), (x, y, z): Vec3) -> Vec3 {
    (c * x + s * y, -s * x + c * y, z)
}

#[rustler::nif]
fn compose(
    cip: Vec3,
    era: f64,
    pole: Vec3,
    rates: Option<(Vec3, Four, f64, f64)>,
) -> (Matrix, Matrix, Option<Vec3>) {
    let (q, rz, a, z) = celestial_axes(cip);
    let r = axial(era);
    let (w, cy, sy) = polar_axes(pole);
    let omega = rates.map(|((vx, vy, ds), (xp, yp, ox, oy), spin, sp_rate)| {
        // B' B^T = -[omega]x. Project the pole derivative, then compose
        // the CIO, Earth spin and polar axis rates in terrestrial axes.
        let (x, y, _) = cip;
        let (dx, dy) = (vx + ox, vy + oy);
        let radial = (x * dx + y * dy) * a / z;
        let qdot = rotate_z(
            rz,
            (
                -dy - y * radial,
                dx + x * radial,
                a * (y * dx - x * dy) - ds,
            ),
        );
        let (i, j, k) = rotate_z(r, qdot);
        let dot = |(u, v, b): Vec3| u * i + v * j + b * (k + spin + sp_rate);
        (dot(w.0) - yp, dot(w.1) - xp * cy, dot(w.2) - xp * sy)
    });
    (turn(r, q), w, omega)
}
