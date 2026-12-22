//! Resource mesh. Every uniform tick is relative to the original phase start.
//! A mandatory edge wins a tie and is never removed for lack of a midpoint.
use rustler::Binary;

pub const LIMIT: usize = 200_000;
pub type Span = (f64, f64, f64);

pub fn epochs((start, stop, step): Span, boundaries: &[u8]) -> Option<Vec<f64>> {
    let last = ((stop - start) / step).ceil();
    if !(start < stop && step > 0. && last <= LIMIT as f64 && stop - start <= 86400.)
        || boundaries.len() > 8 * 20_000
        || !boundaries.len().is_multiple_of(8)
    {
        return None;
    }
    let mut edges = vec![start, stop];
    edges.extend(
        boundaries
            .as_chunks::<8>()
            .0
            .iter()
            .map(|b| f64::from_ne_bytes(*b))
            .filter(|&x| x >= start && x <= stop),
    );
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
    (times.len() <= LIMIT + 1).then_some(times)
}
pub fn midpoint(a: f64, b: f64) -> Option<f64> {
    let t = a + (b - a) / 2.;
    (a < t && t < b).then_some(t)
}
#[rustler::nif(schedule = "DirtyCpu")]
fn stats(span: Span, boundaries: Binary) -> Option<(usize, f64)> {
    let times = epochs(span, &boundaries)?;
    Some((
        times.len() - 1,
        times.windows(2).map(|w| w[1] - w[0]).fold(0., f64::max),
    ))
}
#[rustler::nif(schedule = "DirtyCpu")]
fn diagnostic_epochs(span: Span, boundaries: Binary) -> Option<Vec<f64>> {
    epochs(span, &boundaries)
}
#[test]
fn edges_win() {
    let next = 1.0_f64.next_up();
    assert_eq!(
        epochs((0., 3., 1.), &next.to_ne_bytes()).unwrap(),
        [0., next, 2., 3.]
    );
    assert!(epochs((0., 86400., 0.001), &[]).is_none());
}
