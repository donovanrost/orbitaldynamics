//! Stationary, prescribed attitude only. Keep the two rotations and allocation
//! at every tick: collapsing a hold to a single impulse changes roundoff.
use crate::grid;
use orbital_trajectory::{dot, V};
use rustler::Binary;

type Triple = (f64, f64, f64);
type Rotor = (Triple, Triple, f64, f64);
type Summary = (f64, f64, f64, f64);

fn cross([a, b, c]: V, [x, y, z]: V) -> V {
    [b * z - c * y, c * x - a * z, a * y - b * x]
}

fn rotate(w: f64, u: V, v: V) -> V {
    let a = cross(u, v);
    let b = cross(u, a);
    std::array::from_fn(|i| v[i] + (a[i] * w + b[i]) * 2.)
}

// Each row holds the wheel axis, allocation row, initial momentum and limit.
// Return no partial state on failure: scalar replay then owns all evidence.
#[rustler::nif(schedule = "DirtyCpu")]
fn wheel_hold(
    span: grid::Span,
    boundaries: Binary,
    (w, x, y, z): (f64, f64, f64, f64),
    torque: Triple,
    differential: bool,
    rotors: Vec<Rotor>,
) -> Option<Vec<Summary>> {
    let times = grid::epochs(span, &boundaries)?;
    let u = [x, y, z];
    let inverse = [-x, -y, -z];
    let mut states: Vec<_> = rotors
        .iter()
        .map(|&(_, _, h, _)| (h, h, h, h.abs()))
        .collect();
    for pair in times.windows(2) {
        grid::midpoint(pair[0], pair[1])?;
        let dt = pair[1] - pair[0];
        let mut old = [0.; 3];
        for (&(axis, _, _, _), &(h, _, _, _)) in rotors.iter().zip(&states) {
            let axis: V = axis.into();
            for i in 0..3 {
                old[i] += axis[i] * h;
            }
        }
        let total = rotate(w, u, old);
        let at = |t: f64| {
            let impulse: V = torque.into();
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
        for (&(_, row, _, limit), (h, low, high, peak)) in rotors.iter().zip(&mut states) {
            let project = |v| {
                let p = dot(row.into(), v);
                if differential {
                    *h + p
                } else {
                    p
                }
            };
            let m = project(mid);
            let next = project(end);
            *peak = peak.max(m.abs()).max(next.abs());
            if !m.is_finite() || !next.is_finite() || limit - *peak < -1e-12 {
                return None;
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
    Some(states)
}
