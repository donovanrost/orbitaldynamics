use super::*;
use std::array::from_fn;

fn norm(v: Vector) -> f64 {
    v.iter().map(|x| x * x).sum::<f64>().sqrt()
}
fn conjugate([w, x, y, z]: Quaternion) -> Quaternion {
    [w, -x, -y, -z]
}

pub(super) fn pointing(reference: Quaternion, q: Quaternion) -> (f64, f64) {
    let [w, x, y, z] = product(conjugate(reference), q);
    (w, 2. * norm([x, y, z]).atan2(w.abs()).to_degrees())
}

fn momentum(cfg: &Config, p: Plant) -> Vector {
    let [x, y, z]: Vector = from_fn(|i| {
        let mut total = cfg.spec().inertia_kg_m2[i][i] * p.rate[i];
        for (wheel, h) in cfg.spec().wheels.iter().zip(p.h) {
            total += wheel.axis[i] * h;
        }
        total
    });
    let [_, a, b, c] = product(product(p.q, [0., x, y, z]), conjugate(p.q));
    [a, b, c]
}

#[derive(Debug, Default)]
pub struct Score {
    initial: Vector,
    pub endpoint: (Quaternion, Vector, Wheels),
    pub trajectory: Vec<(Quaternion, Vector, Wheels)>,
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
        for (i, row) in cfg.spec().inertia_kg_m2.iter().enumerate() {
            for (j, value) in row.iter().enumerate() {
                assert!(
                    i == j || *value == 0.,
                    "test plant requires principal body axes"
                );
            }
        }
        Self {
            initial: momentum(cfg, p),
            margin: f64::INFINITY,
            ..Self::default()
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
        let residual = norm(from_fn(|i| current[i] - self.initial[i]));
        assert!(residual <= 1e-10, "tick {k}, H residual {residual}");
        self.residual = self.residual.max(residual);
        assert!((p.q.iter().map(|x| x * x).sum::<f64>() - 1.).abs() <= 1e-12);
        for (wheel, h) in cfg.spec().wheels.iter().zip(p.h) {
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
                let [w, x, y, z] = product(conjugate(r.attitude), p.q);
                // The true attitude must lead, not trail, the current reference.
                assert!(w * (x * r.rate[0] + y * r.rate[1] + z * r.rate[2]) > 0.);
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
        reaction: Vector,
        cmd: Command,
        dt: f64,
        impulse: &mut Wheels,
    ) {
        for i in 0..N {
            impulse[i] += u[i] * dt;
        }
        for (i, applied) in reaction.into_iter().enumerate() {
            let mut balance = applied;
            let mut delta = applied - cmd.reaction[i];
            for (n, w) in cfg.spec().wheels.iter().enumerate() {
                balance += w.axis[i] * u[n];
                delta += w.axis[i] * (u[n] - cmd.limited[n]);
            }
            assert!(balance.abs() <= 1e-15 && delta.abs() <= 1e-15);
        }
        if u == cmd.limited {
            assert_eq!(reaction.map(f64::to_bits), cmd.reaction.map(f64::to_bits));
        } else {
            self.mismatch += 1;
        }
    }
    pub fn rms(&self) -> f64 {
        (self.squared / self.errors.len() as f64).sqrt()
    }
}
