use orbital_attitude_simulation::{Allocation, Model, Vehicle, Wheel};
use orbital_attitude_test_support::Json;
use orbital_foundation_rotation::Vector3;

pub fn load(name: &str) -> Json {
    let path =
        format!("../../packages/orbital_attitude/test/fixtures/dynamics_baseline/{name}.json");
    Json::parse(&std::fs::read_to_string(path).unwrap())
}

pub struct Hardware<'a> {
    model: &'a Json,
    curves: Vec<Vec<(f64, f64)>>,
    allocation: Vec<Vector3>,
}

impl<'a> Hardware<'a> {
    pub fn new(m: &'a Json) -> Self {
        let curves: Vec<Vec<(f64, f64)>> = m["wheels"]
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
        let allocation: Vec<_> = m["wheels"]
            .array()
            .iter()
            .map(|w| Vector3(w["allocation"].vector()))
            .collect();
        Self {
            model: m,
            curves,
            allocation,
        }
    }
    pub fn wheels(&self) -> Vec<Wheel<'_>> {
        self.model["wheels"]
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
    pub fn model<'b>(&'b self, wheels: &'b [Wheel<'b>]) -> Model<'b> {
        Model {
            vehicle: Vehicle {
                inertia_kg_m2: std::array::from_fn(|i| self.model["j"].array()[i].vector()),
                wheels,
            },
            allocation: Allocation {
                rows_body: &self.allocation,
            },
        }
    }
}
