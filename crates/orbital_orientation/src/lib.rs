//! Shared kinematic rotations and borrowed Earth orientation tables.
mod time;
use std::f64::consts::{PI, TAU};
pub use time::{Instant, Scale};
type Four = (f64, f64, f64, f64);
// LLVM may contract sin and cos to a paired routine with different last
// bits on Darwin. Use the same separate libm operations as the BEAM.
fn sine(angle: f64) -> f64 {
    std::hint::black_box(angle).sin()
}

type Vec3 = (f64, f64, f64);
type Matrix = (Vec3, Vec3, Vec3);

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

// Preserve the operation order of Table::matrix.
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

pub fn polar(angles: Vec3) -> Matrix {
    polar_axes(angles).0
}
pub fn celestial(angles: Vec3) -> Matrix {
    celestial_axes(angles).0
}

fn rotate_z((c, s): (f64, f64), (x, y, z): Vec3) -> Vec3 {
    (c * x + s * y, -s * x + c * y, z)
}

pub fn compose(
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

pub type V = [f64; 3];
pub type Rotation = [V; 3];
fn dot(a: V, b: V) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
const AS2R: f64 = PI / 648000.0;
// Rows are byte arrays, never aligned f64 references. A BEAM sub-binary
// can start on any byte. Construction checks global ordering in Elixir.
pub struct Rows<'a, const N: usize>(&'a [[[u8; 8]; N]]);
impl<'a, const N: usize> Rows<'a, N> {
    pub fn new(bytes: &'a [u8], min: usize) -> Option<Self> {
        // SAFETY: nested u8 arrays have alignment one, no padding and accept all bit patterns.
        let (prefix, rows, rest) = unsafe { bytes.align_to::<[[u8; 8]; N]>() };
        (prefix.is_empty() && rest.is_empty() && rows.len() >= min).then_some(Self(rows))
    }
    pub fn count(&self) -> usize {
        self.0.len()
    }
    pub fn time(&self, i: usize) -> f64 {
        f64::from_ne_bytes(self.0[i][0])
    }
    pub fn row(&self, i: usize) -> Option<[f64; N]> {
        let row = self.0.get(i)?.map(f64::from_ne_bytes);
        row.iter().all(|x| x.is_finite()).then_some(row)
    }
    pub fn preceding(&self, t: f64) -> Option<usize> {
        let i = self
            .0
            .partition_point(|r| f64::from_ne_bytes(r[0]) <= t)
            .checked_sub(1)?;
        let end = if i + 1 == self.0.len() {
            t == self.time(i)
        } else {
            t < self.time(i + 1)
        };
        (end && self.time(i) <= t).then_some(i)
    }
}
pub fn rotate(m: Rotation, v: V) -> V {
    m.map(|row| dot(row, v))
}
fn mul(a: Rotation, b: Rotation) -> Rotation {
    let cols = std::array::from_fn(|i| b.map(|r| r[i]));
    a.map(|r| rotate(cols, r))
}
pub fn era(t: f64, dut: f64) -> f64 {
    let day = (t / 86400.).floor();
    let f = (t - day * 86400. + dut) / 86400. + 0.5;
    let days = day - 0.5 + f;
    let angle = (TAU * (0.5 + f % 1. + 0.7790572732640 + 0.00273781191135448 * days)) % TAU;
    if angle < 0. {
        angle + TAU
    } else {
        angle
    }
}
fn tai(d: &[f64; 10]) -> f64 {
    d[0] + d[1]
}
pub struct Table<'a> {
    header: [f64; 12],
    cip: Rows<'a, 3>,
    corrections: Option<([f64; 2], Rows<'a, 3>)>,
    days: Option<Rows<'a, 10>>,
}
impl<'a> Table<'a> {
    pub fn new(h: &'a [u8], c: &'a [u8], d: &'a [u8]) -> Option<Self> {
        if h.len() < 96 {
            return None;
        }
        let (h, extra) = h.split_at(96);
        let header = Rows::new(h, 1)?.row(0)?;
        let corrections = if extra.is_empty() {
            None
        } else {
            let (meta, data) = extra.split_at_checked(16)?;
            let grid: [f64; 2] = Rows::new(meta, 1)?.row(0)?;
            if grid[1] <= 0. {
                return None;
            }
            Some((grid, Rows::new(data, 6)?))
        };
        if header[2] <= 0. || header[0] > header[1] {
            return None;
        }
        Some(Self {
            header,
            corrections,
            cip: Rows::new(c, 6)?,
            days: if d.is_empty() {
                None
            } else {
                Some(Rows::new(d, 1)?)
            },
        })
    }
    fn pole(&self, tt: f64) -> Option<V> {
        let [first, last, step, ..] = self.header;
        if tt < first || tt > last {
            return None;
        }
        Self::interpolate(&self.cip, tt, first, step)
    }
    fn interpolate(rows: &Rows<'_, 3>, tt: f64, first: f64, step: f64) -> Option<V> {
        let index = (tt / step).floor();
        let u = index - (first / step).floor();
        if u < 0. {
            return None;
        }
        let k = u as usize;
        let f = (tt - index * step) / step;
        let w = [
            -(f + 1.) * f * (f - 1.) * (f - 2.) * (f - 3.) / 120.,
            (f + 2.) * f * (f - 1.) * (f - 2.) * (f - 3.) / 24.,
            -(f + 2.) * (f + 1.) * (f - 1.) * (f - 2.) * (f - 3.) / 12.,
            (f + 2.) * (f + 1.) * f * (f - 2.) * (f - 3.) / 12.,
            -(f + 2.) * (f + 1.) * f * (f - 1.) * (f - 3.) / 24.,
            (f + 2.) * (f + 1.) * f * (f - 1.) * (f - 2.) / 120.,
        ];
        let knots = rows.0.get(k..k.checked_add(6)?)?;
        Some(std::array::from_fn(|j| {
            knots
                .iter()
                .zip(w)
                .fold(0., |sum, (r, v)| sum + v * f64::from_ne_bytes(r[j]))
        }))
    }
    pub fn daily(&self, sec: i64, fs: i64, time: f64, reject: bool) -> Option<(i64, [f64; 5])> {
        let days = self.days.as_ref()?;
        let i = days
            .0
            .partition_point(|r| f64::from_ne_bytes(r[0]) + f64::from_ne_bytes(r[1]) <= sec as f64)
            .checked_sub(1)?;
        let a = days.row(i)?;
        let node = sec as f64 == tai(&a) && fs == 0;
        // First flag carries cubic (bit 0) and disallowed node/interval (bits 1,2).
        if reject && a[7] as u8 & (if node { 2 } else { 4 }) != 0 {
            return None;
        }
        let tt = time + 32.184;
        let [ut, xp, yp, dx, dy] = if node {
            [a[2], a[3], a[4], a[5], a[6]]
        } else {
            let b = days.row(i + 1)?;
            let x = time - tai(&a);
            let v = tai(&b) - tai(&a);
            if v <= 0. {
                return None;
            }
            let f = x / v;
            let weights = if i > 0 && i + 2 < days.0.len() {
                let prev = days.row(i - 1)?;
                let next = days.row(i + 2)?;
                let u = tai(&prev) - tai(&a);
                let z = tai(&next) - tai(&a);
                if !(u < 0. && z > v) {
                    return None;
                }
                Some((
                    prev,
                    next,
                    [
                        x * (x - v) * (x - z) / (u * (u - v) * (u - z)),
                        (x - u) * (x - v) * (x - z) / (-u * v * z),
                        (x - u) * x * (x - z) / ((v - u) * v * (v - z)),
                        (x - u) * x * (x - v) / ((z - u) * z * (z - v)),
                    ],
                ))
            } else {
                None
            };
            std::array::from_fn(|j| {
                let k = j + 2;
                match weights {
                    Some((prev, next, w)) if a[[7, 8, 8, 9, 9][j]] as u8 & 1 == 1 => {
                        w[0] * prev[k] + w[1] * a[k] + w[2] * b[k] + w[3] * next[k]
                    }
                    _ => a[k] + f * (b[k] - a[k]),
                }
            })
        };
        let [cx, cy, cu] = match &self.corrections {
            Some(([first, h], rows)) => Self::interpolate(rows, tt, *first, *h)?,
            None => [0.; 3],
        };
        let xp = xp + cx;
        let yp = yp + cy;
        let dut = ut + a[1] + cu;
        if dut.abs() >= 0.9 {
            return None;
        }

        Some((
            a[1] as i64,
            [
                dut,
                xp * AS2R,
                yp * AS2R,
                dx * (AS2R / 1000.),
                dy * (AS2R / 1000.),
            ],
        ))
    }
    /// Celestial and polar factors for sequential position rotation.
    pub fn factors(
        &self,
        tt: f64,
        angle: f64,
        [_, xp, yp, dx, dy]: [f64; 5],
        eme: bool,
    ) -> Option<(Rotation, Rotation)> {
        let [x, y, s] = self.pole(tt)?;
        let (x, y) = (x + dx, y + dy);
        if x * x + y * y >= 1. {
            return None;
        }
        let (q, w, _) = compose(
            (x, y, s),
            angle,
            (xp, yp, -47e-6 * AS2R * (tt / 3155760000.)),
            None,
        );
        let rows = |m: Matrix| [m.0.into(), m.1.into(), m.2.into()];
        // The forward tree applies bias before polar motion. In the
        // inverse tree the complete ITRF edge is inverted before bias.
        let (w, q) = (rows(w), rows(q));
        let q = if eme { mul(q, self.bias()) } else { q };
        Some((q, w))
    }
    fn bias(&self) -> Rotation {
        std::array::from_fn(|j| std::array::from_fn(|k| self.header[3 + 3 * j + k]))
    }
    pub fn matrix(
        &self,
        tt: f64,
        angle: f64,
        parameters: [f64; 5],
        eme: bool,
        inverse: bool,
    ) -> Option<Rotation> {
        let (q, w) = self.factors(tt, angle, parameters, eme && !inverse)?;
        let mut m = mul(w, q);
        if eme && inverse {
            m = mul(m, self.bias());
        }
        let m = if inverse {
            std::array::from_fn(|j| std::array::from_fn(|k| m[k][j]))
        } else {
            m
        };
        m.iter().flatten().all(|x| x.is_finite()).then_some(m)
    }
    pub fn orientation(&self, t: f64) -> Option<Rotation> {
        let days = self.days.as_ref()?;
        let a = days.row(days.preceding(t)?)?;
        let time = t + a[1];
        let (_, p) = self.daily(
            time.floor() as i64,
            i64::from(time.fract() != 0.),
            time,
            false,
        )?;
        self.matrix(time + 32.184, era(t, p[0]), p, true, false)
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn era_matches_model_at_adjacent_seconds_projections() {
        // Model.era(t, 0.12345), including adjacent f64s at a modern epoch.
        for (t, expected) in [
            (-1., 4.894897293788437),
            (0., 4.894970214939905),
            (800000000., 2.440566708314684),
            (800000000.0000001, 2.4405667083234093),
        ] {
            assert_eq!(super::era(t, 0.12345), expected);
        }
    }
}
