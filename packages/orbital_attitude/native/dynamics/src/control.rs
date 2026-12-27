#[cfg(test)]
use crate::step::State;
use crate::{math::*, Failure, Model, Settings};
use orbital_attitude_control::{
    self as portable, Capacity, Clips, Config, Demand, Estimate, Gains, Held, Interval, Spec,
    Staged, Status, TickError,
};

#[derive(rustler::NifMap)]
#[rustler(decode)]
pub struct Wheel {
    pub axis: Triple,
    pub cap: f64,
    pub rated: f64,
    pub rotor: f64,
    pub curve: Vec<(f64, f64)>,
    pub allocation: Triple,
}
#[derive(Default, rustler::NifMap)]
#[rustler(encode)]
pub struct Limits {
    pub peak_momentum_nms: f64,
    pub margin_nms: f64,
    pub peak_torque_nm: f64,
    pub torque: (usize, f64),
    pub envelope: (usize, f64),
    pub momentum: (usize, f64),
}
fn clipped(counter: &mut (usize, f64), dt: f64) {
    counter.0 += 1;
    counter.1 += dt
}
#[cfg(test)]
impl Wheel {
    fn limit(&self, h: f64, demand: f64, dt: f64, stats: &mut Limits) -> f64 {
        let mut u = demand.clamp(-self.rated, self.rated);
        if u != demand {
            clipped(&mut stats.torque, dt)
        }
        // Include the motoring portion of a hold that brakes through zero.
        let reach = (h * u.signum() + u.abs() * dt).min(self.cap);
        if reach > 0. && !self.curve.is_empty() {
            let speed = reach / self.rotor;
            let i = self
                .curve
                .partition_point(|&(x, _)| x < speed)
                .clamp(1, self.curve.len() - 1);
            let (x, a) = self.curve[i - 1];
            let (y, b) = self.curve[i];
            let bound = a + (b - a) * ((speed - x) / (y - x)).clamp(0., 1.);
            if u.abs() > bound {
                u = bound.copysign(u);
                clipped(&mut stats.envelope, dt)
            }
        }
        let applied = u.clamp((-self.cap - h) / dt, (self.cap - h) / dt);
        if applied != u {
            clipped(&mut stats.momentum, dt)
        }
        stats.peak_torque_nm = stats.peak_torque_nm.max(applied.abs());
        applied
    }
}
pub struct Control {
    clips: Vec<Clips>,
    stage: Vec<Staged>,
    pub h: Vec<f64>,
    pub requested: Vec<f64>,
    pub applied: Vec<f64>,
    pub limits: Vec<Limits>,
    pub command: V,
    pub reaction: V,
    pub stored: V,
    pub angle: f64,
    pub rate_error: f64,
}
impl Control {
    pub fn new(h: Vec<f64>) -> Self {
        let n = h.len();
        Self {
            h,
            clips: vec![Clips::default(); n],
            stage: vec![Staged::default(); n],
            requested: vec![0.; n],
            applied: vec![0.; n],
            limits: (0..n).map(|_| Limits::default()).collect(),
            command: ZERO,
            reaction: ZERO,
            stored: ZERO,
            angle: 0.,
            rate_error: 0.,
        }
    }
    #[cfg(test)]
    pub fn update(&mut self, m: &Model, elapsed: f64) {
        self.stored = ZERO;
        for (i, w) in m.wheels.iter().enumerate() {
            let h = (self.h[i] + self.applied[i] * elapsed).clamp(-w.cap, w.cap);
            self.h[i] = h;
            self.stored = add(self.stored, mul(v(w.axis), h));
            let stats = &mut self.limits[i];
            stats.peak_momentum_nms = stats.peak_momentum_nms.max(h.abs());
            stats.margin_nms = w.cap - stats.peak_momentum_nms;
        }
    }
    #[cfg(test)]
    pub fn tick(&mut self, m: &Model, s: &Settings, y: State, reference: Option<State>, dt: f64) {
        if let Some(r) = reference {
            let inv = conj(q4(&y));
            let w = vec3(&y[4..]);
            let error = product(inv, q4(&r));
            let sign = error
                .iter()
                .find(|&&x| x != 0.)
                .copied()
                .unwrap_or(1.)
                .signum();
            let axis = mul(vec3(&error[1..]), sign);
            let wr = rotate(inv, vec3(&r[4..]));
            let dw = sub(w, wr);
            self.angle = 2. * norm(axis).atan2(error[0].abs()).to_degrees();
            self.rate_error = norm(dw).to_degrees();
            if dt == 0. {
                return;
            }
            let accel = sub(rotate(inv, vec3(&r[7..])), cross(w, wr));
            let pd = sub(mul(axis, 2. * s.wn * s.wn), mul(dw, 2. * s.wn * s.zeta));
            let j = m.inertia();
            self.command = add(mv(j, add(accel, pd)), cross(w, add(mv(j, w), self.stored)));
        } else if dt == 0. {
            return;
        } else {
            self.command = ZERO
        }
        self.reaction = ZERO;
        for (i, wheel) in m.wheels.iter().enumerate() {
            let demand = if reference.is_some() {
                -dot(v(wheel.allocation), self.command)
            } else {
                s.command[i]
            };
            if reference.is_none() {
                self.command = sub(self.command, mul(v(wheel.axis), demand))
            }
            self.requested[i] = demand;
            let applied = wheel.limit(self.h[i], demand, dt, &mut self.limits[i]);
            self.applied[i] = applied;
            self.reaction = sub(self.reaction, mul(v(wheel.axis), applied));
        }
    }
}

pub const MAX_WHEELS: usize = 64;

impl Wheel {
    pub fn view(&self) -> portable::Wheel<'_> {
        portable::Wheel {
            axis: v(self.axis),
            allocation: v(self.allocation),
            capacity_nms: self.cap,
            rated_nm: self.rated,
            rotor_kg_m2: self.rotor,
            curve: &self.curve,
        }
    }
}

pub fn configure<'a>(
    m: &Model,
    s: &Settings,
    tracking: bool,
    wheels: &'a [portable::Wheel<'a>],
) -> Result<Config<'a>, Failure> {
    Config::new(
        Spec {
            inertia_kg_m2: m.inertia(),
            period_s: s.tick_s,
            gains: tracking.then_some(Gains {
                omega_n: s.wn,
                zeta: s.zeta,
            }),
            wheels,
        },
        Capacity {
            wheels: MAX_WHEELS,
            curve_points: usize::MAX,
        },
    )
    .map_err(|_| Failure::InvalidInput)
}

impl From<TickError> for Failure {
    fn from(error: TickError) -> Self {
        use TickError::*;
        match error {
            Elapsed | Hold => Self::InvalidGrid,
            StageLength
            | FeedbackLength
            | RequestedLength
            | LimitedLength
            | ClipsLength
            | TraceLength
            | DemandLength
            | TrackingUnsupported
            | ReferenceAttitude
            | ReferenceRate
            | ReferenceAcceleration
            | Demand(_)
            | OverCapacity(_) => Self::InvalidInput,
            StoredMomentum | TrackingRate | Command | OpenLoopCommand | Request(_)
            | MomentumRange(_) | EnvelopeSpeed(_) | Reaction | EstimateAttitude | BodyRate
            | Feedback(_) => Self::NumericalRange,
        }
    }
}

impl Control {
    pub fn passive(&mut self, model: &Model) {
        for ((wheel, h), stats) in model.wheels.iter().zip(&mut self.h).zip(&mut self.limits) {
            *h = (*h + 0.).clamp(-wheel.cap, wheel.cap);
            self.stored = add(self.stored, mul(v(wheel.axis), *h));
            stats.peak_momentum_nms = h.abs();
            stats.margin_nms = wheel.cap - h.abs();
        }
    }

    pub fn sample(
        &mut self,
        config: &Config,
        estimate: Estimate,
        demand: Demand,
        interval: Interval,
    ) -> Result<(), Failure> {
        for (((wheel, h), u), stats) in config
            .spec()
            .wheels
            .iter()
            .zip(&mut self.h)
            .zip(&self.applied)
            .zip(&mut self.limits)
        {
            let cap = wheel.capacity_nms;
            *h = (*h + u * interval.elapsed_s).clamp(-cap, cap);
            stats.peak_momentum_nms = stats.peak_momentum_nms.max(h.abs());
            stats.margin_nms = cap - stats.peak_momentum_nms;
        }
        let held = Held {
            command_nm: &mut self.command,
            predicted_reaction_nm: &mut self.reaction,
            requested_nm: &mut self.requested,
            limited_nm: &mut self.applied,
            clips: &mut self.clips,
            trace: None,
        };
        let observation = portable::prepare(config, &estimate, demand, &self.h, interval, held)?
            .evaluate(&mut self.stage)?;
        self.stored = observation.stored_nms;
        if let Some(e) = observation.tracking {
            self.angle = 2. * norm(e.vector).atan2(e.abs_scalar).to_degrees();
            self.rate_error = norm(e.delta_rate).to_degrees();
        }
        if let Status::Commanded { hold_s } = observation.status {
            for ((stats, flags), u) in self.limits.iter_mut().zip(&self.clips).zip(&self.applied) {
                if flags.rating {
                    clipped(&mut stats.torque, hold_s);
                }
                if flags.envelope {
                    clipped(&mut stats.envelope, hold_s);
                }
                if flags.momentum {
                    clipped(&mut stats.momentum, hold_s);
                }
                stats.peak_torque_nm = stats.peak_torque_nm.max(u.abs());
            }
        }
        Ok(())
    }
}
