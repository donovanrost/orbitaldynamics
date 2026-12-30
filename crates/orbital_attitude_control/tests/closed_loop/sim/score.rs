use super::*;
use orbital_foundation_rotation::{Quaternion, Vector3};
use std::array::from_fn;

fn norm(v: Vector3) -> f64 {
    v.0.iter().map(|x| x * x).sum::<f64>().sqrt()
}
fn conjugate(Quaternion([w, x, y, z]): Quaternion) -> Quaternion {
    Quaternion([w, -x, -y, -z])
}

pub(super) fn pointing(reference: Quaternion, q: Quaternion) -> (f64, f64) {
    let [w, x, y, z] = product(conjugate(reference), q).0;
    (w, 2. * norm(Vector3([x, y, z])).atan2(w.abs()).to_degrees())
}

fn momentum(cfg: &Config, p: Plant) -> Vector3 {
    let [x, y, z]: [f64; 3] = from_fn(|i| {
        let mut total = cfg.spec().vehicle.inertia_kg_m2[i][i] * p.rate.0[i];
        for (wheel, h) in cfg.spec().vehicle.wheels.iter().zip(p.h) {
            total += wheel.axis_body.0[i] * h;
        }
        total
    });
    let [_, a, b, c] = product(product(p.q, Quaternion([0., x, y, z])), conjugate(p.q)).0;
    Vector3([a, b, c])
}

#[derive(Debug)]
pub struct Score {
    initial: Vector3,
    pub endpoint: (Quaternion, Vector3, Wheels),
    pub trajectory: Vec<(Quaternion, Vector3, Wheels)>,
    pub margin: f64,
    pub residual: f64,
    pub peak: f64,
    pub squared: f64,
    pub errors: Vec<f64>,
    pub delay_error: f64,
    pub clips: [usize; 3],
    pub mismatch: usize,
    pub stops: [usize; N],
}
impl Score {
    pub(super) fn new(cfg: &Config, p: Plant) -> Self {
        for (i, row) in cfg.spec().vehicle.inertia_kg_m2.iter().enumerate() {
            for (j, value) in row.iter().enumerate() {
                assert!(
                    i == j || *value == 0.,
                    "test plant requires principal body axes"
                );
            }
        }
        Self {
            initial: momentum(cfg, p),
            ..Self::empty(p)
        }
    }
    pub(super) fn empty(p: Plant) -> Self {
        Self {
            initial: Vector3::ZERO,
            margin: f64::INFINITY,
            endpoint: (p.q, p.rate, p.h),
            trajectory: Vec::new(),
            residual: 0.,
            peak: 0.,
            squared: 0.,
            errors: Vec::new(),
            delay_error: 0.,
            clips: [0; 3],
            mismatch: 0,
            stops: [0; N],
        }
    }
    pub(super) fn tick(
        &mut self,
        cfg: &Config,
        p: Plant,
        r: Reference,
        k: usize,
        s: Scenario,
        row: Row,
    ) {
        let Row {
            decision: d,
            command: cmd,
            ..
        } = row;
        self.trajectory.push((p.q, p.rate, p.h));
        let current = momentum(cfg, p);
        let residual = norm(Vector3(from_fn(|i| current.0[i] - self.initial.0[i])));
        assert!(residual <= 1e-10, "tick {k}, H residual {residual}");
        self.residual = self.residual.max(residual);
        assert!((p.q.0.iter().map(|x| x * x).sum::<f64>() - 1.).abs() <= 1e-12);
        for (wheel, h) in cfg.spec().vehicle.wheels.iter().zip(p.h) {
            assert!(h.abs() <= wheel.capacity_nms);
            self.margin = self.margin.min(wheel.capacity_nms - h.abs());
        }
        if k >= 120 {
            let (_, angle) = pointing(r.attitude, p.q);
            assert!(angle.is_finite());
            self.peak = self.peak.max(angle);
            self.squared += angle * angle;
            self.errors.push(angle);
            if s.latency > 0 {
                let [w, x, y, z] = product(conjugate(r.attitude), p.q).0;
                // The true attitude must lead, not trail, the current reference.
                let [u, v, s] = r.rate_inertial_rad_s.vector().0;
                assert!(w * (x * u + y * v + z * s) > 0.);
            }
            let lead = (1e-3 * s.latency.div_ceil(T) as f64).to_degrees();
            self.delay_error = self.delay_error.max((angle - lead).abs());
        }
        if k == s.ticks {
            return;
        }
        if d.mode != Mode::Active {
            assert!(d.observation.is_none());
            assert_eq!(cmd.limited, [0.; N]);
        }
        for c in cmd.clips {
            self.clips[0] += usize::from(c.rating);
            self.clips[1] += usize::from(c.envelope);
            self.clips[2] += usize::from(c.momentum);
        }
    }
    pub(super) fn segment(
        &mut self,
        cfg: &Config,
        u: Wheels,
        reaction: Vector3,
        cmd: Command,
        dt: f64,
        impulse: &mut Wheels,
    ) {
        for i in 0..N {
            impulse[i] += u[i] * dt;
        }
        for (i, applied) in reaction.0.into_iter().enumerate() {
            let mut balance = applied;
            let mut delta = applied - cmd.reaction.0[i];
            for (n, w) in cfg.spec().vehicle.wheels.iter().enumerate() {
                balance += w.axis_body.0[i] * u[n];
                delta += w.axis_body.0[i] * (u[n] - cmd.limited[n]);
            }
            assert!(balance.abs() <= 1e-15 && delta.abs() <= 1e-15);
        }
        if u == cmd.limited {
            assert_eq!(
                reaction.0.map(f64::to_bits),
                cmd.reaction.0.map(f64::to_bits)
            );
        } else {
            self.mismatch += 1;
        }
    }
    pub fn rms(&self) -> f64 {
        (self.squared / self.errors.len() as f64).sqrt()
    }
}
