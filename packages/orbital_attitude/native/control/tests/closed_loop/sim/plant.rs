use super::*;
use std::array::from_fn;

pub(super) fn product([a, b, c, d]: Quaternion, [e, f, g, h]: Quaternion) -> Quaternion {
    [
        a * e - b * f - c * g - d * h,
        a * f + b * e + c * h - d * g,
        a * g - b * h + c * e + d * f,
        a * h + b * g - c * f + d * e,
    ]
}
pub(super) fn unit(q: Quaternion) -> Quaternion {
    let norm = q.iter().map(|x| x * x).sum::<f64>().sqrt();
    q.map(|x| x / norm)
}
pub(super) fn rotation(axis: Vector, angle: f64) -> Quaternion {
    let (s, c) = (angle / 2.).sin_cos();
    let [x, y, z] = axis.map(|v| v * s);
    [c, x, y, z]
}
#[derive(Clone, Copy, Debug)]
pub(super) struct Plant {
    pub q: Quaternion,
    pub rate: Vector,
    pub h: Wheels,
}

fn project(cfg: &Config, values: Wheels) -> Vector {
    from_fn(|i| {
        cfg.spec()
            .wheels
            .iter()
            .zip(values)
            .map(|(w, x)| w.axis[i] * x)
            .sum()
    })
}

impl Plant {
    // Integrate q and body rate. The wheels' contribution to body-frame
    // momentum is affine on each segment, including the intermediate stages.
    fn segment(&mut self, cfg: &Config, reaction: Vector, dt: f64, steps: usize) {
        let stored = project(cfg, self.h);
        let j: Vector = from_fn(|i| cfg.spec().inertia_kg_m2[i][i]);
        let rhs = |t: f64, (q, w): (Quaternion, Vector)| {
            let [x, y, z] = w;
            let h: Vector = from_fn(|i| j[i] * w[i] + (stored[i] - reaction[i] * t));
            let gyro = [
                y * h[2] - z * h[1],
                z * h[0] - x * h[2],
                x * h[1] - y * h[0],
            ];
            let dq = product(q, [0., x, y, z]).map(|v| v * 0.5);
            let dw: Vector = from_fn(|i| (reaction[i] - gyro[i]) / j[i]);
            (dq, dw)
        };
        let step = dt / steps as f64;
        for k in 0..steps {
            let t = k as f64 * step;
            let advance = |(dq, dw): (Quaternion, Vector), d: f64| {
                (
                    from_fn(|i| self.q[i] + d * dq[i]),
                    from_fn(|i| self.rate[i] + d * dw[i]),
                )
            };
            let a = rhs(t, (self.q, self.rate));
            let b = rhs(t + step / 2., advance(a, step / 2.));
            let c = rhs(t + step / 2., advance(b, step / 2.));
            let d = rhs(t + step, advance(c, step));
            let weighted = |a, b, c, d| (a + 2. * (b + c) + d) / 6.;
            let slope = (
                from_fn(|i| weighted(a.0[i], b.0[i], c.0[i], d.0[i])),
                from_fn(|i| weighted(a.1[i], b.1[i], c.1[i], d.1[i])),
            );
            (self.q, self.rate) = advance(slope, step);
            self.q = unit(self.q);
        }
    }

    pub fn hold(
        &mut self,
        cfg: &Config,
        mut u: Wheels,
        mut remaining: f64,
        steps: usize,
        mut observe: impl FnMut(Wheels, Vector, f64),
    ) {
        // Each interior breakpoint retires at least one wheel, even when
        // multiple stops coincide or a wheel starts exactly at capacity.
        while remaining > 0. {
            let stops: Wheels = from_fn(|i| {
                if u[i] == 0. {
                    return f64::INFINITY;
                }
                (cfg.spec().wheels[i].capacity_nms.copysign(u[i]) - self.h[i]) / u[i]
            });
            let dt = stops.into_iter().fold(remaining, f64::min);
            if dt > 0. {
                let reaction = project(cfg, u.map(|x| -x)).map(|x| x + 0.);
                observe(u, reaction, dt);
                self.segment(cfg, reaction, dt, steps);
            }
            for i in 0..N {
                let cap = cfg.spec().wheels[i].capacity_nms;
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

#[test]
fn axial_stop_and_coast() {
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    // Opposed transverse components cancel for this tetrahedral array.
    let signs: Wheels = from_fn(|i| wheels[i].axis[2].signum());
    let cfg = model.config(&wheels).unwrap();
    let mut p = Plant {
        q: [1., 0., 0., 0.],
        rate: [0.; 3],
        h: signs.map(|s| s * 0.19),
    };
    let alpha = -4. * wheels[0].axis[2] * 0.02 / 10.;
    p.hold(&cfg, signs.map(|s| s * 0.02), 1., 4, |_, _, _| {});
    let theta = alpha * (0.5 * 0.5 * 0.5 + 0.5 * 0.5);
    assert!((2. * p.q[3].atan2(p.q[0]) - theta).abs() < 1e-12);
    assert!((p.rate[2] - alpha * 0.5).abs() < 1e-12);
    assert_eq!(p.h, signs.map(|s| s * 0.2));
    p.hold(&cfg, signs.map(|s| -s * 0.02), 0.5, 4, |_, _, _| {});
    assert!(p.rate.iter().all(|w| w.abs() < 1e-12));
    assert!((2. * p.q[3].atan2(p.q[0]) - alpha * 0.5).abs() < 1e-12);
}
