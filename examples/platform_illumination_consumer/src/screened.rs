//! Screened continuation and atomic electrical acceptance.
use super::generation::{RADII, STORE};
use orbital_mission_analysis_battery_circuit::{self as circuit, Cell, Pack};
use orbital_mission_analysis_electrothermal::screened::{
    self, Halt, Inputs, Network, Report, State, Storage, Supply,
};
use orbital_mission_analysis_mesh::{Mesh, Span};
use orbital_mission_analysis_power_balance as energy;
use orbital_mission_analysis_solar::{Bus, Irradiance, orbit::Rated};
use orbital_mission_analysis_thermal::{Heater, evolve};
use orbital_trajectory::Source;

fn network() -> Network {
    Network {
        nodes: vec![(100., 0., 0., 0., 0.)],
        edges: vec![],
        bounds: vec![vec![(1., 200., 0., false), (-1., 350., 0., false)]],
        heaters: vec![(
            Heater {
                node: 0,
                on_k: 280.,
                off_k: 280.1,
                power_w: 1.,
            },
            true,
        )],
        surfaces: vec![],
        tolerance: 1e-6,
        budget: 128,
    }
}
fn initial() -> State {
    State {
        temperatures: vec![280.],
        latches: vec![false],
        joules: 0.,
        continuing_reserve: false,
    }
}
fn mesh(stop_s: f64) -> Mesh {
    Mesh::new(
        Span {
            start_s: 0.,
            stop_s,
            step_s: 10.,
        },
        [].into_iter(),
    )
    .unwrap()
}

fn run<'a>(
    source: &'a Source<'a>,
    stop: f64,
    skip: usize,
    net: Network,
    state: State,
    storage: Storage<'a>,
) -> Report<'a> {
    let supply = Supply {
        rated: Rated {
            irradiance: Irradiance {
                watts_m2: 1000.,
                reference_km: None,
            },
            bus: Bus {
                efficiency: 1.,
                input_limit_w: None,
            },
        },
        panels: &[((-1., 0., 0.), 1.)],
        base_w: 0.1,
        phase_w: 0.,
    };
    let inputs = Inputs {
        source: Some(source),
        radii: Some(RADII),
        phase: None,
        supply: Some(supply),
        storage: Some(storage),
    };
    let (report, accepted) =
        screened::replay(&mesh(stop), skip, net, inputs, state, 0, |n, _, _| *n += 1).unwrap();
    assert_eq!(report.count, accepted);
    report
}
fn energy(r: &Report) -> energy::State {
    let Some(Storage::Energy { state, .. }) = r.storage else {
        panic!()
    };
    state
}
pub fn check(source: &Source) {
    let store = Storage::Energy {
        store: STORE,
        state: energy::State {
            energy_wh: 10.,
            ..Default::default()
        },
    };
    let full = run(source, 30., 0, network(), initial(), store);
    assert_eq!(full.stop, None);
    assert_eq!(full.count, 3);
    assert_eq!(full.latches, [false]);
    assert_eq!(full.joules, 10.);
    assert!((full.temperatures[0] - evolve(280., 1., 0., 100., 0., 10.).0).abs() < 1e-12);
    assert!((energy(&full).energy_wh - (10. - 13. / 3600.)).abs() < 1e-12);
    let first = run(source, 10., 0, network(), initial(), store);
    assert_eq!(first.latches, [true]);
    let mut net = network();
    for (bounds, totals) in net.bounds.iter_mut().zip(first.outside) {
        for (b, total) in bounds.iter_mut().zip(totals) {
            b.2 = total;
        }
    }
    let state = State {
        temperatures: first.temperatures,
        latches: first.latches,
        joules: first.joules,
        continuing_reserve: first.continuing_reserve,
    };
    let resumed = run(source, 30., first.count, net, state, first.storage.unwrap());
    assert_eq!(resumed.temperatures, full.temperatures);
    assert_eq!(resumed.latches, full.latches);
    assert_eq!(resumed.joules, full.joules);
    assert_eq!(energy(&resumed), energy(&full));

    let pack = pack(0.1);
    let start = circuit::State {
        soc: 0.8,
        ..Default::default()
    };
    let cell = Storage::Circuit {
        pack: Some(&pack),
        state: start,
        temperature_k: None,
        node: Some(0),
    };
    // The compact ground wire omits unserved Wh. The standalone state
    // retains it, with no effect on the two accepted electrical steps.
    let carried = Storage::Circuit {
        pack: Some(&pack),
        state: circuit::State {
            unserved_wh: 7.,
            ..start
        },
        temperature_k: None,
        node: Some(0),
    };
    let physical = run(source, 20., 0, network(), initial(), carried);
    let reset = run(source, 20., 0, network(), initial(), cell);
    assert_eq!(physical.count, 2);
    assert_eq!(physical.temperatures, reset.temperatures);
    let Some(Storage::Circuit { state: actual, .. }) = physical.storage else {
        panic!()
    };
    let Some(Storage::Circuit {
        state: expected, ..
    }) = reset.storage
    else {
        panic!()
    };
    assert_eq!(
        actual,
        circuit::State {
            unserved_wh: 7.,
            ..expected
        }
    );

    let mut hot = network();
    hot.bounds[0][1].1 = 280.01;
    let mut stiff = network();
    stiff.nodes[0].1 = -1e6;
    stiff.budget = 1;
    for (net, halt) in [(hot.clone(), Halt::DenseLimit), (stiff, Halt::Integration)] {
        let rejected = run(source, 10., 0, net, initial(), cell);
        assert_eq!(rejected.stop, Some(halt));
        assert_eq!(
            (rejected.count, rejected.joules, rejected.latches),
            (0, 0., vec![false])
        );
        let Some(Storage::Circuit { state, .. }) = rejected.storage else {
            panic!()
        };
        assert_eq!(state, start);
    }
    let invalid = Storage::Circuit {
        pack: None,
        state: start,
        temperature_k: None,
        node: Some(0),
    };
    assert_eq!(
        run(source, 10., 0, hot.clone(), initial(), invalid).stop,
        Some(Halt::Battery)
    );
    let low = Storage::Energy {
        store: STORE,
        state: energy::State {
            energy_wh: 2.,
            ..Default::default()
        },
    };
    assert_eq!(
        run(source, 10., 0, hot.clone(), initial(), low).stop,
        Some(Halt::DenseLimit)
    );
    hot.bounds[0][1] = (-1., 279., 3., true);
    let rejected = run(source, 10., 0, hot, initial(), low);
    assert_eq!(rejected.stop, Some(Halt::Battery));
    assert_eq!(rejected.outside[0][1], 3.);
    assert_eq!(energy(&rejected).energy_wh, 2.);
    println!(
        "Thermal restart matched at 30 s. Dense, integration and storage stops kept their checkpoints."
    );
}
pub fn pack(reserve: f64) -> Pack {
    Pack::new(Cell {
        z: vec![0., 1.],
        t: vec![263., 298., 320.],
        u: vec![3., 4.],
        entropy: vec![0.001; 2],
        reference: 298.,
        rc: 600.,
        r1: vec![0.1, 0.05, 0.05],
        charge: vec![0.3, 0.3, 0.1, 0.1, 0.1, 0.1],
        discharge: vec![0.3, 0.3, 0.1, 0.1, 0.1, 0.1],
        q: 3600.,
        ns: 1.,
        np: 1.,
        min_v: 3.,
        max_v: 4.,
        charge_a: 1.,
        discharge_a: 1.,
        cw: (273., 320.),
        dw: (263., 320.),
        ec: 1.,
        ed: 1.,
        reserve,
    })
    .unwrap()
}
