use crate::{unit, Vector};

type Matrix = [Vector; 3];

/// Caller limits. Curve capacity applies independently to each wheel.
#[derive(Clone, Copy, Debug)]
pub struct Capacity {
    pub wheels: usize,
    pub curve_points: usize,
}

#[derive(Clone, Copy, Debug)]
pub struct Gains {
    pub omega_n: f64,
    pub zeta: f64,
}

/// Axis and allocation row are in body coordinates. Curve pairs are
/// (absolute speed in rad/s, motoring torque in N m).
#[derive(Clone, Copy, Debug)]
pub struct Wheel<'a> {
    pub axis: Vector,
    pub allocation: Vector,
    pub capacity_nms: f64,
    pub rated_nm: f64,
    /// Zero denotes absent inertia and requires an empty curve.
    pub rotor_kg_m2: f64,
    pub curve: &'a [(f64, f64)],
}

#[derive(Clone, Copy, Debug)]
pub struct Spec<'a> {
    pub inertia_kg_m2: Matrix,
    pub period_s: f64,
    pub gains: Option<Gains>,
    pub wheels: &'a [Wheel<'a>],
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ConfigError {
    WheelCount,
    Inertia,
    Period,
    Gains,
    TrackingAxes,
    Axis(usize),
    Capacity(usize),
    Rating(usize),
    Rotor(usize),
    CurveLength(usize),
    Curve(usize),
    Allocation(usize),
}

/// A validated view. Prepared allocation rows are never replaced.
#[derive(Debug)]
pub struct Config<'a>(Spec<'a>);

impl<'a> Config<'a> {
    pub fn spec(&self) -> &Spec<'a> {
        &self.0
    }

    pub fn new(spec: Spec<'a>, capacity: Capacity) -> Result<Self, ConfigError> {
        use ConfigError::*;
        let wheels = spec.wheels;
        if wheels.len() > capacity.wheels {
            return Err(WheelCount);
        }
        if !physical(spec.inertia_kg_m2) {
            return Err(Inertia);
        }
        if !spec.period_s.is_normal() || spec.period_s < 0.0 {
            return Err(Period);
        }
        if let Some(g) = spec.gains {
            if wheels.len() < 3 {
                return Err(TrackingAxes);
            }
            if !positive(g.omega_n)
                || !positive(g.zeta)
                || g.omega_n * spec.period_s >= (4.0 * g.zeta).min(1.0 / g.zeta)
            {
                return Err(Gains);
            }
        }
        for (i, w) in wheels.iter().enumerate() {
            if !unit(&w.axis) {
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
            if w.curve.len() > capacity.curve_points || w.curve.len() == 1 {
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
        allocation(wheels)?;
        Ok(Self(spec))
    }
}

fn positive(x: f64) -> bool {
    x.is_finite() && x > 0.0
}
pub(super) fn dot(a: Vector, b: Vector) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
pub(super) fn cross([a, b, c]: Vector, [x, y, z]: Vector) -> Vector {
    [b * z - c * y, c * x - a * z, a * y - b * x]
}
fn det([a, b, c]: Matrix) -> f64 {
    dot(a, cross(b, c))
}
fn norm2([a, b, c]: Matrix) -> f64 {
    dot(a, a) + dot(b, b) + dot(c, c)
}

// Same scaled principal minors as Motion.Inertia, including planar bodies.
fn physical(j: Matrix) -> bool {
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

// Compare to the ground construction once. Testing A A⁺ against a fixed
// identity tolerance loses valid arrays near the conditioning limit.
fn allocation(wheels: &[Wheel<'_>]) -> Result<(), ConfigError> {
    use ConfigError::*;
    if wheels.len() < 3 {
        return match wheels.iter().position(|w| w.allocation != [0.0; 3]) {
            Some(i) => Err(Allocation(i)),
            None => Ok(()),
        };
    }
    let mut gram = [[0.0; 3]; 3];
    for w in wheels {
        for (row, x) in gram.iter_mut().zip(w.axis) {
            for (entry, y) in row.iter_mut().zip(w.axis) {
                *entry += x * y;
            }
        }
    }
    let [a, b, c] = gram;
    let determinant = det(gram);
    if !positive(determinant) {
        return Err(TrackingAxes);
    }
    let inv = [cross(b, c), cross(c, a), cross(a, b)].map(|r| r.map(|x| x * (1.0 / determinant)));
    let condition2 = norm2(gram) * norm2(inv);
    if !condition2.is_finite() || condition2 > 1e20 * (1.0 + 4.0 * f64::EPSILON) {
        return Err(TrackingAxes);
    }
    let basis = if let [x, y, z] = wheels {
        let [a, b, c] = [x.axis, y.axis, z.axis];
        Some(
            if [dot(a, b), dot(a, c), dot(b, c)]
                .iter()
                .all(|v| v.abs() < 1e-15)
            {
                [a, b, c]
            } else {
                let k = 1.0 / det([a, b, c]);
                [cross(b, c), cross(c, a), cross(a, b)].map(|r| r.map(|v| v * k))
            },
        )
    } else {
        None
    };
    for (i, w) in wheels.iter().enumerate() {
        let expected = match &basis {
            Some(rows) => *rows.get(i).ok_or(Allocation(i))?,
            None => inv.map(|r| dot(r, w.axis)),
        };
        for (x, y) in w.allocation.into_iter().zip(expected) {
            if !x.is_finite() || !y.is_finite() || (x - y).abs() > 2e-12 * y.abs().max(1.0) {
                return Err(Allocation(i));
            }
        }
    }
    Ok(())
}
