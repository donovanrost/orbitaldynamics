#![forbid(unsafe_code)]
//! Conservative fixed-axis wheel feasibility for a prepared vehicle.
//! Vectors are body-frame, with angular momentum in N m s, motor torque
//! in N m and inertia in kg m². Angles, rates and accelerations at the API
//! use degrees, degrees/s and degrees/s². No axis normalization is performed.

mod optimum;
mod tables;
use core::f64::consts::{PI, TAU};
pub use orbital_attitude_agility::envelope::Failure;
use orbital_attitude_agility::envelope::{
    acceleration, facet_margin, max_first, min_first, scaled_margin, speed, torque_margin,
    Interval, Line,
};
use orbital_foundation_rotation::Vector3 as V;
pub use tables::Tables;
const RAD: f64 = PI / 180.;

#[derive(Clone, Copy, Debug)]
pub struct Projection {
    pub row: V,
    pub bias: f64,
    /// Usable wheel capacity, or usable fraction for a normalized facet.
    pub limit: f64,
}

#[derive(Clone, Copy, Debug)]
pub struct Motor<'a> {
    pub row: V,
    pub norm: f64,
    /// Tightest usable torque after subtracting projected disturbance.
    pub available: f64,
    /// Lexicographic tie breaker for coincident hull edges.
    pub label: &'a str,
}

pub struct Model<'a> {
    pub inertia: [V; 3],
    pub projections: &'a [Projection],
    /// Raw capacities in wheel order for minimax. None for direct rows.
    pub minimax: Option<&'a [f64]>,
    pub motors: &'a [Motor<'a>],
    /// Per wheel, zero-based motor projection indices and available torques.
    pub by_wheel: &'a [Vec<(usize, f64)>],
    /// Norm of the disturbance times the full nonnegative gap.
    pub radius: f64,
}

#[derive(Clone, Copy, Debug)]
pub enum Kind {
    Slew,
    Brake,
    Ramp,
    /// Diagnose the supplied peak and acceleration without sizing or refusal.
    Fixed,
}

#[derive(Clone, Copy, Debug)]
pub struct Phase {
    pub momentum: V,
    pub axis: V,
    pub kind: Kind,
    /// Angle for a slew or fixed command, endpoint speed for a brake or ramp.
    pub size: f64,
    pub rate: f64,
    pub accel: f64,
}

/// Zero-based indices into the caller's ordered projections and motors.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Binding {
    DeclaredRate,
    DeclaredAccel,
    Projection(usize),
    Motor(usize),
}
impl Binding {
    fn motor(i: Option<usize>) -> Self {
        i.map_or(Self::DeclaredAccel, Self::Motor)
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Limits {
    pub rate: f64,
    pub accel: f64,
    pub rate_binding: Binding,
    pub accel_binding: Binding,
}

fn finite(x: f64) -> Result<f64, Failure> {
    x.is_finite().then_some(x).ok_or(Failure::Arithmetic)
}

// Keep the two scalar libm calls used by the reference. On Darwin LLVM
// can otherwise contract them into sincos with different last bits.
#[inline(never)]
fn sine(angle: f64) -> f64 {
    angle.sin()
}

fn extrema(b: f64, c: f64, angle: f64) -> Result<(f64, f64), Failure> {
    let radius = finite(b * b + c * c)?.sqrt();
    if angle >= TAU {
        return Ok((-radius, radius));
    }
    let last = finite(b * angle.cos() + c * sine(angle))?;
    let t = c.atan2(b);
    let high = if t < 0. { t + TAU } else { t };
    let low = t + PI;
    Ok((
        if low <= angle || t == PI {
            -radius
        } else {
            min_first(b, last)
        },
        if high <= angle {
            radius
        } else {
            max_first(b, last)
        },
    ))
}

fn gyro(x: f64, y: f64, angle: f64) -> Result<f64, Failure> {
    let cos = angle.cos();
    let sin = sine(angle);
    // Absolute sinusoid has period pi. On shorter arcs a derivative
    // sign change locates its maximum, including either endpoint.
    if angle >= PI || finite(y * (y * cos - x * sin))? <= 0. {
        Ok(finite(x * x + y * y)?.sqrt())
    } else {
        Ok(max_first(x.abs(), finite(x * cos + y * sin)?.abs()))
    }
}

// Body momentum at angle t is parallel + b*cos(t) + c*sin(t).
struct Arc {
    j: V,
    parallel: V,
    b: V,
    c: V,
}

#[derive(Default)]
struct Scratch {
    boxes: Vec<Interval>,
    lines: Vec<Line>,
    edges: Vec<optimum::Edge>,
    loads: Vec<f64>,
}

impl Model<'_> {
    fn boxes(
        &self,
        arc: &Arc,
        angle: f64,
        kind: Kind,
        out: &mut Vec<Interval>,
    ) -> Result<(), Failure> {
        out.clear();
        for &Projection { row, bias, limit } in self.projections {
            let x = finite(row.dot(arc.b))?;
            let y = finite(row.dot(arc.c))?;
            let offset = finite(bias + row.dot(arc.parallel))?;
            let (lo, hi) = extrema(x, y, angle)?;
            let delta = finite(row.dot(row).sqrt() * self.radius)?;
            if !matches!(kind, Kind::Fixed) && self.radius == 0. {
                let first = if matches!(kind, Kind::Slew) {
                    finite(offset + x)?.abs()
                } else {
                    0.
                };
                let last = finite(offset + x * angle.cos() + y * sine(angle))?.abs();
                if max_first(first, last) > finite(limit + 1e-12)? {
                    return Err(Failure::Capacity);
                }
            }
            out.push(Interval {
                low: finite(offset + lo - delta)?,
                high: finite(offset + hi + delta)?,
                inertia: finite(row.dot(arc.j))?,
                capacity: limit,
            });
        }
        Ok(())
    }

    fn solve(&self, p: Phase, s: &mut Scratch, out: &mut [(f64, f64)]) -> Result<Limits, Failure> {
        let size = finite(p.size * RAD)?;
        let rate = finite(p.rate * RAD)?;
        let accel = finite(p.accel * RAD)?;
        let e = p.axis;
        let parallel = e.scale(finite(e.dot(p.momentum))?);
        let mut arc = Arc {
            j: V(self.inertia.map(|r| r.dot(e))),
            parallel,
            b: p.momentum - parallel,
            c: p.momentum.cross(e),
        };
        let angle = match p.kind {
            Kind::Brake | Kind::Ramp => TAU,
            _ => size,
        };
        s.lines.clear();
        for m in self.motors {
            let x = finite(m.row.dot(arc.c))?;
            let y = finite(-m.row.dot(arc.b))?;
            s.lines.push(Line {
                inertia: finite(m.row.dot(arc.j))?.abs(),
                gyro: finite(gyro(x, y, angle)? + m.norm * self.radius)?,
                available: m.available,
            });
        }
        let limits = match p.kind {
            Kind::Slew => {
                self.boxes(&arc, size, p.kind, &mut s.boxes)?;
                let (v, i) = speed(&s.boxes, rate)?;
                optimum::optimum(
                    &s.lines,
                    self.motors,
                    &mut s.edges,
                    size,
                    (v, i.map_or(Binding::DeclaredRate, Binding::Projection)),
                    accel,
                )?
            }
            Kind::Brake | Kind::Ramp => {
                if size > rate {
                    return Err(Failure::Rate);
                }
                let (a, i) = acceleration(&s.lines, size, accel)?;
                if a <= 0. {
                    return Err(Failure::Envelope);
                }
                let theta = finite(size * size / finite(2. * a)?)?;
                if matches!(p.kind, Kind::Ramp) {
                    arc.c = arc.c.scale(-1.);
                }
                self.boxes(&arc, theta, p.kind, &mut s.boxes)?;
                let (v, j) = speed(&s.boxes, rate)?;
                if size > finite(v + 1e-14)? {
                    return Err(Failure::Envelope);
                }
                Limits {
                    rate: v,
                    accel: a,
                    rate_binding: j.map_or(Binding::DeclaredRate, Binding::Projection),
                    accel_binding: Binding::motor(i),
                }
            }
            Kind::Fixed => {
                self.boxes(&arc, size, p.kind, &mut s.boxes)?;
                Limits {
                    rate,
                    accel,
                    rate_binding: Binding::DeclaredRate,
                    accel_binding: Binding::DeclaredAccel,
                }
            }
        };
        let peak = match p.kind {
            Kind::Slew => min_first(limits.rate, finite(size * limits.accel)?.sqrt()),
            Kind::Fixed => rate,
            _ => size,
        };
        s.loads.clear();
        for l in &s.lines {
            s.loads.push(l.load(peak, limits.accel)?);
        }
        let fraction = if self.minimax.is_some() {
            facet_margin(&s.boxes, peak)?
        } else {
            0.
        };
        for (i, (slot, rows)) in out.iter_mut().zip(self.by_wheel).enumerate() {
            let h = match self.minimax {
                Some(caps) => scaled_margin(fraction, caps[i])?,
                None => s.boxes[i].margin(peak)?,
            };
            *slot = (h, torque_margin(&s.loads, rows)?);
        }
        if matches!(p.kind, Kind::Fixed) {
            Ok(Limits {
                rate: p.rate,
                accel: p.accel,
                ..limits
            })
        } else {
            Ok(Limits {
                rate: finite(limits.rate / RAD)?,
                accel: finite(limits.accel / RAD)?,
                ..limits
            })
        }
    }

    /// Evaluate independent phases in order. Margins are phase-major pairs
    /// (momentum, torque) in wheel order, valid only for successful phases.
    /// The caller prepares physical rows and a consistent inertia tensor.
    /// Invalid dimensions, links or impulse bounds fail the whole call.
    pub fn evaluate_into(
        &self,
        phases: &[Phase],
        results: &mut [Result<Limits, Failure>],
        margins: &mut [(f64, f64)],
    ) -> Result<(), Failure> {
        let n = self.by_wheel.len();
        if n == 0
            || !self.radius.is_finite()
            || self.radius < 0.
            || self.projections.is_empty()
            || self.minimax.map_or(self.projections.len(), <[f64]>::len) != n
            || self
                .by_wheel
                .iter()
                .any(|rs| rs.is_empty() || rs.iter().any(|&(i, _)| i >= self.motors.len()))
            || phases.len() != results.len()
            || phases.len().checked_mul(n) != Some(margins.len())
        {
            return Err(Failure::InvalidModel);
        }
        let mut scratch = Scratch::default();
        for ((&p, slot), out) in phases.iter().zip(results).zip(margins.chunks_exact_mut(n)) {
            *slot = self.solve(p, &mut scratch, out);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tied_zero_extrema_keep_the_initial_sign() {
        // The last projection has the opposite sign to the first.
        let (_, high) = extrema(-0., 0., 0.5).unwrap();
        let (low, _) = extrema(0., -0., 2.5).unwrap();
        assert_eq!(high.to_bits(), (-0f64).to_bits());
        assert_eq!(low.to_bits(), 0f64.to_bits());
    }

    #[test]
    fn interior_extrema_and_gyro_enclose_independent_samples() {
        for (b, c) in [(-1., 0.), (-1., -0.), (2., -3.), (0.4, 0.1), (0., 1.)] {
            for angle in [0.1, 1.3, PI, 4.7, TAU, 8.] {
                let (low, high) = extrema(b, c, angle).unwrap();
                let g = gyro(c, -b, angle).unwrap();
                let mut sampled = (f64::INFINITY, f64::NEG_INFINITY, 0f64);
                let step = angle / 10000.;
                for i in 0..=10000 {
                    let t = step * i as f64;
                    let value = b * t.cos() + c * t.sin();
                    let derivative = (c * t.cos() - b * t.sin()).abs();
                    sampled = (
                        sampled.0.min(value),
                        sampled.1.max(value),
                        sampled.2.max(derivative),
                    );
                }
                // The nearest sample is at most half a step from a critical point.
                let bound = b.hypot(c) * step * step / 8. + 1e-14;
                for gap in [sampled.0 - low, high - sampled.1, g - sampled.2] {
                    assert!((-1e-14..=bound).contains(&gap));
                }
            }
        }
    }

    #[test]
    fn near_parallel_and_concurrent_constraints_against_speed_grid() {
        for epsilon in [0., f64::EPSILON, 1e-10] {
            let lines = [
                (1., 1.),
                (1. + epsilon, 1. + epsilon / 4.),
                (2., 1.25),
                (3., 1.5),
                (0., 2.),
            ]
            .map(|(gyro, available)| Line {
                inertia: 1.,
                gyro,
                available,
            });
            let motors =
                ["motor_torque:2", "motor_torque:10", "c", "d", "inactive"].map(|label| Motor {
                    row: V::ZERO,
                    norm: 0.,
                    available: 0.,
                    label,
                });
            for angle in [0.01, 0.2, 1., 5.] {
                let result = optimum::optimum(
                    &lines,
                    &motors,
                    &mut vec![],
                    angle,
                    (0.8, Binding::DeclaredRate),
                    1.2,
                )
                .unwrap();
                let time = |v: f64, a: f64| {
                    let peak = v.min((angle * a).sqrt());
                    angle / peak + peak / a
                };
                let best = time(result.rate, result.accel);
                for l in &lines {
                    assert!(result.accel + l.gyro * result.rate <= l.available + 1e-15);
                }
                for i in 1..=20000 {
                    let v = 0.8 * i as f64 / 20000.;
                    let a = lines
                        .iter()
                        .map(|l| l.available - l.gyro * v)
                        .fold(1.2, f64::min);
                    if a > 0. {
                        assert!(best <= time(v, a) * (1. + 1e-12));
                    }
                }
                if angle == 0.01 && epsilon == 0. {
                    assert_eq!(result.rate_binding, Binding::Motor(1));
                    assert_eq!(result.accel_binding, Binding::Motor(0));
                }
            }
        }
    }

    #[test]
    fn ordered_boundaries_and_fixed_diagnosis() {
        let x = V([1., 0., 0.]);
        let y = V([0., 1., 0.]);
        let z = V([0., 0., 1.]);
        let rows = [x, y, z].map(|row| Projection {
            row,
            bias: 0.,
            limit: 1.,
        });
        let motors = [x, y, z].map(|row| Motor {
            row,
            norm: 1.,
            available: 1.,
            label: "wheel",
        });
        let links = [0, 1, 2].map(|i| vec![(i, 1.)]);
        let mut model = Model {
            inertia: [x, y, z],
            projections: &rows,
            minimax: None,
            motors: &motors,
            by_wheel: &links,
            radius: 0.,
        };
        let cap = 1.0f64 + 1e-12;
        let p = Phase {
            momentum: x.scale(cap),
            axis: z,
            kind: Kind::Slew,
            size: 90.,
            rate: 8.,
            accel: 2.,
        };
        let over = Phase {
            momentum: x.scale(cap.next_up()),
            ..p
        };
        let brake = Phase {
            momentum: V::ZERO,
            kind: Kind::Brake,
            size: 8.,
            ..p
        };
        let items = [
            p,
            over,
            brake,
            Phase {
                size: 8f64.next_up(),
                ..brake
            },
            Phase {
                kind: Kind::Fixed,
                ..over
            },
            Phase {
                momentum: x.scale(1e300),
                ..p
            },
        ];
        let mut out = [Err(Failure::Arithmetic); 6];
        let mut ms = [(0., 0.); 18];
        model.evaluate_into(&items, &mut out, &mut ms).unwrap();
        assert!(out[0].is_ok());
        assert_eq!(out[1], Err(Failure::Capacity));
        assert!(out[2].is_ok());
        assert_eq!(out[3], Err(Failure::Rate));
        assert!(out[4].is_ok() && ms[12].0 < 0.);
        assert_eq!(out[5], Err(Failure::Arithmetic));
        model.radius = cap - 1.;
        let base = Phase { momentum: x, ..p };
        model
            .evaluate_into(&[base], &mut out[..1], &mut ms[..3])
            .unwrap();
        assert!(out[0].is_ok());
        model.radius = cap.next_up() - 1.;
        model
            .evaluate_into(&[base], &mut out[..1], &mut ms[..3])
            .unwrap();
        assert_eq!(out[0], Err(Failure::Envelope));
        assert_eq!(
            model.evaluate_into(&[], &mut out, &mut ms),
            Err(Failure::InvalidModel)
        );
    }
}
