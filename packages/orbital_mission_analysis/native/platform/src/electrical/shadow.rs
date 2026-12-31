//! ABI 11 receiver tuples and native-endian clearance rows.
use crate::{decode, disks, Binary, Handle};
use orbital_mission_analysis_solar::shadow::{
    self,
    clearance::{self, Ball},
    Frame, Receiver, Wiring,
};
#[derive(rustler::NifTuple)]
pub(crate) struct Scene {
    fixed: Option<Frame>,
    panels: Vec<Receiver>,
    wiring: Vec<Wiring>,
    resistance: f64,
    minimum: bool,
    seconds: Vec<f64>,
}
impl From<Scene> for shadow::Scene {
    fn from(
        Scene {
            fixed,
            panels,
            wiring,
            resistance,
            minimum,
            seconds,
        }: Scene,
    ) -> Self {
        Self {
            fixed,
            panels,
            wiring,
            resistance,
            minimum,
            seconds,
        }
    }
}
#[rustler::nif(schedule = "DirtyCpu")]
fn shadow_grid(
    handle: Handle,
    grid: Binary,
    radii: (f64, f64),
    fixed: Frame,
    panels: Vec<clearance::Receiver>,
    cells: Binary,
) -> Option<(Vec<u64>, usize)> {
    let source = decode(handle).ok()?;
    let (times, tail) = grid.as_chunks::<8>();
    if !tail.is_empty() || times.len() > 8192 || panels.len() > 64 {
        return None;
    }
    let (cells, tail) = cells.as_chunks::<48>();
    if !tail.is_empty() {
        return None;
    }
    clearance::grid(
        &source,
        times.iter().map(|b| f64::from_ne_bytes(*b)),
        disks(radii),
        fixed,
        &panels,
        cells.iter().map(|row| {
            let [start_s, end_s, x, y, z, reach_km] = row
                .as_chunks::<8>()
                .0
                .first_chunk::<6>()
                .unwrap()
                .map(f64::from_ne_bytes);
            Ball {
                start_s,
                end_s,
                center_km: [x, y, z],
                reach_km,
            }
        }),
    )
}
