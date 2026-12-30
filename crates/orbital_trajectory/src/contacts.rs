//! Point events only. The caller supplies the exact EventSearch grid and
//! reconstructs metadata at the returned midpoints with the original sampler.
use super::timeline::Source;
use crate::ephemeris::{Ephemeris, Epoch};
use crate::{margins, V};

use orbital_orientation::Records;
use std::collections::HashSet;

type Root = (f64, f64, f64, bool, f64);
pub type Report = (usize, usize, Vec<Vec<Root>>);

fn refine(
    mut a: f64,
    mut b: f64,
    left: f64,
    tolerance: f64,
    iterations: usize,
    mut at: impl FnMut(f64) -> Option<f64>,
) -> Option<Root> {
    for _ in 0..iterations {
        let mid = a + (b - a) / 2.;
        if mid <= a || mid >= b {
            return None;
        }
        let value = at(mid)?;
        if value == 0. {
            return Some((mid, mid, mid, left < 0., value));
        }
        if b - a <= tolerance {
            return Some((a, b, mid, left < 0., value));
        }
        if (left < 0.) != (value < 0.) {
            b = mid;
        } else {
            a = mid;
        }
    }
    None
}

pub fn search(
    source: &Source,
    grid: &[f64],
    radii: (f64, f64),
    controls: (f64, usize, usize, f64),
) -> Option<Report> {
    search_records(source, Records::new(grid), radii, controls)
}

/// Same search over borrowed, possibly unaligned J2000 UTC seconds.
pub fn search_records(
    source: &Source,
    times: Records<'_, f64>,
    radii: (f64, f64),
    controls: (f64, usize, usize, f64),
) -> Option<Report> {
    let (tol, iterations, budget, near_zero) = controls;
    if !(2..=10001).contains(&times.len())
        || !(1..=128).contains(&iterations)
        || !(4 * times.len()..=100000).contains(&budget)
        || !near_zero.is_finite()
        || near_zero < 0.
        || ![tol, radii.0, radii.1]
            .iter()
            .all(|x| x.is_finite() && *x > 0.)
    {
        return None;
    }
    let first = times.get(0)?;
    let last = times.get(times.len() - 1)?;
    if !(first >= source.first() && last <= source.last() && last - first <= 86400.) {
        return None;
    }
    // Provider.covers_span? and PackedTimeline require continuous EOP and
    // pole tables with one UTC offset. Endpoint coverage therefore suffices
    // for the intervening epochs. Inertial margins need no rotation.
    source.orientation(first).ok()?;
    source.orientation(last).ok()?;
    let at = |t| {
        margins(
            source.position_at(Epoch::native(t).ok()?).ok()?.position_km,
            source.sun_position(t)?,
            radii,
        )
    };
    let mut roots = vec![vec![], vec![], vec![]];
    let mut previous = None;
    // Each bisection visits distinct points strictly inside its own grid
    // cell. Only different functions can share an interior source query.
    let mut interior = HashSet::new();
    let mut evaluations = times.len() * 3;
    let mut count = 0;
    for t in times.iter() {
        let values = at(t)?;
        if values
            .iter()
            .any(|v| !v.is_finite() || v.abs() <= near_zero)
        {
            return None;
        }
        if let Some((start, left)) = previous {
            let left: V = left;
            if t <= start {
                return None;
            }
            for k in 0..3 {
                if (left[k] < 0.) != (values[k] < 0.) {
                    count += 1;
                    if count > 512 {
                        return None;
                    }
                    roots[k].push(refine(start, t, left[k], tol, iterations, |mid| {
                        interior.insert(mid.to_bits());
                        evaluations += 1;
                        if evaluations + times.len() + interior.len() > budget {
                            return None;
                        }
                        Some(at(mid)?[k])
                    })?);
                }
            }
        }
        previous = Some((t, values));
    }
    Some((times.len() + interior.len(), evaluations, roots))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn refinement_charges_the_last_midpoint_and_obeys_resolution_and_iteration_limits() {
        let mut calls = 0;
        let root = refine(0., 20., -1., 0.01, 12, |t| {
            calls += 1;
            Some(t - 3.)
        })
        .unwrap();
        assert_eq!(calls, 12);
        assert!(root.0 < 3. && root.1 > 3. && root.1 - root.0 <= 0.01);
        assert_eq!(root.2, (root.0 + root.1) / 2.);
        assert!(root.3);
        assert!(refine(0., 20., -1., 0.01, 11, |t| Some(t - 3.)).is_none());
        assert!(refine(1., 1_f64.next_up(), -1., 0.01, 12, |_| panic!()).is_none());
        assert!(refine(0., 20., -1., 0.01, 12, |_| None).is_none());
        assert_eq!(
            refine(0., 1., 1., 1., 1, |t| Some(0.5 - t)),
            Some((0.5, 0.5, 0.5, false, 0.))
        );
    }

    #[test]
    fn only_resolved_foreground_geometry_is_eligible() {
        let r = [-10., 0., 0.];
        let sun = [100., 0., 0.];
        let total = margins(r, sun, (5., 1.)).unwrap();
        let annular = margins(r, sun, (20., 1.)).unwrap();
        assert!(total[0] < 0. && total[1] < 0. && total[2] > 0.);
        assert!(annular[0] < 0. && annular[1] > 0. && annular[2] < 0.);
        assert!(margins(r, sun, (5., 10.)).is_none());
        assert!(margins(r, [1., 0., 0.], (5., 1.)).is_none());
        assert!(margins(r, [-10., 10., 0.], (5., 1.)).is_none());
        assert!(margins(r, [-15., 0., 0.], (2., 1.)).is_none());
    }
}
