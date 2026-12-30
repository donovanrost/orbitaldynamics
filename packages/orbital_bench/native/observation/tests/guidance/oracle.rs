//! Independent analytic geometry. No table lookup or phase initial states.
use orbital_foundation_rotation::{Quaternion, RadPerSec, RadPerSec2, Reference, Vector3};
type V = [f64; 3];
type Q = [f64; 4];
use std::f64::consts::FRAC_PI_2;

pub fn norm(v: V) -> f64 {
    v.into_iter().map(|x| x * x).sum::<f64>().sqrt()
}
pub fn difference(a: V, b: V) -> f64 {
    norm(std::array::from_fn(|i| a[i] - b[i]))
}
pub fn inverse([s, x, y, z]: Q) -> Q {
    [s, -x, -y, -z]
}
pub fn product(a: Q, b: Q) -> Q {
    let mut q = [0.; 4];
    q[0] = a[0] * b[0] - (1..4).map(|i| a[i] * b[i]).sum::<f64>();
    for i in 1..4 {
        let j = i % 3 + 1;
        let k = j % 3 + 1;
        q[i] = a[0] * b[i] + b[0] * a[i] + (a[j] * b[k] - a[k] * b[j]);
    }
    q
}
pub fn rotate(q: Q, [x, y, z]: V) -> V {
    let [_, a, b, c] = product(product(q, [0., x, y, z]), inverse(q));
    [a, b, c]
}
fn turn(axis: V, angle: f64) -> Q {
    let [x, y, z] = axis.map(|v| v * (angle / 2.).sin());
    [(angle / 2.).cos(), x, y, z]
}
pub fn angle(a: Q, b: Q) -> f64 {
    let [w, x, y, z] = product(a, inverse(b));
    2. * norm([x, y, z]).atan2(w.abs())
}

pub fn kepler([mu, a, e, i, node, arg, m]: [f64; 7], mount: Q, time: f64) -> Reference {
    let mean = m + time * (mu / a.powi(3)).sqrt();
    // Fixed-point iteration contracts by at most e = 0.03 here.
    let eccentric = (0..16).fold(mean, |x, _| mean + e * x.sin());
    let f = ((1. - e * e).sqrt() * eccentric.sin()).atan2(eccentric.cos() - e);
    let h = (mu * a * (1. - e * e)).sqrt();
    let radius = h * h / (mu * (1. + e * f.cos()));
    let radial = mu * e * f.sin() / h;
    let speed = h / radius.powi(2);
    let z = [0., 0., 1.];
    let plane = product(turn(z, node), turn([1., 0., 0.], i));
    let normal = rotate(plane, z);
    // In Hill coordinates the payload columns are +Y, -Z, -X.
    let hill = product(plane, turn(z, arg + f));
    let payload = product(turn(z, FRAC_PI_2), turn([1., 0., 0.], -FRAC_PI_2));
    Reference {
        attitude: Quaternion(product(hill, product(payload, mount))),
        rate_inertial_rad_s: RadPerSec::new(Vector3(normal.map(|v| v * speed))),
        acceleration_inertial_rad_s2: RadPerSec2::new(Vector3(
            normal.map(|v| -2. * radial / radius * speed * v),
        )),
    }
}

pub struct Slew {
    pub hold: Q,
    pub moving: Option<Reference>,
}

impl Slew {
    // Select the one-sided limit explicitly at each discontinuity.
    pub fn at(&self, phase: usize, t: f64) -> Reference {
        let a = 0.1f64.to_radians();
        let v = 1f64.to_radians();
        let (axis, angle, wait, index) = if let Some(end) = self.moving {
            (
                [1. / 3., 2. / 3., -2. / 3.],
                30f64.to_radians(),
                9. - norm(end.rate_inertial_rad_s.vector().0) / a,
                phase,
            )
        } else {
            ([0., 0., 1.], std::f64::consts::PI, 0., phase + 1)
        };
        let elapsed = t - wait;
        let remaining = angle / v + v / a - elapsed;
        let (theta, speed, accel) = match index {
            0 => (0., 0., 0.),
            1 => (a * elapsed * elapsed / 2., a * elapsed, a),
            2 => (v * (elapsed - 5.), v, 0.),
            3 => (angle - a * remaining * remaining / 2., a * remaining, -a),
            4 => (angle, 0., 0.),
            5 => {
                let end = self.moving.unwrap();
                let rate = norm(end.rate_inertial_rad_s.vector().0);
                let n = end.rate_inertial_rad_s.vector().0.map(|x| x / rate);
                let dt = t - 50.;
                return Reference {
                    attitude: Quaternion(product(
                        turn(n, dt * (rate + a * dt / 2.)),
                        end.attitude.0,
                    )),
                    rate_inertial_rad_s: RadPerSec::new(Vector3(n.map(|x| x * (rate + a * dt)))),
                    acceleration_inertial_rad_s2: RadPerSec2::new(Vector3(n.map(|x| x * a))),
                };
            }
            _ => unreachable!(),
        };
        Reference {
            attitude: Quaternion(product(turn(axis, theta), self.hold)),
            rate_inertial_rad_s: RadPerSec::new(Vector3(axis.map(|x| x * speed))),
            acceleration_inertial_rad_s2: RadPerSec2::new(Vector3(axis.map(|x| x * accel))),
        }
    }
}
