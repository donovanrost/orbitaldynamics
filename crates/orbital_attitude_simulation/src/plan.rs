use super::*;
use orbital_attitude_control::{Capacity, Config, Spec};

/// Immutable, validated inputs. No history allocation or tape copy.
#[derive(Debug)]
pub struct Plan<'a, R = &'a [ReferenceRow], O = &'a [[f64; 11]]> {
    pub(crate) model: Model<'a>,
    pub(crate) run: Run<'a, R, O>,
    pub(crate) config: Config<'a>,
    pub(crate) inverse: M,
    pub(crate) ticks: usize,
    pub(crate) stride: usize,
    pub(crate) outputs: usize,
}
impl<R, O> Plan<'_, R, O> {
    /// Control intervals, zero for passive motion.
    pub fn ticks(&self) -> usize {
        self.ticks
    }
    pub fn stride(&self) -> usize {
        self.stride
    }
    /// Includes initial and exact terminal epochs.
    pub fn outputs(&self) -> usize {
        self.outputs
    }
}

fn positive(x: f64) -> bool {
    x.is_finite() && x > 0.
}
fn intervals(duration: f64, step: f64) -> Result<usize, Error> {
    let n = (duration / step).ceil() as usize;
    if !positive(step) || !(1..=1_000_000).contains(&n) {
        return Err(Error::InvalidGrid);
    }
    Ok(if n > 1 && (n - 1) as f64 * step >= duration {
        n - 1
    } else {
        n
    })
}

impl<'a, R: RowSource<10>, O: RowSource<11>> Run<'a, R, O> {
    /// Validate shapes, initial state, model, solver and orbit without allocating.
    /// At most 64 wheels, one million intervals per grid and ten million
    /// integration attempts. Reference values are checked at consumption.
    pub fn prepare(&self, m: &Model<'a>) -> Result<Plan<'a, R, O>, Error> {
        use Error::InvalidInput;
        let s = self.solver;
        if !(1..=10_000_000).contains(&s.max_steps)
            || s.min_step_s > s.max_step_s
            || ![
                s.min_step_s,
                s.max_step_s,
                s.rtol,
                s.atol_q,
                s.atol_rate,
                s.atol_impulse,
            ]
            .into_iter()
            .all(positive)
        {
            return Err(InvalidInput("solver"));
        }
        let d = self.duration_s;
        let step = self.step_s;
        if !positive(d)
            || !positive(step)
            || !(self.epoch_s + d).is_finite()
            || self.epoch_s + d <= self.epoch_s
        {
            return Err(Error::InvalidGrid);
        }
        let (period, gains) = match self.mode {
            Mode::Passive => (1., None),
            Mode::OpenLoop { tick_s, command_nm } => {
                if command_nm.is_empty()
                    || command_nm.len() != m.vehicle.wheels.len()
                    || !command_nm.iter().all(|x| x.is_finite())
                {
                    return Err(InvalidInput("wheel command"));
                }
                (tick_s, None)
            }
            Mode::IdealTracking {
                tick_s,
                gains,
                settle_s,
                ..
            } => {
                if !(0.0..=d).contains(&settle_s) {
                    return Err(InvalidInput("settle time"));
                }
                (tick_s, Some(gains))
            }
        };
        let config = Config::new(
            Spec {
                vehicle: m.vehicle,
                allocation: m.allocation,
                period_s: period,
                gains,
            },
            Capacity {
                wheels: 64,
                curve_points: usize::MAX,
            },
        )
        .map_err(Error::Configuration)?;
        let (ticks, stride, outputs) = if matches!(self.mode, Mode::Passive) {
            (0, 1, intervals(d, step)? + 1)
        } else {
            let stride = (step / period).round();
            if !(1.0..usize::MAX as f64).contains(&stride)
                || (stride * period - step).abs() > 1e-12 * step
                || self.epoch_s + period <= self.epoch_s
            {
                return Err(Error::InvalidGrid);
            }
            let ticks = intervals(d, period)?;
            if let Mode::IdealTracking { references, .. } = self.mode {
                if references.len() != ticks + 1 {
                    return Err(InvalidInput("reference rows"));
                }
            }
            (ticks, stride as usize, ticks.div_ceil(stride as usize) + 1)
        };
        if self.epoch_s + step <= self.epoch_s {
            return Err(Error::InvalidGrid);
        }
        let initial = self.initial;
        if orbital_foundation_rotation::UnitQuaternion::checked(initial.attitude).is_none()
            || !initial.body_rate_rad_s.0.iter().all(|x| x.is_finite())
        {
            return Err(InvalidInput("initial attitude or body rate"));
        }
        let h = initial.wheel_momentum_nms;
        if h.len() != m.vehicle.wheels.len()
            || h.iter()
                .zip(m.vehicle.wheels)
                .any(|(x, w)| !x.is_finite() || x.abs() > w.capacity_nms)
        {
            return Err(InvalidInput("initial momentum"));
        }
        let [a, b, c] = m.vehicle.inertia_kg_m2.map(V);
        let det = a.dot(b.cross(c));
        let inverse = [b.cross(c), c.cross(a), a.cross(b)].map(|x| x.scale(1. / det).0);
        if !positive(det) || !inverse.iter().flatten().all(|v| v.is_finite()) {
            return Err(InvalidInput("inverse inertia"));
        }
        if !positive(m.radius_km)
            || !positive(m.mu_km3_s2)
            || !m.bias_nm.0.iter().all(|x| x.is_finite())
        {
            return Err(InvalidInput("body constants or bias"));
        }
        if (m.drag || m.srp) && m.plates.is_empty() {
            return Err(InvalidInput("missing plates"));
        }
        for p in m.plates {
            if !positive(p.area_m2)
                || !(0.0..=1e15).contains(&p.cd)
                || !(0.0..=1.).contains(&p.rho_diff)
                || !(0.0..=1.).contains(&p.rho_spec)
                || p.rho_spec + p.rho_diff > 1.
                || !p
                    .cop_b_m
                    .0
                    .iter()
                    .chain(&p.normal_b.0)
                    .all(|x| x.is_finite())
                || (norm(p.normal_b) - 1.).abs() > 1e-10
            {
                return Err(InvalidInput("plate"));
            }
        }
        if (m.gravity_gradient || m.drag || m.srp) != self.orbit.is_some() {
            return Err(InvalidInput("orbit presence"));
        }
        if let Some(o) = self.orbit {
            let n = intervals(d, o.step_s)?;
            if o.tape.len() != n + 1 {
                return Err(InvalidInput("orbit rows"));
            }
            for i in 0..=n {
                let r = o.tape.row(i).ok_or(Error::InvalidOrbit)?;
                let at = if i == n { d } else { i as f64 * o.step_s };
                if r[0] != at || !r.iter().all(|x| x.is_finite()) {
                    return Err(Error::InvalidOrbit);
                }
            }
        }
        Ok(Plan {
            model: *m,
            run: *self,
            config,
            inverse,
            ticks,
            stride,
            outputs,
        })
    }
}
