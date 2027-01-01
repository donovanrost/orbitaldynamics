use orbital_astro_numerical::{Cartesian, Cursor, Gravity, Settings, Zonal};
use orbital_estimation_navigation::State;
use orbital_maneuver_design_targeting::{Action, Control, Row, Status, Trial, start};
use std::array::from_fn;

pub const MU: f64 = 398600.4418;
pub const J2: f64 = 0.00108262668;
pub const RE: f64 = 6378.1363;
pub const TOL: f64 = 1e-5;
pub const TIME: f64 = 900.;
pub type Vector = [f64; 3];

pub fn norm(v: Vector) -> f64 {
    v.iter().map(|x| x * x).sum::<f64>().sqrt()
}

pub fn transverse(x: State) -> Vector {
    let r: Vector = x[..3].try_into().unwrap();
    let projection = (0..3).map(|i| r[i] * x[i + 3]).sum::<f64>() / norm(r).powi(2);
    let tangent = from_fn(|i| x[i + 3] - projection * r[i]);
    tangent.map(|v| v / norm(tangent))
}

pub fn propagate(x: State, dv: Vector) -> Cartesian {
    let initial = Cartesian {
        position_km: x[..3].try_into().unwrap(),
        velocity_km_s: from_fn(|i| x[i + 3] + dv[i]),
    };
    let gravity = Gravity {
        mu_km3_s2: MU,
        zonal: Some(Zonal {
            km5_s2: 1.5 * MU * J2 * RE * RE,
        }),
    };
    let settings = Settings {
        abs_position_km: 1e-11,
        abs_velocity_km_s: 1e-14,
        rel: 1e-13,
        max_step_s: 30.,
        ..Settings::default()
    };
    Cursor::new(gravity, initial, 0., TIME, settings, &[])
        .unwrap()
        .sample(TIME)
        .unwrap()
}

#[derive(Debug)]
pub struct Design {
    pub status: Status,
    pub trials: Vec<(f64, f64, f64)>,
    pub impulse: Vector,
}

pub fn solve(x: State, goal: f64) -> Design {
    let axis = transverse(x);
    let radius = |u| norm(propagate(x, axis.map(|a| a * u)).position_km);
    let mut trials = vec![];
    let mut evaluate = |u: f64| {
        assert!((0.0..=0.1).contains(&u));
        let h = 1e-5;
        let slope = (radius(u + h) - radius(u - h)) / (2. * h);
        let residual = radius(u) - goal;
        trials.push((u, residual, slope));
        vec![Row {
            residual,
            gradient: vec![slope],
        }]
    };
    let control = Control {
        lower: 0.,
        upper: 0.1,
        scale: 1.,
        max_step: 0.02,
    };
    let mut step = start(vec![control], vec![TOL], 16, vec![0.01], evaluate(0.01)).unwrap();
    loop {
        match step.action {
            Action::Evaluate(p) => {
                step = p.supply(Trial::Evaluated(evaluate(p.point()[0]))).unwrap();
                // This fixture has no rejected line-search probes.
                let accepted = step.accepted.as_ref().unwrap();
                assert!(accepted.active.is_empty());
                assert_eq!((accepted.alpha, accepted.rank), (1., 1));
            }
            Action::Done(status) => {
                assert_eq!(
                    (step.counts.attempts, step.counts.evaluations),
                    (trials.len(), trials.len())
                );
                let u = trials.last().unwrap().0;
                return Design {
                    status,
                    trials,
                    impulse: axis.map(|v| v * u),
                };
            }
        }
    }
}
