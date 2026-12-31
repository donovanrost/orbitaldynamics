//! ABI 11 conversion and accepted-prefix reporting for articulated panels.
use super::{decode, grid, motion, Handle, Model, Report, Stop, Summary};
use orbital_attitude_articulation::{
    enclosure::{Cone, Decline, Proof},
    Axis, Drive, Joint, JointState, Mode, Travel,
};
use orbital_mission_analysis_articulated::{self as replay, Options, Outcome, Panel, Tracking};
use rustler::Binary;
type Triple = (f64, f64, f64);
type WireJoint = (Triple, f64, f64, f64, f64, Option<f64>);
type Pair = (f64, f64);
type WirePanel = (Triple, f64, bool, Vec<WireJoint>, Vec<Pair>, Totals);
type WireProof = Vec<(Vec<Pair>, f64)>;
type Output = (Summary, Vec<(Vec<Pair>, Totals)>, Reason, Option<WireProof>);
#[derive(rustler::NifTuple)]
struct Totals {
    ideal_j_m2: f64,
    achieved_j_m2: f64,
    travel_s: f64,
    lag_s: f64,
    singular_s: f64,
    commanded_s: f64,
    joint_limited_s: f64,
    peak_rate_deg_s: f64,
    peak_accel_deg_s2: f64,
}
impl From<Totals> for Tracking {
    fn from(t: Totals) -> Self {
        Self {
            ideal_j_m2: t.ideal_j_m2,
            achieved_j_m2: t.achieved_j_m2,
            travel_s: t.travel_s,
            lag_s: t.lag_s,
            singular_s: t.singular_s,
            commanded_s: t.commanded_s,
            joint_limited_s: t.joint_limited_s,
            peak_rate_deg_s: t.peak_rate_deg_s,
            peak_accel_deg_s2: t.peak_accel_deg_s2,
        }
    }
}
impl From<Tracking> for Totals {
    fn from(t: Tracking) -> Self {
        Self {
            ideal_j_m2: t.ideal_j_m2,
            achieved_j_m2: t.achieved_j_m2,
            travel_s: t.travel_s,
            lag_s: t.lag_s,
            singular_s: t.singular_s,
            commanded_s: t.commanded_s,
            joint_limited_s: t.joint_limited_s,
            peak_rate_deg_s: t.peak_rate_deg_s,
            peak_accel_deg_s2: t.peak_accel_deg_s2,
        }
    }
}
#[derive(Clone, Copy, Debug, PartialEq, rustler::NifUnitEnum)]
enum Reason {
    Exact,
    Singular,
    Ambiguous,
    Conditioning,
    Unresolved,
    Transient,
    Enclosed,
}

fn panel((n, effective_area_m2, track, defs, positions, totals): WirePanel) -> Option<Panel> {
    let count = defs.len();
    if count > 2 || positions.len() != count {
        return None;
    }
    let mut axes = [Axis::default(); 2];
    for (
        slot,
        (
            (axis, min_deg, max_deg, max_rate_deg_s, max_accel_deg_s2, setting_deg),
            (angle_deg, rate_deg_s),
        ),
    ) in axes.iter_mut().zip(defs.into_iter().zip(positions))
    {
        *slot = Axis {
            joint: Joint {
                axis: axis.into(),
                travel: Travel { min_deg, max_deg },
                max_rate_deg_s,
                max_accel_deg_s2,
            },
            state: JointState {
                angle_deg,
                rate_deg_s,
            },
            setting_deg,
        };
    }
    let mode = if track { Mode::Track } else { Mode::Commanded };
    Some(Panel {
        drive: Drive::new(n.into(), mode, &axes[..count]).ok()?,
        effective_area_m2,
        tracking: totals.into(),
    })
}

fn stop(s: replay::Stop) -> Stop {
    match s {
        replay::Stop::EpochResolution => Stop::EpochResolution,
        replay::Stop::BatteryCheck => Stop::BatteryCheck,
        replay::Stop::Rotation
        | replay::Stop::Geometry
        | replay::Stop::Conversion
        | replay::Stop::Enclosure { .. } => Stop::SolarInput,
    }
}

fn outcome(value: Outcome) -> (Reason, Option<WireProof>) {
    let reason = match value {
        Outcome::Exact => Reason::Exact,
        Outcome::Transient => Reason::Transient,
        Outcome::Unresolved => Reason::Unresolved,
        Outcome::Declined(Decline::Singular) => Reason::Singular,
        Outcome::Declined(Decline::Ambiguous) => Reason::Ambiguous,
        Outcome::Declined(Decline::Conditioning) => Reason::Conditioning,
        Outcome::Enclosed(rows) => {
            return (
                Reason::Enclosed,
                Some(
                    rows.into_iter()
                        .map(|p| {
                            (
                                p.bounds
                                    .into_iter()
                                    .map(|b| (b.min_deg, b.max_deg))
                                    .collect(),
                                p.cosine_floor,
                            )
                        })
                        .collect(),
                ),
            )
        }
    };
    (reason, None)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn articulated(
    source: Handle,
    (span, boundaries, skip): (grid::Span, Binary, usize),
    m: Model,
    (panels, cmd): (Vec<WirePanel>, Option<motion::Command>),
    loads: Pair,
    state: (f64, f64, f64),
    (cone, audit): (Option<(Triple, f64)>, Option<WireProof>),
) -> Option<Output> {
    let source = decode(source).ok()?;
    let model = replay::Model {
        source: &source,
        radii: crate::disks(m.radii),
        rated: m.rated(),
        phase: cmd.map(motion::phase),
        store: m.store(),
        load_w: loads.0,
        phase_w: loads.1,
    };
    model.check_span(panels.len(), span.0, span.1).ok()?;
    let panels = panels.into_iter().map(panel).collect::<Option<Vec<_>>>()?;
    let mesh = grid::mesh(span, &boundaries)?;
    let mut acc = Summary::new(state, *mesh.epochs().get(skip)?);
    let audit = audit.map(|rows| {
        rows.into_iter()
            .map(|(bounds, cosine_floor)| Proof {
                bounds: bounds
                    .into_iter()
                    .map(|(min_deg, max_deg)| Travel { min_deg, max_deg })
                    .collect(),
                cosine_floor,
            })
            .collect::<Vec<_>>()
    });
    let options = Options {
        skip,
        cone: cone.map(|(axis, r)| Cone::new(axis.into(), r)),
        audit: audit.as_deref(),
    };
    let prefix = model
        .replay(&mesh, panels, acc.initial(), options, |s, _, step| {
            acc.accepted(step, s.end_s)
        })
        .ok()?;
    acc.stop = prefix.stop.map(stop);
    let (reason, proof) = outcome(prefix.outcome);
    let outputs = prefix
        .panels
        .into_iter()
        .map(|p| {
            (
                p.drive
                    .axes()
                    .iter()
                    .map(|j| (j.state.angle_deg, j.state.rate_deg_s))
                    .collect(),
                p.tracking.into(),
            )
        })
        .collect();
    Some((acc, outputs, reason, proof))
}
#[test]
fn wire_stops_and_declines() {
    use replay::Stop::*;
    for s in [Geometry, Rotation, Conversion, Enclosure { panel: 1 }] {
        assert_eq!(stop(s), Stop::SolarInput)
    }
    assert_eq!(stop(EpochResolution), Stop::EpochResolution);
    assert_eq!(stop(BatteryCheck), Stop::BatteryCheck);
    for (r, expected) in [
        (Decline::Ambiguous, Reason::Ambiguous),
        (Decline::Singular, Reason::Singular),
        (Decline::Conditioning, Reason::Conditioning),
    ] {
        assert_eq!(outcome(Outcome::Declined(r)), (expected, None));
    }
}
