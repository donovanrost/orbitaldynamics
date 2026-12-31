//! A rotating one-cell plate. The independent current check uses a fixed
//! terminal voltage and zero series resistance, so no root solve is needed.
use orbital_attitude_phase::Phase;
use orbital_mission_analysis_mesh::Mesh;
use orbital_mission_analysis_power_balance::{State, Store};
use orbital_mission_analysis_power_loop::{Error, Interval, Replay};
use orbital_mission_analysis_solar::{
    Bus, Irradiance,
    electrical::{Junction, OperatingChannel, OperatingString, Optics, Prepared},
    orbit::{Panels, Refusal, Regulated},
    shadow::{
        Scene,
        clearance::{self, Ball},
    },
};
use orbital_trajectory::{
    DiskRadii, Source,
    ephemeris::{Ephemeris, Epoch},
};

pub const RADII: DiskRadii = DiskRadii {
    source_km: 695700.,
    occulter_km: 6378.,
};
pub const STORE: Store = Store {
    capacity_wh: 50.,
    reserve_wh: 2.,
    charge_efficiency: 1.,
    discharge_efficiency: 1.,
    max_charge_bus_w: None,
    max_discharge_bus_w: None,
};

fn panels<'a>(source: &'a Source<'a>) -> Panels<'a> {
    Panels {
        source,
        radii: RADII,
        irradiance: Irradiance {
            watts_m2: 1000.,
            reference_km: None,
        },
        bus: Bus {
            efficiency: 0.8,
            input_limit_w: None,
        },
        panels: vec![((1., 0., 0.), 0.01)],
        phase: Some(Phase {
            origin_s: 0.,
            start_s: 0.,
            stop_s: 6000.,
            wxyz: [1., 0., 0., 0.],
            rate_deg_s: [0., 0., 0.01],
            accel_deg_s2: [0.; 3],
        }),
    }
}
fn electrical() -> Prepared {
    let string = OperatingString {
        panel: 0,
        parallel: 1,
        groups: vec![(1, 1.)],
        string_series_ohm: 0.,
        cell_series_ohm: 0.,
        blocking_v: 0.,
        bypass_v: 0.5,
        junction: Junction {
            reference_w_m2: 1000.,
            photocurrent_a: 5.,
            saturation_current_a: 1e-9,
            modified_ideality_v: 0.03,
            shunt_ohm: 1000.,
        },
    };
    Prepared::from_operating(
        Optics {
            iam_b: 0.,
            transmission: 1.,
            max_group_w_m2: 1500.,
        },
        vec![OperatingChannel {
            min_v: 0.4,
            max_v: 0.4,
            tracking_efficiency: 1.,
            conversion_efficiency: 1.,
            max_input_w: 10.,
            max_output_w: 10.,
            max_current_a: 10.,
            strings: vec![string],
        }],
    )
}

pub(super) fn installation() -> Scene {
    let axes = ((0., 1., 0.), (0., 0., 1.), (1., 0., 0.));
    let plate = vec![
        (-0.5, 0., 0.1),
        (0.5, 0., 0.1),
        (0.5, 1., 0.1),
        (-0.5, 1., 0.1),
    ];
    let rect = (0., 0., 1., 1.);
    let strings = vec![vec![vec![(rect, 1, 1, 1.)]]];
    Scene {
        fixed: None,
        panels: vec![(axes, vec![plate], strings, rect)],
        wiring: vec![(0, 1, 0.)],
        resistance: 0.,
        minimum: false,
        seconds: vec![0.],
    }
}

pub fn moving<'a>(source: &'a Source<'a>) -> Regulated<'a> {
    Regulated::new(panels(source), electrical(), Some(installation()))
}

pub fn check(source: &Source, mesh: &Mesh) {
    let mut rated = panels(source);
    assert!(rated.covered(0., 6000.));
    assert!(!rated.covered(-1., 6000.));
    let position = |t| {
        source
            .position_at(Epoch::native(t).unwrap())
            .unwrap()
            .position_km
    };
    let [x, y, _] = position(30.);
    let angle = (0.01_f64 * 30.).to_radians() + y.atan2(1.5e8 - x);
    assert!((rated.evaluate(30.).unwrap() - 8. * angle.cos()).abs() < 1e-12);
    rated.bus.input_limit_w = Some(5.);
    assert_eq!(rated.evaluate(30.), Ok(4.));
    rated.bus.input_limit_w = None;
    rated.irradiance.watts_m2 = 1e18;
    assert_eq!(rated.evaluate(30.), Err(Refusal::SolarInput));
    rated.radii.occulter_km = 8000.;
    rated.irradiance.watts_m2 = 1000.;
    assert_eq!(rated.evaluate(30.), Err(Refusal::SolarInput));
    let mut invalid = Regulated::new(
        rated,
        electrical(),
        Some(Scene {
            fixed: None,
            panels: vec![],
            wiring: vec![],
            resistance: 0.,
            minimum: false,
            seconds: vec![],
        }),
    );
    assert_eq!(invalid.evaluate(30.), Err(Refusal::Abort));
    // Only the first group overlaps the projected plate. A malformed
    // second group must never wrap its subdivision count during regrouping.
    let mut broken = installation();
    let (_, _, strings, _) = &mut broken.panels[0];
    strings[0][0].push(((0.8, 0., 1., 1.), usize::MAX, 2, 1.));
    let mut bad_layout = Regulated::new(panels(source), electrical(), Some(broken));
    assert_eq!(bad_layout.evaluate(30.), Err(Refusal::Abort));
    assert_eq!(bad_layout.shadow(), (&[0.][..], 0));

    let mut array = moving(source);
    let initial = State {
        energy_wh: 20.,
        ..State::default()
    };
    let mut cursor = Replay::new(&STORE, initial);
    let rows = mesh.epochs().windows(2).take(50).map(|t| Interval {
        start_s: t[0],
        end_s: t[1],
        input: (),
        load_w: Some(1.),
        phase_w: Some(0.),
        temperature_k: None,
    });
    let mut bad = rows.clone().next().unwrap();
    bad.load_w = None;
    assert!(matches!(
        cursor.propose(&mut array, &bad),
        Err(Error::Storage(_))
    ));
    assert_eq!(array.shadow(), (&[0.][..], 0));
    assert_eq!(cursor.progress().state, initial);
    let mut power = vec![];
    cursor
        .replay(&mut array, rows, |_, _, w, _| power.push(*w))
        .unwrap();
    // The plate covers half the cell plus its transverse projection.
    let flux = angle.cos() * (0.5 - 0.1 * angle.tan());
    let current = 5. * flux - 1e-9 * ((0.4_f64 / 0.03).exp() - 1.) - 0.4 * flux / 1000.;
    assert!((power[0] - 0.4 * current).abs() < 1e-12);
    assert_eq!(power[49], 0.);
    assert_eq!(cursor.progress().completed, 50);
    let lit = power.iter().take_while(|w| **w > 0.).count();
    assert_eq!(lit, 32);
    assert_eq!(array.shadow(), (&[60. * lit as f64][..], lit));
    let expected = 20. + (power.iter().sum::<f64>() - 50.) / 60.;
    assert!((cursor.progress().state.energy_wh - expected).abs() < 1e-12);

    // A constant frame with a back-facing receiver can certify clearance.
    let fixed = ((1., 0., 0.), (0., 1., 0.), (0., 0., 1.));
    let axes = ((0., 1., 0.), (0., 0., -1.), (-1., 0., 0.));
    let ball = Ball {
        start_s: 0.,
        end_s: 0.,
        center_km: position(0.),
        reach_km: 1.,
    };
    let receiver = (axes, vec![], vec![], (0., 0., 1., 1.));
    assert_eq!(
        clearance::grid(
            source,
            [0.].into_iter(),
            RADII,
            fixed,
            &[receiver],
            [ball].into_iter()
        ),
        Some((vec![0], 1))
    );
    println!("Moving panel: {lit} shaded intervals, then eclipse, {expected:.9} Wh");
}
