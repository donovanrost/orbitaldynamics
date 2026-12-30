//! ABI 11 native-endian mandatory edge decoding.
pub use orbital_mission_analysis_mesh::midpoint;
use orbital_mission_analysis_mesh::{Mesh, Span as Phase};
use rustler::Binary;
pub type Span = (f64, f64, f64);
pub fn mesh((start_s, stop_s, step_s): Span, boundaries: &[u8]) -> Option<Mesh> {
    let (rows, tail) = boundaries.as_chunks::<8>();
    if !tail.is_empty() {
        return None;
    }
    Mesh::new(
        Phase {
            start_s,
            stop_s,
            step_s,
        },
        rows.iter().map(|b| f64::from_ne_bytes(*b)),
    )
    .ok()
}
pub fn epochs(span: Span, boundaries: &[u8]) -> Option<Vec<f64>> {
    Some(mesh(span, boundaries)?.into_epochs())
}
#[rustler::nif(schedule = "DirtyCpu")]
fn stats(span: Span, boundaries: Binary) -> Option<(usize, f64)> {
    Some(mesh(span, &boundaries)?.stats())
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

#[test]
fn mesh_refusals_return_none() {
    for (span, bytes) in [
        ((1., 0., 1.), 0),
        ((0., 1., 0.), 0),
        ((0., 1., 1e-6), 0),
        ((0., 86401., 1.), 0),
        ((0., 1., 1.), 20001 * 8),
        ((0., 1., 1.), 7),
    ] {
        assert!(mesh(span, &vec![0; bytes]).is_none());
    }
}
