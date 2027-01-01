//! Stationary, prescribed attitude only. Keep the two rotations and allocation
//! at every tick: collapsing a hold to a single impulse changes roundoff.

use orbital_mission_analysis_mesh::{midpoint, Mesh};
use orbital_trajectory::{dot, V};
#[derive(Clone, Copy, Debug)]
pub struct Rotor {
    pub axis: V,
    pub allocation: V,
    pub initial_nms: f64,
    pub limit_nms: f64,
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Summary {
    pub final_nms: f64,
    pub low_nms: f64,
    pub high_nms: f64,
    pub peak_abs_nms: f64,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Failure {
    Epoch(usize),
    Limit { tick: usize, rotor: usize },
}

impl core::fmt::Display for Failure {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Epoch(i) => write!(f, "invalid wheel epoch at index {i}"),
            Self::Limit { tick, rotor } => {
                write!(f, "wheel limit reached at tick {tick} for rotor {rotor}")
            }
        }
    }
}

impl core::error::Error for Failure {}

fn cross([a, b, c]: V, [x, y, z]: V) -> V {
    [b * z - c * y, c * x - a * z, a * y - b * x]
}

fn rotate(w: f64, u: V, v: V) -> V {
    let a = cross(u, v);
    let b = cross(u, a);
    std::array::from_fn(|i| v[i] + (a[i] * w + b[i]) * 2.)
}

/// Quaternion is scalar-first, body to inertial. Differential allocation
/// projects only the change in body momentum and retains the initial bias.
/// Ticks and rotors in refusals are zero-based. No partial state is returned.
pub fn replay(
    mesh: &Mesh,
    [w, x, y, z]: [f64; 4],
    torque_nm: V,
    differential: bool,
    rotors: &[Rotor],
) -> Result<Vec<Summary>, Failure> {
    let times = mesh.epochs();
    let u = [x, y, z];
    let inverse = [-x, -y, -z];
    let mut states: Vec<_> = rotors
        .iter()
        .map(|r| {
            let h = r.initial_nms;
            Summary {
                final_nms: h,
                low_nms: h,
                high_nms: h,
                peak_abs_nms: h.abs(),
            }
        })
        .collect();
    for (tick, pair) in times.windows(2).enumerate() {
        midpoint(pair[0], pair[1]).ok_or(Failure::Epoch(tick))?;
        let dt = pair[1] - pair[0];
        let mut old = [0.; 3];
        for (rotor, state) in rotors.iter().zip(&states) {
            let axis = rotor.axis;
            let h = state.final_nms;
            for i in 0..3 {
                old[i] += axis[i] * h;
            }
        }
        let total = rotate(w, u, old);
        let at = |t: f64| {
            let impulse = torque_nm;
            let mut body = rotate(
                w,
                inverse,
                std::array::from_fn(|i| total[i] + impulse[i] * t),
            );
            if differential {
                for i in 0..3 {
                    body[i] -= old[i];
                }
            }
            body
        };
        let mid = at(dt / 2.);
        let end = at(dt);
        for (
            rotor,
            (
                r,
                Summary {
                    final_nms: h,
                    low_nms: low,
                    high_nms: high,
                    peak_abs_nms: peak,
                },
            ),
        ) in rotors.iter().zip(&mut states).enumerate()
        {
            let project = |v| {
                let p = dot(r.allocation, v);
                if differential {
                    *h + p
                } else {
                    p
                }
            };
            let m = project(mid);
            let next = project(end);
            *peak = peak.max(m.abs()).max(next.abs());
            if !m.is_finite() || !next.is_finite() || r.limit_nms - *peak < -1e-12 {
                return Err(Failure::Limit { tick, rotor });
            }
            *h = next;
            if next < *low {
                *low = next;
            }
            if next > *high {
                *high = next;
            }
        }
    }
    Ok(states)
}

#[test]
fn constant_torque_crossing_and_zero_torque() {
    use orbital_mission_analysis_mesh::Span;
    let rotor = Rotor {
        axis: [1., 0., 0.],
        allocation: [1., 0., 0.],
        initial_nms: 1.,
        limit_nms: 2.,
    };
    for ticks in 1..=6 {
        let mesh = Mesh::new(
            Span {
                start_s: 0.,
                stop_s: f64::from(ticks),
                step_s: 1.,
            },
            std::iter::empty(),
        )
        .unwrap();
        for differential in [true, false] {
            let run = |x| replay(&mesh, [1., 0., 0., 0.], [x, 0., 0.], differential, &[rotor]);
            assert_eq!(run(0.).unwrap()[0].final_nms, 1.);
            if ticks <= 4 {
                assert_eq!(
                    run(0.25).unwrap()[0].final_nms,
                    1. + 0.25 * f64::from(ticks)
                )
            } else {
                assert_eq!(run(0.25), Err(Failure::Limit { tick: 4, rotor: 0 }))
            }
        }
    }
}
