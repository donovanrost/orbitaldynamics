//! Synthetic circular trajectory with a stationary distant Sun. All times UTC
//! seconds from J2000. The attitude command is sampled at each mesh midpoint.
use orbital_attitude_articulation::{
    Axis, Drive, Joint, JointState, Mode, Travel,
    enclosure::{Cone, Decline, Proof},
};
use orbital_mission_analysis_articulated::{
    Model, Options, Outcome, Panel, Refusal, Stop, Tracking,
};
use orbital_mission_analysis_mesh::{Mesh, Span};
use orbital_mission_analysis_power_balance::{State, Store};
use orbital_mission_analysis_solar::{Bus, Irradiance, orbit::Rated};
use orbital_orientation::{DailyRow, Days, Grid, Pole, Policy, Records, Table};
use orbital_trajectory::{DiskRadii, OrbitSample, Reconstruction, Samples, Source, SunSample};
use std::f64::consts::TAU;
const X: [f64; 3] = [1., 0., 0.];
const Y: [f64; 3] = [0., 1., 0.];
const Z: [f64; 3] = [0., 0., 1.];

fn axis(axis: [f64; 3], limit: f64, angle_deg: f64, rate_deg_s: f64) -> Axis {
    Axis {
        joint: Joint {
            axis,
            travel: Travel {
                min_deg: -limit,
                max_deg: limit,
            },
            max_rate_deg_s: 2.,
            max_accel_deg_s2: 1.,
        },
        state: JointState {
            angle_deg,
            rate_deg_s,
        },
        setting_deg: None,
    }
}
fn mesh(stop_s: f64) -> Mesh {
    Mesh::new(
        Span {
            start_s: 0.,
            stop_s,
            step_s: 60.,
        },
        [4., 17.5, 95.].into_iter(),
    )
    .unwrap()
}
fn main() {
    let days = [0., 86400.]
        .map(|utc_s| DailyRow::new(utc_s, 32., -32., [0.; 2], [0.; 2], Policy::default()));
    let table = || {
        let pole = Pole {
            grid: Grid {
                first_tt_s: 0.,
                step_s: 86400.,
                samples: Records::new(&[[0.; 3]; 6]),
            },
            last_tt_s: 86400.,
            bias: [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]],
        };
        Table::new(pole, None, Some(Days::new(Records::new(&days)).unwrap())).unwrap()
    };
    let sun = [0., 6000.].map(|utc_s| SunSample {
        utc_s,
        position_km: [1.5e8, 0., 0.],
    });
    let anchors: Vec<_> = (0..=100)
        .map(|i| {
            let utc_s = 60. * f64::from(i);
            let rate = TAU / 6000.;
            let (s, c) = (utc_s * rate).sin_cos();
            OrbitSample {
                utc_s,
                position_km: [7000. * c, 7000. * s, 0.],
                velocity_km_s: [-7000. * rate * s, 7000. * rate * c, 0.],
            }
        })
        .collect();
    let source = Source::new(
        table(),
        Samples::new(&sun).unwrap(),
        Samples::new(&anchors).unwrap(),
        60.,
        Reconstruction::cubic(),
    )
    .unwrap();
    let model = Model {
        source: &source,
        radii: DiskRadii {
            source_km: 695700.,
            occulter_km: 6378.,
        },
        rated: Rated {
            irradiance: Irradiance {
                watts_m2: 1000.,
                reference_km: None,
            },
            bus: Bus {
                efficiency: 0.8,
                input_limit_w: None,
            },
        },
        phase: None,
        store: Store {
            capacity_wh: 50.,
            reserve_wh: 2.,
            charge_efficiency: 1.,
            discharge_efficiency: 1.,
            max_charge_bus_w: None,
            max_discharge_bus_w: None,
        },
        load_w: 10.,
        phase_w: 0.,
    };
    let initial = State {
        energy_wh: 20.,
        ..State::default()
    };
    let outer = axis(Z, 170., 10., 2.);
    // Exactly at the braking point the joint stops without reversing.
    let brake = outer.execute(Some(12.), 4.);
    assert_eq!(brake, outer.execute(None, 4.));
    assert_eq!(brake.end.angle_deg, 12.);
    // A goal behind that point requires reversal after two seconds.
    let reversal = outer.execute(Some(8.), 4.);
    assert_eq!(reversal.midpoint_deg, 12.);
    assert_eq!(reversal.end.rate_deg_s, -2.);
    let drive = Drive::new(X, Mode::Track, &[outer]).unwrap();
    let panel = Panel {
        drive,
        effective_area_m2: 0.01,
        tracking: Tracking::default(),
    };
    let pair = Drive::new(
        X,
        Mode::Track,
        &[axis(Z, 540., 359., 0.), axis(Y, 200., 0., 0.)],
    )
    .unwrap();
    assert_eq!(pair.pose(X).targets_deg, [360., 0.]);
    assert!(pair.pose(Z).singular);
    let lit = mesh(1200.);
    for (d, cone, reason) in [
        (drive, Cone::new(Z, 0.01), Decline::Singular),
        (pair, Cone::new(X, 0.01), Decline::Ambiguous),
        (drive, Cone::new(X, 0.5), Decline::Conditioning),
    ] {
        let run = model
            .replay(
                &lit,
                vec![Panel { drive: d, ..panel }],
                initial,
                Options {
                    cone: Some(cone),
                    ..Options::default()
                },
                |_, _, _| {},
            )
            .unwrap();
        assert_eq!(run.outcome, Outcome::Declined(reason));
        assert_eq!(run.accepted, lit.stats().0);
    }
    // In the first fifth of the orbit the spacecraft is sunward. Parallax
    // is at most asin(7001 / 1.5e8), safely below this 0.001 rad cone.
    let prefix = model
        .replay(
            &lit,
            vec![panel],
            initial,
            Options {
                cone: Some(Cone::new(X, 0.001)),
                ..Options::default()
            },
            |_, _, _| {},
        )
        .unwrap();
    let Outcome::Enclosed(proofs) = prefix.outcome else {
        panic!("expected enclosure")
    };
    let skip = prefix.accepted;
    assert_eq!(skip, 2);
    let start = lit.epochs()[skip];
    assert_eq!(start, 17.5);
    let floor_w = 8. * proofs[0].cosine_floor;
    let hours = (1200. - start) / 3600.;
    let lower_wh = prefix.battery.energy_wh + (floor_w - model.load_w) * hours;
    let mut generated_wh = 0.;
    let tail = model
        .replay(
            &lit,
            prefix.panels,
            prefix.battery,
            Options {
                skip,
                audit: Some(&proofs),
                ..Options::default()
            },
            |span, w, _| {
                assert!(w >= floor_w);
                generated_wh += w * span.duration_s() / 3600.;
            },
        )
        .unwrap();
    assert_eq!(tail.stop, None);
    assert_eq!(tail.accepted + skip, lit.stats().0);
    assert!(
        generated_wh >= floor_w * hours
            && tail.battery.energy_wh >= lower_wh
            && lower_wh > model.store.reserve_wh
    );
    let exact = model
        .replay(&lit, vec![panel], initial, Options::default(), |_, _, _| {})
        .unwrap();
    assert_eq!((tail.panels, tail.battery), (exact.panels, exact.battery));
    println!(
        "{} bounded intervals from {start} s, {generated_wh:.9} Wh generated, {:.9} Wh remaining (lower bound {lower_wh:.9} Wh)",
        tail.accepted, tail.battery.energy_wh
    );
    let full = mesh(3000.);
    let mut eclipse = None;
    let run = model
        .replay(
            &full,
            vec![panel],
            initial,
            Options::default(),
            |span, w, _| {
                if w == 0. {
                    eclipse.get_or_insert(span.start_s);
                }
            },
        )
        .unwrap();
    assert!(eclipse.is_some());
    let mut tight = model;
    tight.store.reserve_wh = 18.5;
    let mut committed = 0;
    let stopped = tight
        .replay(
            &full,
            vec![panel],
            initial,
            Options::default(),
            |_, _, _| committed += 1,
        )
        .unwrap();
    assert_eq!(stopped.stop, Some(Stop::BatteryCheck));
    assert_eq!(stopped.accepted, committed);
    assert!(stopped.battery.energy_wh >= 18.5);
    let refusal = full.epochs()[committed];
    // In eclipse there is no generation. Check the first denied withdrawal.
    assert!(refusal >= eclipse.unwrap());
    assert!(
        stopped.battery.energy_wh - 10. * (full.epochs()[committed + 1] - refusal) / 3600. < 18.5
    );
    let resumed = model
        .replay(
            &full,
            stopped.panels,
            stopped.battery,
            Options {
                skip: committed,
                ..Options::default()
            },
            |_, _, _| {},
        )
        .unwrap();
    assert_eq!(resumed.stop, None);
    assert_eq!((resumed.panels, resumed.battery), (run.panels, run.battery));
    println!("first reserve refusal at {refusal} s after {committed} accepted intervals");
    check_errors(model, panel, initial);
    check_precedence(model, panel, initial);
}

fn check_errors(model: Model<'_>, panel: Panel, initial: State) {
    let lit = mesh(120.);
    let invalid = [Proof {
        bounds: vec![],
        cosine_floor: 0.,
    }];
    let audit = Options {
        audit: Some(&invalid),
        ..Options::default()
    };
    let stopped = model
        .replay(&lit, vec![panel], initial, audit, |_, _, _| panic!())
        .unwrap();
    assert_eq!(stopped.stop, Some(Stop::Enclosure { panel: 0 }));
    assert_eq!(stopped.battery, initial);
    assert_eq!(stopped.panels, [panel]);
    let empty = model
        .replay(
            &lit,
            vec![panel],
            initial,
            Options {
                skip: lit.stats().0,
                ..audit
            },
            |_, _, _| panic!(),
        )
        .unwrap();
    assert_eq!(empty.stop, None);
    for (options, error) in [
        (
            Options {
                skip: usize::MAX,
                ..audit
            },
            Refusal::Skip,
        ),
        (
            Options {
                cone: Some(Cone::new(X, 0.01)),
                ..audit
            },
            Refusal::ProbeConflict,
        ),
        (
            Options {
                audit: Some(&[]),
                ..audit
            },
            Refusal::AuditCount,
        ),
    ] {
        assert_eq!(
            model
                .replay(&lit, vec![panel], initial, options, |_, _, _| panic!())
                .unwrap_err(),
            error
        );
    }
}

fn check_precedence(mut model: Model<'_>, panel: Panel, initial: State) {
    let lit = mesh(120.);
    // Earlier failures must win even when the load alone would empty the store.
    model.load_w = 1e9;
    model.rated.irradiance.watts_m2 = 1e18;
    let mut outside = model;
    outside.phase = Some(orbital_attitude_phase::Phase {
        origin_s: 0.,
        start_s: 2.,
        stop_s: 120.,
        wxyz: [1., 0., 0., 0.],
        rate_deg_s: [0.; 3],
        accel_deg_s2: [0.; 3],
    });
    let mut inside = outside;
    inside.radii.occulter_km = 8000.;
    let gap = Mesh::new(
        Span {
            start_s: 0.,
            stop_s: 120.,
            step_s: 60.,
        },
        [0.0_f64.next_up()].into_iter(),
    )
    .unwrap();
    for (m, grid, expected) in [
        (inside, &gap, Stop::EpochResolution),
        (inside, &lit, Stop::Geometry),
        (outside, &lit, Stop::Rotation),
        (model, &lit, Stop::Conversion),
    ] {
        let failed = m
            .replay(
                grid,
                vec![panel],
                initial,
                Options::default(),
                |_, _, _| panic!(),
            )
            .unwrap();
        assert_eq!(failed.stop, Some(expected));
        assert_eq!(failed.panels, [panel]);
        assert_eq!(failed.battery, initial);
    }
}
