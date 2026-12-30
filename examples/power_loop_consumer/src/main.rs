//! One synthetic 30 s interval in elapsed TAI seconds from J2000.
use orbital_mission_analysis_battery_circuit as circuit;
use orbital_mission_analysis_power_balance as energy;
use orbital_mission_analysis_power_loop::{Forcing, Generation, Interval, Replay, Span, Storage};
use orbital_mission_analysis_solar::{self as solar, electrical::*};

// A metered bus supply read in order. Discarding a candidate preserves the row.
struct Meter<'a>(&'a [f64]);
impl<I> Generation<I> for Meter<'_> {
    type Reading = f64;
    type Error = &'static str;
    fn generate(&mut self, _: Span, _: &I) -> Result<f64, Self::Error> {
        self.0.first().copied().ok_or("missing reading")
    }
    fn watts(reading: &f64) -> f64 {
        *reading
    }
    fn commit(&mut self, _: Span, _: &f64) {
        self.0 = &self.0[1..];
    }
}

// Lossless, bounded energy in joules.
struct Capacitor {
    capacity_j: f64,
}
impl Storage for Capacitor {
    type State = f64;
    type Step = f64;
    type Evidence = ();
    type Error = &'static str;
    fn step(&self, j: f64, f: Forcing) -> Result<f64, Self::Error> {
        let net = f.net_w().ok_or("unknown load")?;
        if !net.is_finite() {
            return Err("invalid power");
        }
        Ok((j + net * f.span.duration_s()).clamp(0., self.capacity_j))
    }
    fn state(step: &f64) -> f64 {
        *step
    }
}

fn panel(conversion: solar::Conversion) -> solar::Array {
    solar::Array::new(
        vec![solar::Panel {
            normal: [1., 0., 0.],
            area_m2: 2.,
            effective_m2: 0.5,
        }],
        1.,
        solar::Shadow::Cylinder,
        solar::Irradiance {
            watts_m2: 1000.,
            reference_km: None,
        },
        conversion,
    )
    .unwrap()
}

fn regulated() -> solar::Array {
    panel(solar::Conversion::Regulated(Config {
        cell: CellReference {
            reference_k: 301.,
            min_k: 190.,
            max_k: 405.,
            photocurrent_a: 0.53,
            open_circuit_v: 2.72,
            modified_ideality_v: 0.081,
            photocurrent_a_per_k: 0.00032,
            open_circuit_v_per_k: -0.006,
            shunt_ohm: 900.,
            series_ohm: 0.08,
            reference_w_m2: 1361.,
        },
        optics: Optics {
            iam_b: 0.035,
            transmission: 1.,
            max_group_w_m2: 1700.,
        },
        channels: vec![ChannelConfig {
            strings: vec![StringConfig {
                panel: 0,
                parallel: 1,
                harness_ohm: 0.08,
                blocking_v: 0.35,
                bypass_v: 0.5,
                temperature: solar::Temperature::Node(0),
                groups: [1., 0.18]
                    .map(|transmission| BypassGroup {
                        cells: 8,
                        transmission,
                    })
                    .into(),
            }],
            regulation: Regulation::Tracking {
                min_v: 0.,
                max_v: 80.,
                efficiency: 1.,
            },
            conversion_efficiency: 1.,
            max_input_w: None,
            max_output_w: None,
            max_current_a: None,
        }],
    }))
}

fn main() {
    let mut rated = panel(solar::Conversion::Rated(solar::Bus {
        efficiency: 0.8,
        input_limit_w: None,
    }));
    let row = Interval {
        start_s: 0.,
        end_s: 30.,
        input: solar::Sample {
            epoch_s: 15.,
            position_km: [2., 0., 0.],
            sun_direction: [1., 0., 0.],
            sun_position_km: None,
            wxyz: [1., 0., 0., 0.],
            temperatures_k: &[Some(301.)],
        },
        load_w: Some(8. + 2.),
        phase_w: Some(1.),
        temperature_k: Some(298.),
    };
    let store = energy::Store {
        capacity_wh: 100.,
        reserve_wh: 10.,
        charge_efficiency: 0.9,
        discharge_efficiency: 0.8,
        max_charge_bus_w: None,
        max_discharge_bus_w: None,
    };
    let initial = energy::State {
        energy_wh: 50.,
        ..Default::default()
    };
    let mut energy = Replay::new(&store, initial);
    energy
        .replay(&mut rated, [row], |_, _, sun, x| {
            assert_eq!(sun.watts, 400.);
            assert_eq!(x.net_w, 389.);
        })
        .unwrap();
    assert_eq!(
        energy.progress().state.energy_wh,
        50. + 389. * 0.9 * 30. / 3600.
    );
    let pack = circuit::Pack::new(circuit::Cell {
        z: vec![0., 1.],
        t: vec![263., 298., 320.],
        u: vec![3., 4.],
        entropy: vec![0.; 2],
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
        reserve: 0.,
    })
    .unwrap();
    let cell = circuit::State {
        soc: 0.6,
        ..Default::default()
    };
    let mut array = regulated();
    let mut battery = Replay::new(&pack, cell);
    let proposal = battery.propose(&mut array, &row).unwrap();
    let heat_w = proposal.heat_j().unwrap() / proposal.span().duration_s();
    assert!((proposal.reading().watts - 6.830487627378172).abs() < 1e-9);
    assert!(proposal.state().soc < cell.soc);
    // A coupled caller accepts only after advancing thermal state with heat_w.
    proposal.commit();
    println!(
        "stored {} Wh, circuit heat {heat_w} W",
        energy.progress().state.energy_wh
    );

    let cap = Capacitor { capacity_j: 15000. };
    let mut alternative = Replay::new(&cap, 0.);
    let mut meter = Meter(&[400.]);
    {
        let _discard = alternative.propose(&mut meter, &row).unwrap();
    }
    alternative
        .replay(&mut meter, [row], |_, _, _, _| {})
        .unwrap();
    assert_eq!(alternative.progress().state, 11670.);
    assert!(meter.0.is_empty());
}
