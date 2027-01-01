//! Shared kinematic rotations and borrowed Earth orientation tables.
mod teme;
mod time;
use std::f64::consts::{PI, TAU};
mod state;
pub use state::*;
pub use time::{Epoch, Instant, Leap, Leaps, Scale};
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
mod rows;
pub use rows::*;

#[inline]
pub fn rotate(m: Rotation, v: V) -> V {
    m.map(|row| dot(row, v))
}
fn mul(a: Rotation, b: Rotation) -> Rotation {
    // Keep the fixed three-row products visible to the optimizer even
    // when embedded in a complete ground report.
    let cols = state::transpose(b);
    [rotate(cols, a[0]), rotate(cols, a[1]), rotate(cols, a[2])]
}
fn spin(ut1_rate: f64) -> f64 {
    7.292115146706979e-5 * (1. + ut1_rate)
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
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InputError {
    PoleGrid,
    PoleSpan,
    Bias,
    CorrectionGrid,
    EmptyDays,
    InvalidUtc(usize),
    InvalidTai(usize),
    /// Daily keys ascend and leap starts descend. Indices are zero based.
    UtcOrder(usize),
    TaiOrder(usize),
    LeapOffset,
    LeapOverflow,
    InconsistentLeap(usize),
}

impl core::fmt::Display for InputError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::PoleGrid => f.write_str("invalid pole grid"),
            Self::PoleSpan => f.write_str("invalid pole span"),
            Self::Bias => f.write_str("invalid orientation bias"),
            Self::CorrectionGrid => f.write_str("invalid correction grid"),
            Self::EmptyDays => f.write_str("empty day table"),
            Self::InvalidUtc(i) => write!(f, "invalid UTC at row {i}"),
            Self::InvalidTai(i) => write!(f, "invalid TAI at row {i}"),
            Self::UtcOrder(i) => write!(f, "unordered UTC at row {i}"),
            Self::TaiOrder(i) => write!(f, "unordered TAI at row {i}"),
            Self::LeapOffset => f.write_str("invalid leap offset"),
            Self::LeapOverflow => f.write_str("leap arithmetic overflow"),
            Self::InconsistentLeap(i) => write!(f, "inconsistent leap at row {i}"),
        }
    }
}

impl core::error::Error for InputError {}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum OrientationError {
    InvalidEpoch,
    InvalidOffset,
    LeapCoverage,
    CivilDiscontinuity,
    MissingDays,
    MissingRate(usize),
    DayCoverage,
    InvalidDay(usize),
    PredictedNode(usize),
    PredictedInterval(usize),
    InvalidEop,
    Ut1Range,
    PoleCoverage,
    MissingStencil,
    InvalidPole,
    NumericalRange,
}

impl core::fmt::Display for OrientationError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidEpoch => f.write_str("invalid orientation epoch"),
            Self::InvalidOffset => f.write_str("invalid time offset"),
            Self::LeapCoverage => f.write_str("outside leap table coverage"),
            Self::CivilDiscontinuity => f.write_str("discontinuous civil time"),
            Self::MissingDays => f.write_str("missing orientation days"),
            Self::MissingRate(i) => write!(f, "missing rate at row {i}"),
            Self::DayCoverage => f.write_str("outside day table coverage"),
            Self::InvalidDay(i) => write!(f, "invalid day at row {i}"),
            Self::PredictedNode(i) => write!(f, "predicted node at row {i}"),
            Self::PredictedInterval(i) => write!(f, "predicted interval at row {i}"),
            Self::InvalidEop => f.write_str("invalid Earth orientation parameters"),
            Self::Ut1Range => f.write_str("time outside UT1 range"),
            Self::PoleCoverage => f.write_str("outside pole coverage"),
            Self::MissingStencil => f.write_str("missing interpolation stencil"),
            Self::InvalidPole => f.write_str("invalid pole coordinates"),
            Self::NumericalRange => f.write_str("orientation arithmetic out of range"),
        }
    }
}

impl core::error::Error for OrientationError {}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Predicted {
    Accept,
    Reject,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Axes {
    Gcrf,
    Eme2000,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Direction {
    Forward,
    Inverse,
}

#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct Eop {
    pub ut1_minus_utc_s: f64,
    pub x_pole_rad: f64,
    pub y_pole_rad: f64,
    pub dx_rad: f64,
    pub dy_rad: f64,
}
impl Eop {
    fn finite(self) -> bool {
        [
            self.ut1_minus_utc_s,
            self.x_pole_rad,
            self.y_pole_rad,
            self.dx_rad,
            self.dy_rad,
        ]
        .into_iter()
        .all(f64::is_finite)
    }
}
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Resolved {
    pub tt_s: f64,
    pub era_rad: f64,
    pub eop: Eop,
}

pub struct Table<'a> {
    pole: Pole<'a>,
    corrections: Option<Grid<'a>>,
    days: Option<Days<'a>>,
}
impl<'a> Table<'a> {
    #[inline]
    pub fn new(
        pole: Pole<'a>,
        corrections: Option<Grid<'a>>,
        days: Option<Days<'a>>,
    ) -> Result<Self, InputError> {
        if !pole.grid.valid() {
            return Err(InputError::PoleGrid);
        }
        if !pole.last_tt_s.is_finite() || pole.grid.first_tt_s > pole.last_tt_s {
            return Err(InputError::PoleSpan);
        }
        if !pole.bias.iter().flatten().all(|x| x.is_finite()) {
            return Err(InputError::Bias);
        }
        if corrections.is_some_and(|g| !g.valid()) {
            return Err(InputError::CorrectionGrid);
        }
        Ok(Self {
            pole,
            corrections,
            days,
        })
    }
    #[inline]
    pub fn has_days(&self) -> bool {
        self.days.is_some()
    }
    fn pole<const STATE: bool>(&self, tt: f64) -> Result<(V, V), OrientationError> {
        if tt < self.pole.grid.first_tt_s || tt > self.pole.last_tt_s {
            return Err(OrientationError::PoleCoverage);
        }
        Self::sample::<STATE>(&self.pole.grid, tt)
    }
    #[inline(always)]
    fn sample<const STATE: bool>(rows: &Grid<'_>, tt: f64) -> Result<(V, V), OrientationError> {
        let (k, w, f) = Self::stencil(rows, tt)?;
        let knots = rows.knots(k).ok_or(OrientationError::MissingStencil)?;
        let weighted = |weights: [f64; 6]| {
            std::array::from_fn(|j| {
                knots
                    .clone()
                    .zip(weights)
                    .fold(0., |sum, (r, v)| sum + v * r[j])
            })
        };
        let rate = if STATE {
            weighted(state::derivatives(f, rows.step_s))
        } else {
            [0.; 3]
        };
        Ok((weighted(w), rate))
    }
    #[inline(always)]
    fn stencil(rows: &Grid<'_>, tt: f64) -> Result<(usize, [f64; 6], f64), OrientationError> {
        let (first, step) = (rows.first_tt_s, rows.step_s);
        if !tt.is_finite() {
            return Err(OrientationError::InvalidEpoch);
        }
        let index = (tt / step).floor();
        let u = index - (first / step).floor();
        if u < 0. {
            return Err(OrientationError::MissingStencil);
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
        Ok((k, w, f))
    }
    fn daily(
        &self,
        sec: i64,
        fs: i64,
        time: f64,
        predicted: Predicted,
    ) -> Result<(i64, Eop), OrientationError> {
        let (d, p, _) = self.daily_sample::<false>(sec, fs, time, predicted)?;
        Ok((d, p))
    }
    #[inline(always)]
    fn daily_sample<const STATE: bool>(
        &self,
        sec: i64,
        fs: i64,
        time: f64,
        predicted: Predicted,
    ) -> Result<(i64, Eop, Rates), OrientationError> {
        let days = self.days.as_ref().ok_or(OrientationError::MissingDays)?;
        if !time.is_finite() {
            return Err(OrientationError::InvalidEpoch);
        }
        let i = days
            .tai_preceding(sec)
            .ok_or(OrientationError::DayCoverage)?;
        let a = days.row(i)?;
        let node = sec as f64 == tai(&a) && fs == 0;
        // First flag carries cubic (bit 0) and disallowed node/interval (bits 1,2).
        if predicted == Predicted::Reject && a[7] as u8 & (if node { 2 } else { 4 }) != 0 {
            return Err(if node {
                OrientationError::PredictedNode(i)
            } else {
                OrientationError::PredictedInterval(i)
            });
        }
        let tt = time + 32.184;
        let mut slopes = [0.; 5];
        let [ut, xp, yp, dx, dy] = if node {
            // Keep the published value even if only the preceding interval
            // can supply the derivative at this node.
            if STATE {
                let (left, row) = if i + 1 < days.count()
                    && (predicted == Predicted::Accept || a[7] as u8 & 4 == 0)
                {
                    (i, a)
                } else {
                    let left = i.checked_sub(1).ok_or(OrientationError::MissingRate(i))?;
                    let row = days.row(left)?;
                    if predicted == Predicted::Reject && row[7] as u8 & 4 != 0 {
                        return Err(OrientationError::MissingRate(i));
                    }
                    (left, row)
                };
                Self::interval::<STATE>(days, left, row, time, &mut slopes)?;
            }
            [a[2], a[3], a[4], a[5], a[6]]
        } else {
            Self::interval::<STATE>(days, i, a, time, &mut slopes)?
        };
        let ([cx, cy, cu], [rx, ry, ru]) = match &self.corrections {
            Some(grid) => Self::sample::<STATE>(grid, tt)?,
            None => ([0.; 3], [0.; 3]),
        };
        let [du, vx, vy, ox, oy] = slopes;
        let rates = Rates {
            ut1_rate: du + ru,
            pole_rad_s: [
                (vx + rx) * AS2R,
                (vy + ry) * AS2R,
                ox * (AS2R / 1000.),
                oy * (AS2R / 1000.),
            ],
        };
        let xp = xp + cx;
        let yp = yp + cy;
        let dut = ut + a[1] + cu;
        if dut.abs() >= 0.9 {
            return Err(OrientationError::Ut1Range);
        }

        let eop = Eop {
            ut1_minus_utc_s: dut,
            x_pole_rad: xp * AS2R,
            y_pole_rad: yp * AS2R,
            dx_rad: dx * (AS2R / 1000.),
            dy_rad: dy * (AS2R / 1000.),
        };
        if !eop.finite() {
            return Err(OrientationError::NumericalRange);
        }
        Ok((a[1] as i64, eop, rates))
    }
    #[inline(always)]
    fn interval<const STATE: bool>(
        days: &Days<'_>,
        i: usize,
        a: [f64; 10],
        time: f64,
        slopes: &mut [f64; 5],
    ) -> Result<[f64; 5], OrientationError> {
        let b = days.row(i + 1)?;
        let x = time - tai(&a);
        let v = tai(&b) - tai(&a);
        if v <= 0. {
            return Err(OrientationError::InvalidDay(i));
        }
        let f = x / v;
        let weights = if i > 0 && i + 2 < days.count() {
            let prev = days.row(i - 1)?;
            let next = days.row(i + 2)?;
            let u = tai(&prev) - tai(&a);
            let z = tai(&next) - tai(&a);
            if !(u < 0. && z > v) {
                return Err(OrientationError::InvalidDay(i));
            }
            Some((
                prev,
                next,
                if STATE {
                    state::cubic_derivatives(x, u, v, z)
                } else {
                    [0.; 3]
                },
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
        let mut values = [0.; 5];
        for (j, value) in values.iter_mut().enumerate() {
            let k = j + 2;
            *value = match weights {
                Some((prev, next, dw, w)) if a[[7, 8, 8, 9, 9][j]] as u8 & 1 == 1 => {
                    if STATE {
                        slopes[j] = dw[0] * (prev[k] - a[k])
                            + dw[1] * (b[k] - a[k])
                            + dw[2] * (next[k] - a[k]);
                    }
                    w[0] * prev[k] + w[1] * a[k] + w[2] * b[k] + w[3] * next[k]
                }
                _ => {
                    let diff = b[k] - a[k];
                    if STATE {
                        slopes[j] = diff / v;
                    }
                    a[k] + f * diff
                }
            };
        }
        Ok(values)
    }
    /// Celestial and polar factors for sequential position rotation.
    pub fn factors(
        &self,
        resolved: Resolved,
        axes: Axes,
    ) -> Result<(Rotation, Rotation), OrientationError> {
        let (q, w) = self.rotation_factors(resolved, axes)?;
        if !q.iter().chain(&w).flatten().all(|x| x.is_finite()) {
            return Err(OrientationError::NumericalRange);
        }
        Ok((q, w))
    }
    // The matrix path checks the nine composed entries. A nonfinite
    // factor necessarily propagates through the unbranched dot products.
    #[inline(always)]
    fn rotation_factors(
        &self,
        resolved: Resolved,
        axes: Axes,
    ) -> Result<(Rotation, Rotation), OrientationError> {
        let (q, w, _) = self.components::<false>(resolved, axes, Rates::default())?;
        Ok((q, w))
    }
    #[inline(always)]
    fn components<const STATE: bool>(
        &self,
        resolved: Resolved,
        axes: Axes,
        rates: Rates,
    ) -> Result<(Rotation, Rotation, V), OrientationError> {
        let Resolved {
            tt_s: tt,
            era_rad: angle,
            eop,
        } = resolved;
        let Eop {
            x_pole_rad: xp,
            y_pole_rad: yp,
            dx_rad: dx,
            dy_rad: dy,
            ..
        } = eop;
        let ([x, y, s], velocity) = self.pole::<STATE>(tt)?;
        let (x, y) = (x + dx, y + dy);
        if x * x + y * y >= 1. {
            return Err(OrientationError::InvalidPole);
        }
        let (q, w, omega) = compose(
            (x, y, s),
            angle,
            (xp, yp, -47e-6 * AS2R * (tt / 3155760000.)),
            STATE.then(|| {
                let [xp, yp, dx, dy] = rates.pole_rad_s;
                (
                    velocity.into(),
                    (xp, yp, dx, dy),
                    spin(rates.ut1_rate),
                    -47e-6 * AS2R * (1. / 3155760000.),
                )
            }),
        );
        let rows = |m: Matrix| [m.0.into(), m.1.into(), m.2.into()];
        // The forward tree applies bias before polar motion. In the
        // inverse tree the complete ITRF edge is inverted before bias.
        let (w, q) = (rows(w), rows(q));
        let q = if axes == Axes::Eme2000 {
            mul(q, self.pole.bias)
        } else {
            q
        };
        Ok((q, w, omega.unwrap_or_default().into()))
    }
    #[inline]
    pub fn matrix(
        &self,
        resolved: Resolved,
        axes: Axes,
        direction: Direction,
    ) -> Result<Rotation, OrientationError> {
        let inverse = direction == Direction::Inverse;
        let (q, w) = self.rotation_factors(resolved, if inverse { Axes::Gcrf } else { axes })?;
        let mut m = mul(w, q);
        if axes == Axes::Eme2000 && inverse {
            m = mul(m, self.pole.bias);
        }
        let m = if inverse {
            std::array::from_fn(|j| std::array::from_fn(|k| m[k][j]))
        } else {
            m
        };
        m.iter()
            .flatten()
            .all(|x| x.is_finite())
            .then_some(m)
            .ok_or(OrientationError::NumericalRange)
    }
    pub fn orientation(&self, t: f64) -> Result<Rotation, OrientationError> {
        if !t.is_finite() {
            return Err(OrientationError::InvalidEpoch);
        }
        let days = self.days.as_ref().ok_or(OrientationError::MissingDays)?;
        let a = days.row(days.utc_preceding(t).ok_or(OrientationError::DayCoverage)?)?;
        let time = t + a[1];
        let (_, p) = self.daily(
            time.floor() as i64,
            i64::from(time.fract() != 0.),
            time,
            Predicted::Accept,
        )?;
        self.matrix(
            Resolved {
                tt_s: time + 32.184,
                era_rad: era(t, p.ut1_minus_utc_s),
                eop: p,
            },
            Axes::Eme2000,
            Direction::Forward,
        )
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<InputError>();
    check::<OrientationError>();
};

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

    use super::*;
    fn pole(samples: &[V]) -> Pole<'_> {
        Pole {
            grid: Grid {
                first_tt_s: 0.,
                step_s: 100.,
                samples: Records::new(samples),
            },
            last_tt_s: 100.,
            bias: [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]],
        }
    }

    #[test]
    fn implicit_grids_accept_repeated_and_decreasing_components() {
        let samples = [3., 2., 2., 1., 0., 0.].map(|x| [x, 0., 0.]);
        let days = [DailyRow::new(
            0.,
            0.,
            0.,
            [0.; 2],
            [0.; 2],
            Policy::default(),
        )];
        let table = Table::new(
            pole(&samples),
            Some(pole(&samples).grid),
            Some(Days::new(Records::new(&days)).unwrap()),
        )
        .unwrap();
        assert_eq!(table.pole::<false>(0.).map(|p| p.0), Ok([2., 0., 0.]));
        assert_eq!(
            table.pole::<false>(50.).map(|p| p.0),
            Ok([1.59765625, 0., 0.])
        );
        let (_, p) = table.daily(0, 0, 0., Predicted::Accept).unwrap();
        assert_eq!(
            p.x_pole_rad,
            table.pole::<false>(32.184).unwrap().0[0] * super::AS2R
        );
        assert!(table.daily(-1, 0, -1., Predicted::Accept).is_err());
        assert!(table.daily(0, 1, 1e-15, Predicted::Accept).is_err());
        for bad in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
            assert!(table.daily(0, 0, bad, Predicted::Accept).is_err());
            assert!(table
                .factors(
                    Resolved {
                        tt_s: bad,
                        era_rad: 0.,
                        eop: Eop::default()
                    },
                    Axes::Gcrf
                )
                .is_err());
        }
        assert!(Table::new(pole(&samples[..5]), None, None).is_err());
        assert!(Table::new(pole(&samples), Some(pole(&samples[..5]).grid), None).is_err());
    }
    #[test]
    fn split_time_selects_interval_even_if_projection_rounds_to_node() {
        let days = [
            DailyRow::new(
                800000000.,
                36.,
                -36.,
                [1., 0.],
                [0.; 2],
                Policy {
                    reject_node: true,
                    ..Policy::default()
                },
            ),
            DailyRow::new(
                800086400.,
                37.,
                -36.5,
                [2., 0.],
                [0.; 2],
                Policy {
                    reject_interval: true,
                    ..Policy::default()
                },
            ),
        ];
        let rows = Records::new(&days);
        let table = Table::new(pole(&[[0.; 3]; 6]), None, Some(Days::new(rows).unwrap())).unwrap();
        let prepared = Table::new(
            pole(&[[0.; 3]; 6]),
            None,
            Days::from_prevalidated_days(rows),
        )
        .unwrap();
        for sec in [800000036, 800042000, 800086437] {
            assert_eq!(
                table.daily(sec, 0, sec as f64, Predicted::Accept),
                prepared.daily(sec, 0, sec as f64, Predicted::Accept)
            );
        }
        assert_eq!(
            table.daily(800000036, 0, 800000036., Predicted::Reject),
            Err(OrientationError::PredictedNode(0))
        );
        assert_eq!(
            table.daily(800086437, 1, 800086437., Predicted::Reject),
            Err(OrientationError::PredictedInterval(1))
        );
        let before = super::Instant {
            sec: 800086436,
            fs: 999_999_999_999_999,
        };
        assert_eq!(before.project(), 800086437.);
        let (offset, p) = table
            .daily(before.sec, before.fs, before.project(), Predicted::Reject)
            .unwrap();
        assert_eq!((offset, p.ut1_minus_utc_s), (36, -0.5));
        let (offset, p) = table
            .daily(800086437, 0, 800086437., Predicted::Reject)
            .unwrap();
        assert_eq!((offset, p.ut1_minus_utc_s), (37, 0.5));
    }
}
