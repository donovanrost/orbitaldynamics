use orbital_foundation_rotation::{Quaternion, Vector3};
pub type Wheels = [f64; 4];

/// Positive diagonal locked inertia, body axes and positive momentum limits in SI.
pub trait Geometry {
    fn inertia(&self) -> [f64; 3];
    fn axis(&self, i: usize) -> Vector3;
    fn capacity(&self, i: usize) -> f64;
}

use core::array::from_fn;

#[derive(Clone, Copy, Debug)]
pub struct Plant {
    pub q: Quaternion,
    pub rate: Vector3,
    pub h: Wheels,
}

fn project(cfg: &impl Geometry, values: Wheels) -> Vector3 {
    Vector3(from_fn(|i| {
        values
            .into_iter()
            .enumerate()
            .map(|(k, x)| cfg.axis(k).0[i] * x)
            .sum()
    }))
}

impl Plant {
    // Integrate q and body rate. The wheels' contribution to body-frame
    // momentum is affine on each segment, including the intermediate stages.
    fn segment(
        &mut self,
        cfg: &impl Geometry,
        reaction: Vector3,
        dt: f64,
        steps: usize,
        sqrt: impl Fn(f64) -> f64 + Copy,
        load: impl Fn(f64, Quaternion, Vector3) -> Vector3,
    ) {
        let stored = project(cfg, self.h);
        let j = cfg.inertia();
        let rhs = |t: f64, (q, w): (Quaternion, Vector3)| {
            let [x, y, z] = w.0;
            let h: Vector3 = Vector3(from_fn(|i| {
                j[i] * w.0[i] + (stored.0[i] - reaction.0[i] * t)
            }));
            let gyro = w.cross(h);
            let dq = Quaternion(q.product(Quaternion([0., x, y, z])).0.map(|v| v * 0.5));
            let external = load(t, q, w);
            let dw: Vector3 = Vector3(from_fn(|i| {
                (reaction.0[i] - gyro.0[i] + external.0[i]) / j[i]
            }));
            (dq, dw)
        };
        let step = dt / steps as f64;
        for k in 0..steps {
            let t = k as f64 * step;
            let advance = |(dq, dw): (Quaternion, Vector3), d: f64| {
                (
                    Quaternion(from_fn(|i| self.q.0[i] + d * dq.0[i])),
                    Vector3(from_fn(|i| self.rate.0[i] + d * dw.0[i])),
                )
            };
            let a = rhs(t, (self.q, self.rate));
            let b = rhs(t + step / 2., advance(a, step / 2.));
            let c = rhs(t + step / 2., advance(b, step / 2.));
            let d = rhs(t + step, advance(c, step));
            let weighted = |a, b, c, d| (a + 2. * (b + c) + d) / 6.;
            let slope = (
                Quaternion(from_fn(|i| {
                    weighted(a.0.0[i], b.0.0[i], c.0.0[i], d.0.0[i])
                })),
                Vector3(from_fn(|i| {
                    weighted(a.1.0[i], b.1.0[i], c.1.0[i], d.1.0[i])
                })),
            );
            (self.q, self.rate) = advance(slope, step);
            self.q = self.q.normalize_with(sqrt).0;
        }
    }

    /// Advance finite in-range state under constant wheel torques for a nonnegative
    /// duration in seconds. Observe each achieved segment before integration.
    pub fn advance(
        &mut self,
        cfg: &impl Geometry,
        u: Wheels,
        duration: f64,
        steps: usize,
        sqrt: impl Fn(f64) -> f64 + Copy,
        observe: impl FnMut(Wheels, Vector3, f64),
    ) {
        self.loaded(cfg, u, duration, steps, sqrt, observe, |_, _, _| {
            Vector3::ZERO
        })
    }

    /// As in advance, with external body torque in N m at each RK stage.
    /// Elapsed seconds start at zero and continue across wheel stops.
    /// Intermediate quaternions are RK states, not normalized samples.
    #[allow(clippy::too_many_arguments)]
    pub fn loaded(
        &mut self,
        cfg: &impl Geometry,
        mut u: Wheels,
        mut remaining: f64,
        steps: usize,
        sqrt: impl Fn(f64) -> f64 + Copy,
        mut observe: impl FnMut(Wheels, Vector3, f64),
        load: impl Fn(f64, Quaternion, Vector3) -> Vector3,
    ) {
        let mut elapsed = 0.;
        assert!(steps > 0);
        // Each interior breakpoint retires at least one wheel, even when
        // multiple stops coincide or a wheel starts exactly at capacity.
        while remaining > 0. {
            let stops: Wheels = from_fn(|i| {
                if u[i] == 0. {
                    return f64::INFINITY;
                }
                (cfg.capacity(i).copysign(u[i]) - self.h[i]) / u[i]
            });
            let dt = stops.into_iter().fold(remaining, f64::min);
            if dt > 0. {
                let reaction = Vector3(project(cfg, u.map(|x| -x)).0.map(|x| x + 0.));
                observe(u, reaction, dt);
                self.segment(cfg, reaction, dt, steps, sqrt, |t, q, w| {
                    load(elapsed + t, q, w)
                });
                elapsed += dt;
            }
            for i in 0..4 {
                let cap = cfg.capacity(i);
                if stops[i] <= dt {
                    self.h[i] = cap.copysign(u[i]);
                    u[i] = 0.;
                } else {
                    self.h[i] = (self.h[i] + u[i] * dt).clamp(-cap, cap);
                }
            }
            remaining -= dt;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    struct Axial;
    impl Geometry for Axial {
        fn inertia(&self) -> [f64; 3] {
            [4., 5., 6.]
        }
        fn axis(&self, _: usize) -> Vector3 {
            Vector3([1., 0., 0.])
        }
        fn capacity(&self, _: usize) -> f64 {
            0.2
        }
    }
    #[test]
    fn ramp_continues_across_stops() {
        let mut p = Plant {
            q: Quaternion([1., 0., 0., 0.]),
            rate: Vector3::ZERO,
            h: [0.195, 0.19, 0., 0.],
        };
        let mut segments = 0;
        p.loaded(
            &Axial,
            [0.02, 0.02, 0., 0.],
            1.,
            4,
            f64::sqrt,
            |_, _, _| segments += 1,
            |t, _, _| Vector3([0.04 * t, 0., 0.]),
        );
        assert_eq!(segments, 3);
        assert!((4. * p.rate.0[0] - (0.02 - 0.015)).abs() < 1e-15);
    }
}
