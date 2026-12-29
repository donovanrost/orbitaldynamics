//! Spatial derivatives of an active, mounted pointing frame.
use crate::math::*;
use rustler::types::list::ListIterator;

type Raw = (Triple, Option<Triple>, Option<Triple>);
type Pair = (Raw, Raw);
type Rotation = (f64, f64, f64, f64);
type Pose = (Rotation, Option<Triple>, Option<Triple>);

#[derive(rustler::NifUnitEnum)]
enum Reason {
    PointingDirectionUndefined,
    MissingDirectionRate,
    MissingDirectionAcceleration,
    RollReferenceSingular,
    NumericalRange,
    InvalidGeometry,
}

fn triple(V([x, y, z]): V) -> Triple {
    (x, y, z)
}

struct Direction {
    u: V,
    rate: V,
    accel: V,
}

fn direction((p, dp, ddp): Raw, order: u8) -> Result<Direction, Reason> {
    let p = v(p);
    let n = norm(p);
    if n < 1e-12 {
        return Err(Reason::PointingDirectionUndefined);
    }
    let u = p.scale(1. / n);
    let mut d = Direction {
        u,
        rate: ZERO,
        accel: ZERO,
    };
    if order > 0 {
        let dp = v(dp.ok_or(Reason::MissingDirectionRate)?);
        let speed = dp.dot(u);
        d.rate = (dp - u.scale(speed)).scale(1. / n);
        if order == 2 {
            // Twice differentiate p = n u, with u · ü = -|u'|².
            let ddp = v(ddp.ok_or(Reason::MissingDirectionAcceleration)?);
            let tangential = (ddp - u.scale(u.dot(ddp))) - d.rate.scale(2. * speed);
            d.accel = tangential.scale(1. / n) - u.scale(d.rate.dot(d.rate));
        }
    }
    Ok(d)
}

#[rustler::nif]
fn bisector(a: Raw, b: Raw, order: u8) -> Result<Raw, Reason> {
    let a = direction(a, order)?;
    let b = direction(b, order)?;
    Ok((
        triple(a.u + b.u),
        (order > 0).then(|| triple(a.rate + b.rate)),
        (order == 2).then(|| triple(a.accel + b.accel)),
    ))
}

// Same dominant-diagonal branches and normalization as Quaternion.from_axes.
fn from_axes(V([a, d, g]): V, V([b, e, h]): V, V([c, f, i]): V) -> Q {
    let trace = a + e + i;
    let q = if trace > 0. {
        let s = 2. * (trace + 1.).sqrt();
        [s / 4., (h - f) / s, (c - g) / s, (d - b) / s]
    } else if a > e && a > i {
        let s = 2. * (1. + a - e - i).sqrt();
        [(h - f) / s, s / 4., (b + d) / s, (c + g) / s]
    } else if e > i {
        let s = 2. * (1. + e - a - i).sqrt();
        [(c - g) / s, (b + d) / s, s / 4., (f + h) / s]
    } else {
        let s = 2. * (1. + i - a - e).sqrt();
        [(d - b) / s, (c + g) / s, (f + h) / s, s / 4.]
    };
    Q(q).normalize_with(f64::sqrt).0
}

fn resolve((primary, secondary): Pair, mount: Rotation, order: u8) -> Result<Pose, Reason> {
    let Direction {
        u: z,
        rate: dz,
        accel: ddz,
    } = direction(primary, order)?;
    let Direction {
        u: r,
        rate: dr,
        accel: ddr,
    } = direction(secondary, order)?;
    let c = z.dot(r);
    let projection = r - z.scale(c);
    let s = norm(projection);
    if s < 1e-8 {
        return Err(Reason::RollReferenceSingular);
    }
    let x = projection.scale(1. / s);
    let y = z.cross(x);
    let Q([a, b, cq, d]) = from_axes(x, y, z)
        .product(Q([mount.0, mount.1, mount.2, mount.3]))
        .normalize_with(f64::sqrt)
        .0;
    let q = (a, b, cq, d);
    let mut rate = ZERO;
    let mut accel = ZERO;
    const DEG: f64 = 180. / std::f64::consts::PI;
    if order > 0 {
        let roll = (y.dot(dr) - c * y.dot(dz)) / s;
        let w = z.cross(dz) + z.scale(roll);
        rate = w.scale(DEG);
        if order == 2 {
            // Project the second derivative of s x = r - c z onto y.
            let dc = dz.dot(r) + z.dot(dr);
            let ds = x.dot(dr) - c * x.dot(dz);
            let droll = (y.dot(ddr) - c * y.dot(ddz) - 2. * dc * y.dot(dz) - 2. * ds * roll) / s
                - w.dot(x) * w.dot(y);
            accel = (z.cross(ddz) + (z.scale(droll) + dz.scale(roll))).scale(DEG);
        }
    }
    if ![a, b, cq, d]
        .iter()
        .chain(&rate.0)
        .chain(&accel.0)
        .all(|v| v.is_finite())
    {
        return Err(Reason::NumericalRange);
    }
    Ok((
        q,
        (order > 0).then(|| triple(rate)),
        (order == 2).then(|| triple(accel)),
    ))
}

#[rustler::nif]
fn pointing(pair: Pair, mount: Rotation, order: u8) -> Result<Pose, Reason> {
    resolve(pair, mount, order)
}

#[rustler::nif]
fn pointing_many(rows: ListIterator, mount: Rotation) -> Result<Vec<Pose>, Reason> {
    let mut poses = Vec::new();
    for row in rows {
        if poses.len() == 128 {
            return Err(Reason::InvalidGeometry);
        }
        poses.push(resolve(
            row.decode().map_err(|_| Reason::InvalidGeometry)?,
            mount,
            2,
        )?);
    }
    Ok(poses)
}
