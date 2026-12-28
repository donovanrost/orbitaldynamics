pub type Vector = [f64; 3];
pub type Quaternion = [f64; 4];
pub type Wheels = [f64; 4];

/// Positive diagonal locked inertia, body axes and positive momentum limits in SI.
pub trait Geometry {
    fn inertia(&self) -> Vector;
    fn axis(&self, i: usize) -> Vector;
    fn capacity(&self, i: usize) -> f64;
}

use core::array::from_fn;

pub fn product([a, b, c, d]: Quaternion, [e, f, g, h]: Quaternion) -> Quaternion {
    [
        a * e - b * f - c * g - d * h,
        a * f + b * e + c * h - d * g,
        a * g - b * h + c * e + d * f,
        a * h + b * g - c * f + d * e,
    ]
}
pub fn unit(q: Quaternion, sqrt: impl Fn(f64) -> f64 + Copy) -> Quaternion {
    let norm = sqrt(q.iter().map(|x| x * x).sum::<f64>());
    q.map(|x| x / norm)
}
#[derive(Clone, Copy, Debug)]
pub struct Plant {
    pub q: Quaternion,
    pub rate: Vector,
    pub h: Wheels,
}

fn project(cfg: &impl Geometry, values: Wheels) -> Vector {
    from_fn(|i| {
        values
            .into_iter()
            .enumerate()
            .map(|(k, x)| cfg.axis(k)[i] * x)
            .sum()
    })
}

impl Plant {
    // Integrate q and body rate. The wheels' contribution to body-frame
    // momentum is affine on each segment, including the intermediate stages.
    fn segment(
        &mut self,
        cfg: &impl Geometry,
        reaction: Vector,
        dt: f64,
        steps: usize,
        sqrt: impl Fn(f64) -> f64 + Copy,
    ) {
        let stored = project(cfg, self.h);
        let j = cfg.inertia();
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
            self.q = unit(self.q, sqrt);
        }
    }

    /// Advance finite in-range state under constant wheel torques for a nonnegative
    /// duration in seconds. Observe each achieved segment before integration.
    pub fn advance(
        &mut self,
        cfg: &impl Geometry,
        mut u: Wheels,
        mut remaining: f64,
        steps: usize,
        sqrt: impl Fn(f64) -> f64 + Copy,
        mut observe: impl FnMut(Wheels, Vector, f64),
    ) {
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
                let reaction = project(cfg, u.map(|x| -x)).map(|x| x + 0.);
                observe(u, reaction, dt);
                self.segment(cfg, reaction, dt, steps, sqrt);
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
