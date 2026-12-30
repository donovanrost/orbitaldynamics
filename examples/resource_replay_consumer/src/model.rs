use orbital_mission_analysis_battery_circuit::{Cell, Pack};
use orbital_mission_analysis_solar::{self as solar, electrical::*};
use orbital_mission_analysis_thermal::{Heater, Network, Node};

#[derive(Clone, Copy, Debug)]
pub struct Case {
    pub name: &'static str,
    pub eclipse: f64,
    pub hot: f64,
    pub required: f64,
    pub reserve: f64,
    pub expected: &'static str,
}

pub fn cases() -> impl Iterator<Item = Case> {
    include_str!("cases.txt")
        .lines()
        .filter(|s| !s.starts_with('#'))
        .map(|line| {
            let mut fields = line.split_whitespace();
            let name = fields.next().unwrap();
            let mut number = || fields.next().unwrap().parse::<f64>().unwrap();
            Case {
                name,
                eclipse: number(),
                hot: number(),
                required: number(),
                reserve: number(),
                expected: fields.next().unwrap(),
            }
        })
}

pub fn network(hot: f64) -> Network {
    let node = Node {
        capacity_j_k: 100.,
        conductance_w_k: 0.,
        sink_k: 0.,
        survival_k: [150., 500.],
        operating_k: [200., 310.],
    };
    let strip = Heater {
        node: 0,
        on_k: 298.,
        off_k: 298.5,
        power_w: 0.5,
    };
    Network::new(
        vec![
            Node {
                operating_k: [200., hot],
                ..node
            },
            node,
        ],
        vec![],
        vec![strip],
        1e-5,
        1024,
    )
    .unwrap()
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

// Supplied drive pose, held in body axes. No joint dynamics or tracking law.
pub fn array(normal: [f64; 3]) -> solar::Array {
    solar::Array::new(
        vec![solar::Panel {
            normal,
            area_m2: 1.,
            effective_m2: 0.,
        }],
        1.,
        solar::Shadow::Cylinder,
        solar::Irradiance {
            watts_m2: 1000.,
            reference_km: None,
        },
        solar::Conversion::Regulated(Config {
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
                conversion_efficiency: 0.2,
                max_input_w: None,
                max_output_w: None,
                max_current_a: None,
            }],
        }),
    )
    .unwrap()
}
