use orbital_foundation_rotation::{Quaternion, Vector3};
mod json;
use json::Json;
use orbital_attitude_control::*;
use std::{fs, path::Path};

pub struct Row {
    pub time: f64,
    pub estimate: Estimate,
    pub feedback: Vec<f64>,
    pub command: Vector3,
    pub reaction: Vector3,
    pub requested: Vec<f64>,
    pub limited: Vec<f64>,
    pub angle: f64,
    pub rate: f64,
    pub reference: Option<ReferenceRow>,
}
impl Row {
    fn short(r: &Json, g: Option<&Json>) -> Self {
        Self {
            time: r["epoch_s"].number(),
            estimate: Estimate {
                attitude: Quaternion(r["quaternion"].vector()),
                body_rate: Vector3(r["body_rate_rad_s"].vector()),
            },
            feedback: r["wheel_momentum_nms"].numbers(),
            command: Vector3(r["command_nm"].vector()),
            reaction: Vector3(r["reaction_nm"].vector()),
            requested: r["requested_wheel_nm"].numbers(),
            limited: r["applied_wheel_nm"].numbers(),
            angle: r["tracking_error_deg"].number(),
            rate: r["rate_error_deg_s"].number(),
            reference: g.map(|g| {
                let [a, b, c, d] = g["quaternion"].vector();
                let [x, y, z] = g["spatial_rad_s"].vector();
                let [u, v, w] = g["spatial_rad_s2"].vector();
                [a, b, c, d, x, y, z, u, v, w]
            }),
        }
    }
    fn tape(line: &str) -> Self {
        let mut numbers = line.split_whitespace().map(|x| x.parse::<f64>().unwrap());
        fn read<const N: usize>(it: &mut impl Iterator<Item = f64>) -> [f64; N] {
            std::array::from_fn(|_| it.next().unwrap())
        }
        let row = Self {
            time: numbers.next().unwrap(),
            estimate: Estimate {
                attitude: Quaternion(read(&mut numbers)),
                body_rate: Vector3(read(&mut numbers)),
            },
            feedback: read::<4>(&mut numbers).into(),
            command: Vector3(read(&mut numbers)),
            reaction: Vector3(read(&mut numbers)),
            requested: read::<4>(&mut numbers).into(),
            limited: read::<4>(&mut numbers).into(),
            angle: numbers.next().unwrap(),
            rate: numbers.next().unwrap(),
            reference: Some(read(&mut numbers)),
        };
        assert!(numbers.next().is_none());
        row
    }
}

pub struct Case {
    data: Json,
    curves: Vec<Vec<(f64, f64)>>,
    pub rows: Vec<Row>,
    pub open: Option<Vec<f64>>,
    pub gains: Option<Gains>,
    pub allocation: Vec<Vector3>,
    pub inertia: [[f64; 3]; 3],
}
impl Case {
    pub fn load(name: &str) -> Self {
        Self::load_from(
            Path::new(env!("CARGO_MANIFEST_DIR")).join("../../packages/orbital_attitude"),
            name,
        )
    }

    pub fn load_from(package: impl AsRef<Path>, name: &str) -> Self {
        let package = package.as_ref();
        let path = package.join(format!("test/fixtures/dynamics_baseline/{name}.json"));
        let data = Json::parse(&fs::read_to_string(path).unwrap());
        let model = &data["input"]["model"];
        let opts = &data["input"]["options"];
        let output = &data["output"];
        let curves = model["wheels"]
            .array()
            .iter()
            .map(|w| {
                w["curve"]
                    .array()
                    .iter()
                    .map(|p| p.vector::<2>().into())
                    .collect()
            })
            .collect();
        let allocation = model["wheels"]
            .array()
            .iter()
            .map(|w| Vector3(w["allocation"].vector()))
            .collect();
        let inertia = model["j"]
            .array()
            .iter()
            .map(Json::vector)
            .collect::<Vec<_>>()
            .try_into()
            .unwrap();
        let open = opts.get("wheel_command").map(Json::numbers);
        let gains = opts.get("tracking").map(|g| Gains {
            omega_n: g.get("omega_n").map_or(0.2, Json::number),
            zeta: g.get("zeta").map_or(1., Json::number),
        });
        let rows: Vec<Row> = if name == "acquisition_6" {
            include_str!("../data/acquisition_6.txt")
                .lines()
                .map(Row::tape)
                .collect()
        } else if let Some(rows) = output.get("rows") {
            let guide = output["guidance"].array();
            assert_eq!(
                guide.len(),
                if gains.is_some() {
                    rows.array().len()
                } else {
                    0
                }
            );
            rows.array()
                .iter()
                .enumerate()
                .map(|(i, r)| Row::short(r, guide.get(i)))
                .collect()
        } else {
            assert!(output.get("error").is_some());
            vec![]
        };
        if let Some(last) = rows.last() {
            assert_eq!(rows.len() as f64, output["count"].number());
            assert_eq!(last.time, opts["duration_s"].number());
            assert_eq!(
                last.feedback,
                output["final_state"]["wheel_momentum_nms"].numbers()
            );
            assert_eq!(
                last.estimate.attitude,
                Quaternion(output["final_state"]["quaternion"].vector())
            );
        }
        Self {
            data,
            curves,
            rows,
            open,
            gains,
            inertia,
            allocation,
        }
    }
    pub fn wheels(&self) -> Vec<Wheel<'_>> {
        self.data["input"]["model"]["wheels"]
            .array()
            .iter()
            .zip(&self.curves)
            .map(|(w, curve)| Wheel {
                axis_body: Vector3(w["axis"].vector()),

                capacity_nms: w["cap"].number(),
                rated_nm: w["rated"].number(),
                rotor_kg_m2: w["rotor"].number(),
                curve,
            })
            .collect()
    }
    pub fn config<'a>(&'a self, wheels: &'a [Wheel<'a>]) -> Result<Config<'a>, ConfigError> {
        self.config_with_rows(wheels, &self.allocation)
    }
    pub fn config_with_rows<'a>(
        &self,
        wheels: &'a [Wheel<'a>],
        rows_body: &'a [Vector3],
    ) -> Result<Config<'a>, ConfigError> {
        Config::new(
            Spec {
                vehicle: Vehicle {
                    inertia_kg_m2: self.inertia,
                    wheels,
                },
                allocation: Allocation { rows_body },
                period_s: 1.,
                gains: self.gains,
            },
            Capacity {
                wheels: 4,
                curve_points: 3,
            },
        )
    }
    pub fn summary(&self) -> &[Json] {
        self.data["output"]["summary"]["wheels"].array()
    }
    pub fn interval(&self, i: usize) -> Interval {
        let t = self.rows[i].time;
        Interval {
            elapsed_s: if i == 0 {
                0.
            } else {
                t - self.rows[i - 1].time
            },
            hold_s: self.rows.get(i + 1).map_or(0., |r| r.time - t),
        }
    }
}

#[derive(Clone, Debug)]
pub struct Output {
    pub command: Vector3,
    pub reaction: Vector3,
    pub requested: Vec<f64>,
    pub limited: Vec<f64>,
    pub clips: Vec<Clips>,
    pub trace: Vec<Option<Envelope>>,
}
impl Output {
    pub fn new(n: usize) -> Self {
        Self {
            command: Vector3::ZERO,
            reaction: Vector3::ZERO,
            requested: vec![0.; n],
            limited: vec![0.; n],
            clips: vec![Clips::default(); n],
            trace: vec![None; n],
        }
    }
    pub fn held(&mut self, trace: bool) -> Held<'_> {
        Held {
            command_nm: &mut self.command,
            predicted_reaction_nm: &mut self.reaction,
            requested_nm: &mut self.requested,
            limited_nm: &mut self.limited,
            clips: &mut self.clips,
            trace: trace.then_some(&mut self.trace),
        }
    }
}
