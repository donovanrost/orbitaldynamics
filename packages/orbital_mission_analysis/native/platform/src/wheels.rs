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
    Some(
        wheel::replay(&mesh, [w, x, y, z], torque.into(), differential, &rotors)
            .ok()?
            .into_iter()
            .map(|s| (s.final_nms, s.low_nms, s.high_nms, s.peak_abs_nms))
            .collect(),
    )
}
