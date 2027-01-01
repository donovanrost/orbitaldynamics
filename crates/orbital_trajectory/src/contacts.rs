//! Point events only. The caller supplies the exact EventSearch grid and
//! reconstructs metadata at the returned midpoints with the original sampler.
use crate::ephemeris::{Ephemeris, Epoch, OrbitError};
use crate::{margins, Depth, DiskRadii, Source, SunError, V};
use orbital_orientation::{OrientationError, Records};
use std::collections::HashSet;

#[derive(Clone, Copy, Debug)]
pub struct ContactControls {
    pub time_tolerance_s: f64,
    pub max_iterations: usize,
    /// Joint budget for source queries and scalar margin evaluations.
    pub max_evaluations: usize,
    pub near_zero_margin: f64,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Root {
    pub lower_s: f64,
    pub upper_s: f64,
    pub midpoint_s: f64,
    pub rising: bool,
    pub margin: f64,
}

#[derive(Debug, PartialEq)]
pub struct Report {
    pub queries: usize,
    pub evaluations: usize,
    /// External, total and annular contacts, in grid order.
    pub roots: [Vec<Root>; 3],
}

/// Charges include the reserved grid and the attempted midpoint on budget
/// failure. Shared midpoints count once as queries, once per margin as evaluations.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Progress {
    pub queries: usize,
    pub evaluations: usize,
    pub roots: [usize; 3],
    pub function: usize,
    pub lower_s: f64,
    pub upper_s: f64,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum ContactError {
    GridSize,
    InvalidIterations,
    InvalidBudget,
    InvalidNearZero,
    InvalidTolerance,
    InvalidSourceRadius,
    InvalidOcculterRadius,
    InvalidTime(usize),
    Unordered(usize),
    SpanTooLong,
    OutsideAnchors,
    Orientation { utc_s: f64, error: OrientationError },
    Orbit(OrbitError),
    Sun(SunError),
    Geometry { utc_s: f64, depth: Depth },
    NonfiniteMargin { utc_s: f64, function: usize },
    NearZero { utc_s: f64, function: usize },
    RootLimit(Progress),
    Resolution(Progress),
    EvaluationLimit(Progress),
    IterationLimit(Progress),
}

impl core::fmt::Display for ContactError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::GridSize => f.write_str("invalid contact grid size"),
            Self::InvalidIterations => f.write_str("invalid iteration count"),
            Self::InvalidBudget => f.write_str("invalid contact budget"),
            Self::InvalidNearZero => f.write_str("invalid near-zero threshold"),
            Self::InvalidTolerance => f.write_str("invalid contact tolerance"),
            Self::InvalidSourceRadius => f.write_str("invalid source radius"),
            Self::InvalidOcculterRadius => f.write_str("invalid occulter radius"),
            Self::InvalidTime(i) => write!(f, "invalid time at index {i}"),
            Self::Unordered(i) => write!(f, "unordered time at index {i}"),
            Self::SpanTooLong => f.write_str("contact span too long"),
            Self::OutsideAnchors => f.write_str("time outside anchors"),
            Self::Orientation { utc_s, .. } => write!(f, "orientation failed at {utc_s} s UTC"),
            Self::Orbit(_) => f.write_str("orbit query failed"),
            Self::Sun(_) => f.write_str("solar query failed"),
            Self::Geometry { utc_s, .. } => write!(f, "invalid geometry at {utc_s} s UTC"),
            Self::NonfiniteMargin { utc_s, function } => write!(
                f,
                "non-finite margin for function {function} at {utc_s} s UTC"
            ),
            Self::NearZero { utc_s, function } => write!(
                f,
                "near-zero margin for function {function} at {utc_s} s UTC"
            ),
            Self::RootLimit(p) => write!(
                f,
                "contact root limit reached for function {} in [{}, {}] s",
                p.function, p.lower_s, p.upper_s
            ),
            Self::Resolution(p) => write!(
                f,
                "insufficient contact resolution for function {} in [{}, {}] s",
                p.function, p.lower_s, p.upper_s
            ),
            Self::EvaluationLimit(p) => write!(
                f,
                "contact evaluation limit reached for function {} in [{}, {}] s",
                p.function, p.lower_s, p.upper_s
            ),
            Self::IterationLimit(p) => write!(
                f,
                "contact iteration limit reached for function {} in [{}, {}] s",
                p.function, p.lower_s, p.upper_s
            ),
        }
    }
}

impl core::error::Error for ContactError {
    fn source(&self) -> Option<&(dyn core::error::Error + 'static)> {
        match self {
            Self::Orientation { error, .. } => Some(error),
            Self::Orbit(cause) => Some(cause),
            Self::Sun(cause) => Some(cause),
            Self::Geometry { depth, .. } => Some(depth),
            Self::GridSize
            | Self::InvalidIterations
            | Self::InvalidBudget
            | Self::InvalidNearZero
            | Self::InvalidTolerance
            | Self::InvalidSourceRadius
            | Self::InvalidOcculterRadius
            | Self::InvalidTime(..)
            | Self::Unordered(..)
            | Self::SpanTooLong
            | Self::OutsideAnchors
            | Self::NonfiniteMargin { .. }
            | Self::NearZero { .. }
            | Self::RootLimit(..)
            | Self::Resolution(..)
            | Self::EvaluationLimit(..)
            | Self::IterationLimit(..) => None,
        }
    }
}

struct Search {
    grid_len: usize,
    interior: HashSet<u64>,
    report: Report,
    controls: ContactControls,
}

impl Search {
    fn refine(
        &mut self,
        mut a: f64,
        mut b: f64,
        left: f64,
        k: usize,
        mut at: impl FnMut(f64) -> Result<f64, ContactError>,
    ) -> Result<Root, ContactError> {
        use ContactError::*;
        let progress = |search: &Self, lower_s, upper_s| Progress {
            queries: search.grid_len + search.interior.len(),
            evaluations: search.report.evaluations,
            roots: search.report.roots.each_ref().map(Vec::len),
            function: k,
            lower_s,
            upper_s,
        };
        if self.report.roots.iter().map(Vec::len).sum::<usize>() >= 512 {
            return Err(RootLimit(progress(self, a, b)));
        }
        for _ in 0..self.controls.max_iterations {
            let mid = a + (b - a) / 2.;
            if mid <= a || mid >= b {
                return Err(Resolution(progress(self, a, b)));
            }
            // Each bisection stays strictly inside its grid cell. Only
            // different functions can share an interior source query.
            self.interior.insert(mid.to_bits());
            self.report.evaluations += 1;
            self.report.queries = self.grid_len + self.interior.len();
            if self.report.evaluations + self.report.queries > self.controls.max_evaluations {
                return Err(EvaluationLimit(progress(self, a, b)));
            }
            let value = at(mid)?;
            if !value.is_finite() {
                return Err(NonfiniteMargin {
                    utc_s: mid,
                    function: k,
                });
            }
            if value == 0. {
                a = mid;
                b = mid;
            }
            if b - a <= self.controls.time_tolerance_s {
                return Ok(Root {
                    lower_s: a,
                    upper_s: b,
                    midpoint_s: mid,
                    rising: left < 0.,
                    margin: value,
                });
            }
            if (left < 0.) != (value < 0.) {
                b = mid;
            } else {
                a = mid;
            }
        }
        Err(IterationLimit(progress(self, a, b)))
    }
}

pub fn search(
    source: &Source,
    grid: &[f64],
    radii: DiskRadii,
    controls: ContactControls,
) -> Result<Report, ContactError> {
    search_records(source, Records::new(grid), radii, controls)
}

/// Same search over borrowed, possibly unaligned J2000 UTC seconds.
pub fn search_records(
    source: &Source,
    times: Records<'_, f64>,
    radii: DiskRadii,
    controls: ContactControls,
) -> Result<Report, ContactError> {
    use ContactError::*;
    let n = times.len();
    if !(2..=10001).contains(&n) {
        return Err(GridSize);
    }
    if !(1..=128).contains(&controls.max_iterations) {
        return Err(InvalidIterations);
    }
    if !(4 * n..=100000).contains(&controls.max_evaluations) {
        return Err(InvalidBudget);
    }
    if !controls.near_zero_margin.is_finite() || controls.near_zero_margin < 0. {
        return Err(InvalidNearZero);
    }
    let positive = |x: f64| x.is_finite() && x > 0.;
    if !positive(controls.time_tolerance_s) {
        return Err(InvalidTolerance);
    }
    if !positive(radii.source_km) {
        return Err(InvalidSourceRadius);
    }
    if !positive(radii.occulter_km) {
        return Err(InvalidOcculterRadius);
    }
    let first = times.get(0).unwrap();
    let last = times.get(n - 1).unwrap();
    if !first.is_finite() {
        return Err(InvalidTime(0));
    }
    if !last.is_finite() {
        return Err(InvalidTime(n - 1));
    }
    if first < source.first() || last > source.last() {
        return Err(OutsideAnchors);
    }
    if last - first > 86400. {
        return Err(SpanTooLong);
    }
    // Provider.covers_span? and PackedTimeline require continuous EOP and
    // pole tables with one UTC offset. Endpoint coverage therefore suffices
    // for the intervening epochs. Inertial margins need no rotation.
    for utc_s in [first, last] {
        source
            .orientation(utc_s)
            .map_err(|error| Orientation { utc_s, error })?;
    }
    let at = |t| {
        let r = Epoch::native(t)
            .and_then(|epoch| source.position_at(epoch))
            .map_err(Orbit)?;
        margins(r.position_km, source.sun_position(t).map_err(Sun)?, radii)
            .map_err(|depth| Geometry { utc_s: t, depth })
    };
    let mut search = Search {
        grid_len: n,
        interior: HashSet::new(),
        controls,
        report: Report {
            queries: n,
            evaluations: 3 * n,
            roots: Default::default(),
        },
    };
    let mut previous: Option<(f64, V)> = None;
    for (i, t) in times.iter().enumerate() {
        if !t.is_finite() {
            return Err(InvalidTime(i));
        }
        let values = at(t)?;
        for (function, v) in values.into_iter().enumerate() {
            if !v.is_finite() {
                return Err(NonfiniteMargin { utc_s: t, function });
            }
            if v.abs() <= controls.near_zero_margin {
                return Err(NearZero { utc_s: t, function });
            }
        }
        if let Some((start, left)) = previous {
            if t <= start {
                return Err(Unordered(i));
            }
            for k in 0..3 {
                if (left[k] < 0.) != (values[k] < 0.) {
                    let root = search.refine(start, t, left[k], k, |mid| Ok(at(mid)?[k]))?;
                    search.report.roots[k].push(root);
                }
            }
        }
        previous = Some((t, values));
    }
    Ok(search.report)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn last_midpoint_is_charged_before_resolution() {
        let mut s = Search {
            grid_len: 2,
            interior: HashSet::new(),
            controls: ContactControls {
                max_iterations: 12,
                max_evaluations: 32,
                time_tolerance_s: 0.01,
                near_zero_margin: 0.,
            },
            report: Report {
                queries: 2,
                evaluations: 6,
                roots: Default::default(),
            },
        };
        let root = s.refine(0., 20., -1., 0, |t| Ok(t - 3.)).unwrap();
        assert_eq!((s.report.queries, s.report.evaluations), (14, 18));
        assert!(root.lower_s < 3. && root.upper_s > 3. && root.upper_s - root.lower_s <= 0.01);
        assert_eq!(root.midpoint_s, (root.lower_s + root.upper_s) / 2.);
        assert!(root.rising);
        assert!(matches!(
            s.refine(1., 1_f64.next_up(), -1., 1, |_| panic!()),
            Err(ContactError::Resolution(Progress { function: 1, .. }))
        ));
        s.controls.max_iterations = 11;
        s.controls.max_evaluations = 100;
        assert!(matches!(
            s.refine(0., 20., -1., 1, |t| Ok(t - 3.)),
            Err(ContactError::IterationLimit(Progress {
                queries: 14,
                evaluations: 29,
                ..
            }))
        ));
        let exact = s.refine(0., 1., 1., 2, |t| Ok(0.5 - t)).unwrap();
        assert_eq!(
            exact,
            Root {
                lower_s: 0.5,
                upper_s: 0.5,
                midpoint_s: 0.5,
                rising: false,
                margin: 0.
            }
        );
        s.report.roots[1].resize(512, root);
        assert!(matches!(
            s.refine(0., 1., 1., 0, |_| panic!()),
            Err(ContactError::RootLimit(Progress {
                roots: [0, 512, 0],
                ..
            }))
        ));
    }
}
