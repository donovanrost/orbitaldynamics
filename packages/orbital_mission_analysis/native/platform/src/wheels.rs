use crate::grid;
use orbital_mission_analysis_hold::wheel;
use rustler::Binary;
type Triple = (f64, f64, f64);
type Rotor = (Triple, Triple, f64, f64);
type Summary = (f64, f64, f64, f64);

#[rustler::nif(schedule = "DirtyCpu")]
fn wheel_hold(
    span: grid::Span,
    boundaries: Binary,
    (w, x, y, z): (f64, f64, f64, f64),
    torque: Triple,
    differential: bool,
    rotors: Vec<Rotor>,
) -> Option<Vec<Summary>> {
    let mesh = grid::mesh(span, &boundaries)?;
    let rotors = rotors
        .into_iter()
        .map(|(axis, row, initial_nms, limit_nms)| wheel::Rotor {
            axis: axis.into(),
            allocation: row.into(),
            initial_nms,
            limit_nms,
        })
        .collect::<Vec<_>>();
    summaries(wheel::replay(
        &mesh,
        [w, x, y, z],
        torque.into(),
        differential,
        &rotors,
    ))
}

fn summaries(result: Result<Vec<wheel::Summary>, wheel::Failure>) -> Option<Vec<Summary>> {
    Some(
        result
            .ok()?
            .into_iter()
            .map(|s| (s.final_nms, s.low_nms, s.high_nms, s.peak_abs_nms))
            .collect(),
    )
}

#[test]
fn wheel_errors_have_no_partial_output() {
    for error in [
        wheel::Failure::Epoch(0),
        wheel::Failure::Limit { tick: 1, rotor: 0 },
    ] {
        assert_eq!(summaries(Err(error)), None);
    }
}
