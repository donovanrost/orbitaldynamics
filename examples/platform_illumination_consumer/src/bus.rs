//! One RC cell on a direct solar bus, with two ordered load groups.
use super::generation::{RADII, installation};
use orbital_mission_analysis_battery_circuit::{Cell, Pack, State};
use orbital_mission_analysis_mesh::{Mesh, Span};
use orbital_mission_analysis_power_loop::direct::{Abort, Bus, Failure, Progress, Regime, Stop};
use orbital_mission_analysis_solar::{
    Irradiance,
    electrical::{Direct as Array, Junction, OperatingString, Optics},
    orbit::{Direct, geometry},
};
use orbital_trajectory::Source;

fn pack() -> Pack {
    Pack::new(Cell {
        z: vec![0., 1.],
        t: vec![250., 350.],
        u: vec![3., 4.],
        entropy: vec![0.; 2],
        reference: 300.,
        rc: 1000.,
        r1: vec![0.02; 2],
        charge: vec![0.1; 4],
        discharge: vec![0.1; 4],
        q: 1000.,
        ns: 1.,
        np: 1.,
        min_v: 3.,
        max_v: 4.,
        charge_a: 1.,
        discharge_a: 1.,
        cw: (275., 325.),
        dw: (260., 340.),
        ec: 1.,
        ed: 1.,
        reserve: 0.1,
    })
    .unwrap()
}
fn sampler<'a>(source: &'a Source<'a>, seconds: Option<f64>) -> Direct<'a> {
    let array = Array::from_operating(
        Optics {
            iam_b: 0.,
            transmission: 1.,
            max_group_w_m2: 1500.,
        },
        vec![OperatingString {
            panel: 0,
            parallel: 1,
            groups: vec![(8, 1.)],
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
        }],
    );
    let scene = seconds.map(|s| {
        let mut scene = installation();
        scene.seconds[0] = s;
        scene.fixed = Some(((1., 0., 0.), (0., 1., 0.), (0., 0., 1.)));
        scene.wiring[0].1 = 8;
        scene.panels[0].2[0][0][0].1 = 8;
        scene
    });
    Direct::new(
        source,
        RADII,
        Irradiance {
            watts_m2: 1000.,
            reference_km: None,
        },
        vec![((1., 0., 0.), 0.01)],
        None,
        array,
        scene,
    )
}
fn mesh(start_s: f64, stop_s: f64) -> Mesh {
    Mesh::new(
        Span {
            start_s,
            stop_s,
            step_s: 10.,
        },
        [].into_iter(),
    )
    .unwrap()
}
fn close(a: f64, b: f64) {
    assert!((a - b).abs() < 1e-11, "{a} vs {b}");
}

pub fn check(source: &Source) {
    let pack = pack();
    let initial = Progress {
        state: State {
            soc: 0.865,
            ..State::default()
        },
        latch: 0,
        shed_wh: vec![0.; 2],
        total_wh: 0.,
    };
    let charge = Bus::new(&pack, 300., 0., &[0., 0.]).unwrap();
    let mut transition = false;
    let full = charge
        .replay(
            &mesh(0., 40.),
            sampler(source, Some(0.)),
            initial.clone(),
            |end, s| {
                if end == 10. {
                    assert_eq!(s.entry.regime, Regime::Cc);
                    let decay = (-10_f64 / 20.).exp();
                    close(s.state.polarization_v, -0.02 * (1. - decay));
                    close(s.state.soc, 0.875);
                    close(s.throughput_ah, 10. / 3600.);
                    // Integrate I²R plus the polarization resistor's V²/R.
                    close(
                        s.heat_j,
                        1. + 0.02 * (10. - 40. * (1. - decay) + 10. * (1. - decay * decay)),
                    );
                }
                transition |= s.entry.regime == Regime::Cc && s.exit.regime == Regime::Cv;
            },
        )
        .unwrap();
    assert_eq!(full.completed, 4);
    assert!(transition);
    assert_eq!(full.shadow_s, [40.]);
    let (lo, hi) = full.voltage_v.unwrap();
    close(lo, 3.965);
    close(hi, 4.);
    let left = charge
        .replay(
            &mesh(0., 20.),
            sampler(source, Some(0.)),
            initial,
            |_, _| {},
        )
        .unwrap();
    let right = charge
        .replay(
            &mesh(20., 40.),
            sampler(source, Some(left.shadow_s[0])),
            left.progress,
            |_, _| {},
        )
        .unwrap();
    assert_eq!(right.progress, full.progress);
    assert_eq!(right.shadow_s, full.shadow_s);
    assert_eq!(left.partial + right.partial, full.partial);
    let groups = [15., 14.];
    let demand = Bus::new(&pack, 300., 50., &groups).unwrap();
    let loaded = demand
        .replay(
            &mesh(40., 60.),
            sampler(source, None),
            full.progress.clone(),
            |end, s| {
                // No series resistance. Evaluate the illuminated diode directly,
                // without calling the field solver, at both terminal voltages.
                let cosine = geometry(source, end - 5., RADII).unwrap().1.ray[0];
                for p in [s.entry, s.exit] {
                    assert_eq!((p.regime, p.latch), (Regime::Coupled, 2));
                    let u = p.pack_v / 8.;
                    let solar = cosine * (5. - u / 1000.) - 1e-9 * (u / 0.03).exp_m1();
                    close(p.pack_v * (solar + p.cell_a), 21.);
                }
            },
        )
        .unwrap();
    assert_eq!(loaded.completed, 2);
    let first = loaded.first.unwrap();
    assert_eq!((first.start_s, first.end_s), (40., 50.));
    assert_eq!(first.groups_wh, groups.map(|w| w * 10. / 3600.));
    close(loaded.worst_wh, 29. * 10. / 3600.);
    close(loaded.progress.total_wh, 29. * 20. / 3600.);
    let shed = demand
        .replay(
            &mesh(40., 50.),
            sampler(source, None),
            full.progress,
            |_, _| {},
        )
        .unwrap();
    let resumed = demand
        .replay(
            &mesh(50., 60.),
            sampler(source, None),
            shed.progress,
            |_, _| {},
        )
        .unwrap();
    assert_eq!(resumed.progress, loaded.progress);
    let high = Bus::new(&pack, 300., 100., &groups).unwrap();
    let stopped = high
        .replay(
            &mesh(60., 70.),
            sampler(source, Some(40.)),
            loaded.progress.clone(),
            |_, _| panic!(),
        )
        .unwrap();
    assert_eq!(stopped.stop, Some(Stop::Battery(Failure::Shortfall)));
    assert_eq!(stopped.progress, loaded.progress);
    assert_eq!(stopped.shadow_s, [40.]);
    assert_eq!(stopped.voltage_v, None);
    // The final midpoint is outside coverage, invalidating the earlier row.
    let mut tentative = 0;
    assert_eq!(
        charge.replay(
            &mesh(5990., 6010.),
            sampler(source, None),
            loaded.progress,
            |_, _| tentative += 1
        ),
        Err(Abort::GeometryOrWiring)
    );
    assert_eq!(tentative, 1);
}
