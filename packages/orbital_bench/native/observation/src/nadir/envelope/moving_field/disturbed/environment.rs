//! Offline forcing from the same independent arc and force decomposition.
use super::*;
use geometry::{cross, dot, sub};
use orbital_foundation_rotation::Vector3;
pub(super) const J: V = [4., 5., 6.];
pub(super) struct Vehicle;
impl wheel_plant::Geometry for Vehicle {
    fn inertia(&self) -> V {
        J
    }
    fn axis(&self, i: usize) -> Vector3 {
        Vector3(from_fn(|k| f64::from(k == i.min(2))))
    }
    fn capacity(&self, _: usize) -> f64 {
        0.2
    }
}

#[derive(Clone, Copy)]
pub(super) struct Sky {
    r: V,
    velocity: V,
    dipole: V,
    light: V,
}
pub(super) fn sky(dir: &Path, i: usize, truth: &[Truth]) -> Vec<Sky> {
    let rows = forces::rows(dir, i);
    rows[4..]
        .iter()
        .zip(truth)
        .take(END + 1)
        .map(|(row, t)| {
            let r = t.state[..3].try_into().unwrap();
            let v = t.state[3..].try_into().unwrap();
            let velocity = sub(v, cross(scale(row[2], 7.292115e-5), r));
            let dipole = from_fn(|k| {
                dot(
                    [row[0][k], row[1][k], row[2][k]],
                    [-1410.3, 4545.5, -29350.],
                )
            });
            let light = if norm(row[10]) > 0. {
                scale(row[10], 1. / norm(row[10]))
            } else {
                [0.; 3]
            };
            assert!(norm(velocity) < 8.3 && norm(dipole) < 30000.);
            Sky {
                r,
                velocity,
                dipole,
                light,
            }
        })
        .collect()
}

#[derive(Clone, Copy, Debug)]
pub(super) struct Load {
    pub cap: u16,
    rho: f64,
    moment: f64,
    factor: f64,
}
impl Load {
    pub fn new(i: usize, upper: bool, multiple: u16) -> Self {
        let (rho, cap, moment) = if upper {
            ([14.4, 1.91, 0.159, 6.40], [37, 31, 30, 33], 0.5)
        } else {
            ([5.95, 0.477, 0.0226, 2.18], [12, 10, 10, 11], 0.1)
        };
        Self {
            cap: cap[i] * multiple,
            rho: rho[i] * 1e-12,
            moment,
            factor: multiple as f64,
        }
    }
    pub fn limit(self) -> f64 {
        self.cap as f64 * 1e-6
    }
    pub fn torque(self, sky: &[Sky], t: f64, q: [f64; 4]) -> V {
        if self.cap == 0 {
            return [0.; 3];
        }
        let (a, b) = (sky[0], sky[1]);
        let lerp = |x, y| add(x, scale(sub(y, x), t));
        let r = lerp(a.r, b.r);
        let d = norm(r);
        assert!(d >= 6750.);
        let n = scale(r, 1. / d);
        let m = lerp(a.dipole, b.dipole);
        let field = scale(
            sub(scale(n, 3. * dot(n, m)), m),
            1e-9 * (6371.2 / d).powi(3),
        );
        let v = lerp(a.velocity, b.velocity);
        let drag = scale(v, -0.5 * self.rho * 1e6 * norm(v) * 2.2 * 0.25);
        let pressure = scale(lerp(a.light, b.light), 4.7e-6 * 2. * 0.25);
        let [w, x, y, z] = unit(q, f64::sqrt);
        let body = |u| rotate([w, -x, -y, -z], u);
        let force = cross([0., 0., 0.025], body(add(drag, pressure)));
        let magnetic = cross([self.moment, 0., 0.], body(field));
        let torque = scale(add(gradient(body(n), d), add(force, magnetic)), self.factor);
        assert!(norm(torque) <= self.limit());
        torque
    }
}
fn gradient(n: V, d: f64) -> V {
    scale(
        cross(n, from_fn(|i| J[i] * n[i])),
        3. * 398600.4418 / d.powi(3),
    )
}

#[test]
fn point_masses() {
    // Opposite one-metre arms, total axial second moments (3.5,2.5,1.5).
    for r in [
        [6450., 2000., -1780.],
        [-3000., -4000., 5000.],
        [0., 7000., 0.],
    ] {
        let mut torque = [0.; 3];
        for (i, m) in [1.75, 1.25, 0.75].into_iter().enumerate() {
            for sign in [-1., 1.] {
                let arm = from_fn(|k| if i == k { sign } else { 0. });
                let x = add(scale(r, 1000.), arm);
                torque = add(
                    torque,
                    cross(arm, scale(x, -m * 3.986004418e14 / norm(x).powi(3))),
                );
            }
        }
        assert!(difference(torque, gradient(scale(r, 1. / norm(r)), norm(r))) < 1e-12);
    }
}
