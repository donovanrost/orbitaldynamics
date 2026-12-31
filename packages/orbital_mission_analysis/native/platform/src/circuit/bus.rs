//! ABI 11 direct-bus decoding and accepted endpoint reports.
use super::{Batch, Cell, State};
use crate::{decode, electrical::Direct, grid, motion, Binary, Handle, Model, Pose, Report, Stop};
use orbital_mission_analysis_power_loop::direct::{self, Bus, Progress};
use orbital_mission_analysis_solar::orbit;

#[derive(rustler::NifMap)]
struct Summary {
    batch: Batch,
    latch: usize,
    shed: Vec<f64>,
    total: f64,
    worst: f64,
    reserve_low: f64,
    min_v: f64,
    max_v: f64,
    first: Option<(f64, f64, f64, f64, Vec<f64>)>,
}

fn wire_stop(stop: direct::Stop) -> Stop {
    match stop {
        direct::Stop::EpochResolution => Stop::EpochResolution,
        direct::Stop::SolarInput => Stop::SolarInput,
        direct::Stop::Battery(_) => Stop::BatteryCheck,
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn battery_bus(
    source: Handle,
    span: grid::Span,
    boundaries: Binary,
    model: (Model, Direct, Option<crate::electrical::shadow::Scene>),
    pose: Pose,
    loads: (f64, Vec<f64>),
    initial: (Cell, State, usize, Vec<f64>, f64),
) -> Option<(Summary, Vec<f64>, usize)> {
    let source = decode(source).ok()?;
    let (model, array, scene) = model;
    let (panels, command) = pose;
    let (c, state, latch, shed, total_wh) = initial;
    let (load, groups) = loads;
    let temp = c.temperature?;
    let pack = c.pack.as_ref()?;
    // Keep ABI preflight ahead of mesh allocation and scene preparation.
    if shed.len() != groups.len() || state.0 < pack.cell().reserve {
        return None;
    }
    let bus = Bus::new(pack, temp, load, &groups).ok()?;
    let mesh = grid::mesh(span, &boundaries)?;
    let sampler = orbit::Direct::new(
        &source,
        crate::disks(model.radii),
        model.rated().irradiance,
        panels,
        command.map(motion::phase),
        array.0,
        scene.map(Into::into),
    );
    let mut batch = Batch::new(state, span.0);
    let initial = Progress {
        state: batch.initial(),
        latch,
        shed_wh: shed,
        total_wh,
    };
    let result = bus
        .replay(&mesh, sampler, initial, |end, step| {
            let s = step.state;
            batch.commit(
                (
                    s.soc,
                    s.polarization_v,
                    s.throughput_ah,
                    s.heat_j,
                    s.curtailed_wh,
                ),
                end,
            );
        })
        .ok()?;
    batch.stop = result.stop.map(wire_stop);
    let (min_v, max_v) = result.voltage_v.unwrap_or((f64::MAX, 0.));
    let summary = Summary {
        batch,
        latch: result.progress.latch,
        shed: result.progress.shed_wh,
        total: result.progress.total_wh,
        worst: result.worst_wh,
        reserve_low: result.low_soc,
        min_v,
        max_v,
        first: result
            .first
            .map(|f| (f.start_s, f.end_s, f.low_soc, f.amount_wh, f.groups_wh)),
    };
    Some((summary, result.shadow_s, result.partial))
}

#[test]
fn prefix_reasons_keep_the_wire_tags() {
    use direct::Failure::*;
    assert_eq!(
        wire_stop(direct::Stop::EpochResolution),
        Stop::EpochResolution
    );
    assert_eq!(wire_stop(direct::Stop::SolarInput), Stop::SolarInput);
    for reason in [
        Domain, Shortfall, PieceLimit, NoProgress, Reserve, NonFinite,
    ] {
        assert_eq!(wire_stop(direct::Stop::Battery(reason)), Stop::BatteryCheck);
    }
}
