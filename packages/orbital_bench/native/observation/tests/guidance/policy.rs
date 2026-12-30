//! Ideal tracking stand-ins for a single call. No plant or truth inputs.
use super::{
    evaluator::{Invalid, Sample},
    oracle::{inverse, rotate},
};
use control::*;
use orbital_foundation_rotation::Vector3;
type Vector = [f64; 3];
type Quaternion = [f64; 4];

const fn wheel(axis: Vector) -> Wheel<'static> {
    Wheel {
        axis_body: Vector3(axis),

        capacity_nms: 0.2,
        rated_nm: 0.02,
        rotor_kg_m2: 0.,
        curve: &[],
    }
}
const X: Vector = [1., 0., 0.];
const Y: Vector = [0., 1., 0.];
const Z: Vector = [0., 0., 1.];
const ROWS: [Vector3; 4] = [
    Vector3(X),
    Vector3(Y),
    Vector3([0., 0., 0.5]),
    Vector3([0., 0., 0.5]),
];
const WHEELS: [Wheel; 4] = [wheel(X), wheel(Y), wheel(Z), wheel(Z)];

pub fn apply(sample: Sample, feedback: [f64; 4]) -> Result<(Option<Invalid>, [f64; 4]), TickError> {
    let mut torque = [0.; 4];
    let reference = match sample.row {
        Ok(r) => r,
        Err(reason) => return Ok((Some(reason), torque)),
    };
    let config = Config::new(
        Spec {
            vehicle: Vehicle {
                inertia_kg_m2: [[5., 0., 0.], [0., 5., 0.], [0., 0., 5.]],
                wheels: &WHEELS,
            },
            period_s: 1.,
            gains: Some(Gains {
                omega_n: 0.1,
                zeta: 0.8,
            }),
            allocation: Allocation { rows_body: &ROWS },
        },
        Capacity {
            wheels: 4,
            curve_points: 0,
        },
    )
    .unwrap();
    let stand_in = Estimate {
        attitude: reference.attitude,
        body_rate: Vector3(rotate(
            inverse(reference.attitude.0),
            reference.rate_inertial_rad_s.vector().0,
        )),
    };
    let held = Held {
        command_nm: &mut Vector3([0.; 3]),
        predicted_reaction_nm: &mut Vector3([0.; 3]),
        requested_nm: &mut [0.; 4],
        limited_nm: &mut torque,
        clips: &mut [Clips::default(); 4],
        trace: None,
    };
    prepare(
        &config,
        &stand_in,
        Demand::Track(&reference),
        &feedback,
        Interval {
            elapsed_s: 1.,
            hold_s: 1.,
        },
        held,
    )?
    .evaluate(&mut [Staged::default(); 4])?;
    Ok((None, torque))
}

#[derive(Default, Debug)]
pub struct Peaks {
    body: [f64; 3],
    wheels: [f64; 4],
}
impl Peaks {
    pub fn observe(&mut self, q: Quaternion, spatial: Vector) {
        let body = rotate(inverse(q), spatial).map(|x| 5. * x);
        for (peak, value) in self.body.iter_mut().zip(body) {
            *peak = peak.max(value.abs());
        }
        for (peak, row) in self.wheels.iter_mut().zip(ROWS) {
            let value: f64 = row.0.iter().zip(body).map(|(a, b)| a * b).sum();
            *peak = peak.max(value.abs());
        }
    }
}
