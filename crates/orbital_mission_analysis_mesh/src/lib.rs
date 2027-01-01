//! Resource mesh. Every uniform tick is relative to the original phase start.
//! A mandatory edge wins a tie and is never removed for lack of a midpoint.

pub const LIMIT: usize = 200_000;
#[derive(Clone, Copy, Debug)]
pub struct Span {
    pub start_s: f64,
    pub stop_s: f64,
    pub step_s: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MeshError {
    Span,
    Step,
    TickLimit,
    Duration,
    BoundaryLimit,
}

impl core::fmt::Display for MeshError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Span => f.write_str("invalid mesh span"),
            Self::Step => f.write_str("invalid mesh step"),
            Self::TickLimit => f.write_str("mesh tick limit reached"),
            Self::Duration => f.write_str("invalid mesh duration"),
            Self::BoundaryLimit => f.write_str("mesh boundary limit reached"),
        }
    }
}

impl core::error::Error for MeshError {}

#[derive(Debug)]
pub struct Mesh(Vec<f64>);

impl Mesh {
    /// Edges outside the closed span are ignored. Stable sorting keeps the
    /// original signed zero at a tie. Mandatory edges may be adjacent floats.
    pub fn new(
        span: Span,
        boundaries: impl ExactSizeIterator<Item = f64>,
    ) -> Result<Self, MeshError> {
        let Span {
            start_s: start,
            stop_s: stop,
            step_s: step,
        } = span;
        if start.partial_cmp(&stop) != Some(std::cmp::Ordering::Less) {
            return Err(MeshError::Span);
        }
        if step.is_nan() || step <= 0. {
            return Err(MeshError::Step);
        }
        let last = ((stop - start) / step).ceil();
        if last.is_nan() || last > LIMIT as f64 {
            return Err(MeshError::TickLimit);
        }
        if stop - start > 86400. {
            return Err(MeshError::Duration);
        }
        if boundaries.len() > 20000 {
            return Err(MeshError::BoundaryLimit);
        }
        let mut edges = vec![start, stop];
        edges.extend(boundaries.filter(|&x| x >= start && x <= stop));
        edges.sort_by(|a, b| a.partial_cmp(b).unwrap());
        edges.dedup();
        let mut times = Vec::with_capacity(last as usize + edges.len());
        let mut i = 0;
        // SampleMesh tests against the previous mandatory edge, even if
        // adjacent uniform ticks round to the same representable epoch.
        let mut prev = start;
        for edge in edges {
            while i <= last as usize {
                let tick = start + i as f64 * step;
                if tick > edge {
                    break;
                }
                i += 1;
                if tick == edge {
                    break;
                }
                if midpoint(prev, tick).is_some() && midpoint(tick, edge).is_some() {
                    times.push(tick);
                }
            }
            times.push(edge);
            prev = edge;
        }

        if times.len() > LIMIT + 1 {
            return Err(MeshError::TickLimit);
        }
        Ok(Self(times))
    }
    pub fn epochs(&self) -> &[f64] {
        &self.0
    }
    pub fn into_epochs(self) -> Vec<f64> {
        self.0
    }
    /// Number of intervals and longest interval in seconds.
    pub fn stats(&self) -> (usize, f64) {
        (
            self.0.len() - 1,
            self.0.windows(2).map(|w| w[1] - w[0]).fold(0., f64::max),
        )
    }
}
#[inline]
pub fn midpoint(a: f64, b: f64) -> Option<f64> {
    let t = a + (b - a) / 2.;
    (a < t && t < b).then_some(t)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn mandatory_edges_win() {
        let span = Span {
            start_s: -0.,
            stop_s: 3.25,
            step_s: 1.,
        };
        for x in [1.0_f64.next_down(), 1., 1.0_f64.next_up()] {
            let m = Mesh::new(span, [x, 0., x, 2., -1., 4.].into_iter()).unwrap();
            assert_eq!(m.epochs(), [0., x, 2., 3., 3.25]);
            assert!(m.epochs()[0].is_sign_negative());
            assert_eq!(m.stats(), (4, x.max(2. - x)));
        }
        let x = 1.0_f64.next_up();
        let m = Mesh::new(span, [1., x].into_iter()).unwrap();
        assert_eq!(m.epochs()[1..3], [1., x]);
        assert!(midpoint(1., x).is_none());
    }
    #[test]
    fn rounded_ticks_are_not_deduplicated() {
        let m = Mesh::new(
            Span {
                start_s: 1e16,
                stop_s: 1e16 + 20.,
                step_s: 1.,
            },
            std::iter::empty(),
        )
        .unwrap();
        assert!(m.epochs().windows(2).any(|w| w[0] == w[1]));
    }
    #[test]
    fn caps_apply_before_and_after_merging() {
        let span = Span {
            start_s: 0.,
            stop_s: 86400.,
            step_s: 1.,
        };
        let build = |s| Mesh::new(s, std::iter::empty());
        assert_eq!(build(span).unwrap().stats(), (86400, 1.));
        assert_eq!(
            build(Span {
                stop_s: 86401.,
                ..span
            })
            .unwrap_err(),
            MeshError::Duration
        );
        let max = Span {
            stop_s: 50000.,
            step_s: 0.25,
            ..span
        };
        assert_eq!(build(max).unwrap().stats().0, LIMIT);
        assert_eq!(
            Mesh::new(max, [0.125].into_iter()).unwrap_err(),
            MeshError::TickLimit
        );
        assert_eq!(
            build(Span { step_s: 0.1, ..max }).unwrap_err(),
            MeshError::TickLimit
        );
        assert_eq!(
            Mesh::new(span, std::iter::repeat_n(1., 20001)).unwrap_err(),
            MeshError::BoundaryLimit
        );
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<MeshError>();
};
