use super::{near, numbers, scenario::EARTH};
use orbital_astro_ephemeris::{Source, Tdb};
use orbital_astro_numerical::History;
use orbital_mission_analysis_power_balance::{State, Store};
use orbital_mission_analysis_power_loop::{Interval, Replay};
use orbital_mission_analysis_solar::{Array, Bus, Conversion, Irradiance, Panel, Sample, Shadow};
use orbital_mission_analysis_timeline as recorder;
use orbital_orientation::{Epoch, Leaps, Records, Scale};
use orbital_trajectory::ephemeris::{gap, instant, shifted};
use std::ops::RangeInclusive;

fn check(x: f64, y: f64) {
    near(x, y, 1e-9 * (1. + y.abs()));
}

pub fn run(
    start: f64,
    history: &History,
    sun: &Source,
    service: RangeInclusive<usize>,
    reference: &str,
    events: &[f64; 15],
) {
    let leaps = Leaps::new(Records::new(&[])).unwrap();
    let zero = Epoch {
        label: instant(start).unwrap(),
        scale: Scale::Tdb,
    };
    let tai = zero.convert(Scale::Tai, &leaps).unwrap();
    let edges: Vec<_> = (0..=600)
        .map(|i| {
            let t = Epoch {
                label: shifted(zero.label, 10. * f64::from(i)).unwrap(),
                ..zero
            };
            t.elapsed_fs(zero, &leaps).unwrap() as f64 / 1e15
        })
        .collect();
    assert!((edges[600] - 6000.).abs() > 1e-6);
    let effective_area_m2 = 0.3 * 0.25;
    let irradiance_w_m2 = 1000.;
    let bus_efficiency = 0.8;
    let normal_power_w = irradiance_w_m2 * effective_area_m2 * bus_efficiency;
    let mut panel = Array::new(
        vec![Panel {
            normal: [0., -1., 0.],
            area_m2: 0.3,
            effective_m2: effective_area_m2,
        }],
        EARTH,
        Shadow::Disk {
            solar_radius_km: 695700.,
        },
        Irradiance {
            watts_m2: irradiance_w_m2,
            reference_km: None,
        },
        Conversion::Rated(Bus {
            efficiency: bus_efficiency,
            input_limit_w: None,
        }),
    )
    .unwrap();
    let store = Store {
        capacity_wh: 100.,
        reserve_wh: 20.,
        charge_efficiency: 0.9,
        discharge_efficiency: 0.8,
        max_charge_bus_w: None,
        max_discharge_bus_w: None,
    };
    let initial = State {
        energy_wh: 50.,
        ..State::default()
    };
    let mut power = Replay::new(&store, initial);
    let mut lit = initial;
    let spans: Vec<_> = edges
        .windows(2)
        .map(|w| recorder::Span {
            start: w[0],
            end: w[1],
            generation: Some(3.),
            phase_rate: 0.,
            tx_cap: Some(2.),
            required: Some(0.),
        })
        .collect();
    let record = |contacts: &[_]| {
        recorder::replay(
            recorder::Limits {
                capacity: 100000.,
                reserve: 0.,
                write: 6.,
                read: 4.,
            },
            recorder::State {
                stored: 8.,
                ..Default::default()
            },
            &spans,
            contacts,
        )
        .unwrap()
    };
    let memory = record(&[recorder::Contact {
        start: edges[6 * service.start()],
        end: edges[6 * (service.end() + 1)],
        offer: 8.,
    }]);
    assert_eq!(memory.rows.len(), 600);
    assert!(memory.unknown.is_none() && memory.first_violation.is_none());
    assert!(memory.state.stored < record(&[]).state.stored);
    let mut margin = None;
    assert_eq!(reference.lines().count(), 600);
    for (i, (span, line)) in spans.iter().zip(reference.lines()).enumerate() {
        let [end, fraction, watts, energy, bits] = numbers(line);
        let dt = span.end - span.start;
        let mid = span.start + dt / 2.;
        let epoch = Epoch {
            label: shifted(tai.label, mid).unwrap(),
            ..tai
        }
        .convert(Scale::Tdb, &leaps)
        .unwrap();
        let r = history
            .at(gap(zero.label, epoch.label).unwrap())
            .unwrap()
            .position_km;
        let s = sun.position(Tdb(epoch.label.project())).unwrap();
        let norm = s.iter().map(|x| x * x).sum::<f64>().sqrt();
        let row = Interval {
            start_s: span.start,
            end_s: span.end,
            load_w: Some(50.),
            phase_w: Some(0.),
            temperature_k: None,
            input: Sample {
                epoch_s: mid,
                position_km: r,
                sun_direction: s.map(|x| x / norm),
                sun_position_km: Some(s),
                wxyz: [1., 0., 0., 0.],
                temperatures_k: &[],
            },
        };
        if i == 61 {
            let before = power.progress();
            let missing = Interval {
                load_w: None,
                ..row
            };
            assert!(matches!(
                power.propose(&mut panel, &missing),
                Err(orbital_mission_analysis_power_loop::Error::Storage(
                    orbital_mission_analysis_power_balance::Error::UnknownPower
                ))
            ));
            assert_eq!(power.progress(), before);
        }
        let (generation, step) = power.propose(&mut panel, &row).unwrap().commit();
        let light = generation.light;
        if matches!(i, 61 | 266) {
            assert!(light.visible > 0. && light.visible < 1.);
        } else {
            assert_eq!(light.visible, fraction);
        }
        near(light.visible, fraction, 1e-7);
        check(span.end, end);
        check(generation.watts, watts);
        check(step.state.energy_wh, energy);
        check(memory.rows[i].state.stored, bits);
        assert_eq!(memory.rows[i].contact.is_some(), service.contains(&(i / 6)));
        if step.reserve_margin_wh < 0. {
            margin.get_or_insert(step.reserve_margin_wh);
        }
        // Hold the identical apparent ray and remove only occultation.
        lit = store
            .advance(lit, normal_power_w * (-light.ray[1]).max(0.) - 50., dt)
            .unwrap()
            .state;
        assert!(lit.energy_wh >= store.reserve_wh);
    }
    let outcome = power.progress();
    let (i, offset) = outcome.evidence.reserve.unwrap();
    assert_eq!(i as f64, events[12]);
    let crossing = edges[i] + offset;
    near(crossing, events[13], 1e-6);
    near(margin.unwrap(), events[14], 1e-9);
    assert!(outcome.evidence.supply.is_none() && lit.energy_wh > outcome.state.energy_wh);
    println!(
        "battery reserve at row {i}, {crossing} s TAI elapsed, margin {} Wh; final {} Wh vs {} Wh lit, {} bits stored",
        margin.unwrap(),
        outcome.state.energy_wh,
        lit.energy_wh,
        memory.state.stored
    );
}
