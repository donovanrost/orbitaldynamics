#![no_std]
#![forbid(unsafe_code)]
//! Borrowed reaction-wheel hardware and allocation in stable rotor order.
//! These raw inputs carry no gains, state or execution limits. Consumers
//! choose when to apply each validation step and how to prepare the data.
use orbital_foundation_rotation::Vector3;
type Matrix = [[f64; 3]; 3];

/// Locked inertia about the centre of mass in body axes, and ordered rotors.
#[derive(Clone, Copy, Debug)]
pub struct Vehicle<'a> {
    pub inertia_kg_m2: Matrix,
    pub wheels: &'a [Wheel<'a>],
}

/// Rows map body momentum into axial wheel momentum. Positive rotor
/// torque gives a negative body reaction along the corresponding axis.
#[derive(Clone, Copy, Debug)]
pub struct Allocation<'a> {
    pub rows_body: &'a [Vector3],
}

/// Positive unit spin axis in body coordinates. Curve pairs are
/// (absolute speed in rad/s, motoring torque in N m).
#[derive(Clone, Copy, Debug)]
pub struct Wheel<'a> {
    pub axis_body: Vector3,
    pub capacity_nms: f64,
    pub rated_nm: f64,
    /// Zero denotes absent inertia and requires an empty curve.
    pub rotor_kg_m2: f64,
    pub curve: &'a [(f64, f64)],
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    TrackingAxes,
    Axis(usize),
    Capacity(usize),
    Rating(usize),
    Rotor(usize),
    CurveLength(usize),
    Curve(usize),
    Allocation(usize),
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::TrackingAxes => f.write_str("invalid tracking axes"),
            Self::Axis(i) => write!(f, "invalid axis for wheel {i}"),
            Self::Capacity(i) => write!(f, "invalid capacity for wheel {i}"),
            Self::Rating(i) => write!(f, "invalid rating for wheel {i}"),
            Self::Rotor(i) => write!(f, "invalid rotor inertia for wheel {i}"),
            Self::CurveLength(i) => write!(f, "invalid curve length for wheel {i}"),
            Self::Curve(i) => write!(f, "invalid torque curve for wheel {i}"),
            Self::Allocation(i) => write!(f, "invalid allocation for wheel {i}"),
        }
    }
}

impl core::error::Error for Error {}

/// Validate hardware in order, with a caller-supplied per-rotor curve bound.
#[inline]
pub fn check_wheels(wheels: &[Wheel<'_>], curve_points: usize) -> Result<(), Error> {
    use Error::*;
    for (i, w) in wheels.iter().enumerate() {
        let unit = (w.axis_body.0.iter().map(|x| x * x).sum::<f64>() - 1.0).abs() <= 2e-12;
        if !unit {
            return Err(Axis(i));
        }
        if !positive(w.capacity_nms) {
            return Err(Capacity(i));
        }
        if !positive(w.rated_nm) {
            return Err(Rating(i));
        }
        if !w.rotor_kg_m2.is_finite() || w.rotor_kg_m2 < 0.0 {
            return Err(Rotor(i));
        }
        if w.curve.len() > curve_points || w.curve.len() == 1 {
            return Err(CurveLength(i));
        }
        if let (Some(first), Some(last)) = (w.curve.first(), w.curve.last()) {
            if w.rotor_kg_m2 == 0.0
                || first.0 != 0.0
                || last.0 * w.rotor_kg_m2 < w.capacity_nms * (1.0 - 1e-14)
                || w.curve
                    .iter()
                    .any(|&(x, y)| !x.is_finite() || !y.is_finite() || y < 0.0)
                || w.curve
                    .windows(2)
                    .any(|p| p[0].0 >= p[1].0 || p[0].1 < p[1].1)
            {
                return Err(Curve(i));
            }
        }
    }

    Ok(())
}
fn positive(x: f64) -> bool {
    x.is_finite() && x > 0.0
}
fn det([a, b, c]: Matrix) -> f64 {
    Vector3(a).dot(Vector3(b).cross(Vector3(c)))
}
fn norm2([a, b, c]: Matrix) -> f64 {
    Vector3(a).dot(Vector3(a)) + Vector3(b).dot(Vector3(b)) + Vector3(c).dot(Vector3(c))
}

/// Exact symmetry and the scaled principal minors of Motion.Inertia, including planar bodies.
#[inline]
pub fn physical(j: Matrix) -> bool {
    if !j.iter().flatten().all(|x| x.is_finite())
        || j[0][1] != j[1][0]
        || j[0][2] != j[2][0]
        || j[1][2] != j[2][1]
    {
        return false;
    }
    let scale = j[0][0].max(j[1][1]).max(j[2][2]);
    if scale <= 0.0 {
        return false;
    }
    let m = j.map(|r| r.map(|x| x * (1.0 / scale)));
    let [[a, d, e], [_, b, f], [_, _, c]] = m;
    if !(a > 0.0 && a * b > d * d && det(m) > 0.0) {
        return false;
    }
    let t = (a + b + c) / 2.0;
    let (p, q, r) = (t - a, t - b, t - c);
    [
        p,
        q,
        r,
        p * q - d * d,
        p * r - e * e,
        q * r - f * f,
        det([[p, -d, -e], [-d, q, -f], [-e, -f, r]]),
    ]
    .iter()
    .all(|&v| v >= -1e-12)
}

/// Check supplied rows against the ordered unit axes after [check_wheels].
/// Below three wheels every row must be zero. Compare to the ground construction
/// because a fixed identity tolerance on A A⁺ loses valid near-limit arrays.
#[inline]
pub fn check_allocation(wheels: &[Wheel<'_>], allocation: Allocation<'_>) -> Result<(), Error> {
    let rows = allocation.rows_body;
    use Error::*;
    if rows.len() != wheels.len() {
        return Err(Allocation(rows.len().min(wheels.len())));
    }
    if wheels.len() < 3 {
        return match rows.iter().position(|&row| row != Vector3::ZERO) {
            Some(i) => Err(Allocation(i)),
            None => Ok(()),
        };
    }
    let mut gram = [[0.0; 3]; 3];
    for w in wheels {
        for (row, x) in gram.iter_mut().zip(w.axis_body.0) {
            for (entry, y) in row.iter_mut().zip(w.axis_body.0) {
                *entry += x * y;
            }
        }
    }
    let [a, b, c] = gram.map(Vector3);
    let determinant = det(gram);
    if !positive(determinant) {
        return Err(TrackingAxes);
    }
    let inv = [b.cross(c), c.cross(a), a.cross(b)].map(|r| r.scale(1.0 / determinant).0);
    let condition2 = norm2(gram) * norm2(inv);
    if !condition2.is_finite() || condition2 > 1e20 * (1.0 + 4.0 * f64::EPSILON) {
        return Err(TrackingAxes);
    }
    let basis = if let [x, y, z] = wheels {
        let [a, b, c] = [x.axis_body, y.axis_body, z.axis_body];
        Some(
            if [a.dot(b), a.dot(c), b.dot(c)]
                .iter()
                .all(|v| v.abs() < 1e-15)
            {
                [a.0, b.0, c.0]
            } else {
                let k = 1.0 / det([a.0, b.0, c.0]);
                [b.cross(c), c.cross(a), a.cross(b)].map(|r| r.scale(k).0)
            },
        )
    } else {
        None
    };
    for (i, (w, row)) in wheels.iter().zip(rows).enumerate() {
        let expected = match &basis {
            Some(rows) => *rows.get(i).ok_or(Allocation(i))?,
            None => inv.map(|r| Vector3(r).dot(w.axis_body)),
        };
        for (x, y) in row.0.into_iter().zip(expected) {
            if !x.is_finite() || !y.is_finite() || (x - y).abs() > 2e-12 * y.abs().max(1.0) {
                return Err(Allocation(i));
            }
        }
    }
    Ok(())
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};
