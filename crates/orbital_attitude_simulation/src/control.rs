use crate::{math::*, Error, Model};
use orbital_attitude_control::{
    self as portable, Clips, Config, Demand, Estimate, Held, Interval, Staged, Status,
};

/// Per-wheel extrema and clipping totals. Each pair counts affected holds
/// and sums their lengths in seconds. Causes can overlap.
#[derive(Default, Debug)]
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

/// Physical wheel state. Only applied torques drive the next hold.
pub struct Actuators {
    pub clips: Vec<Clips>,
    stage: Vec<Staged>,
    pub h: Vec<f64>,
    pub applied: Vec<f64>,
    pub limits: Vec<Limits>,
    pub reaction: V,
    pub stored: V,
}

pub struct Control {
    pub plant: Actuators,
    pub requested: Vec<f64>,
    pub command: V,
    pub angle: f64,
    pub rate_error: f64,
}
impl Control {
    pub fn new(h: Vec<f64>) -> Self {
        let n = h.len();
        Self {
            plant: Actuators {
                h,
                clips: vec![Clips::default(); n],
                stage: vec![Staged::default(); n],
                applied: vec![0.; n],
                limits: (0..n).map(|_| Limits::default()).collect(),
                reaction: ZERO,
                stored: ZERO,
            },
            requested: vec![0.; n],
            command: ZERO,
            angle: 0.,
            rate_error: 0.,
        }
    }

    fn record_error(&mut self, vector: V, abs_scalar: f64, delta_rate: V) -> Result<(), Error> {
        self.angle = 2. * norm(vector).atan2(abs_scalar).to_degrees();
        self.rate_error = norm(delta_rate).to_degrees();
        if !self.rate_error.is_finite() {
            return Err(Error::NumericalRange);
        }
        Ok(())
    }

    pub fn observe(
        &mut self,
        q: Q,
        w: V,
        reference: &orbital_foundation_rotation::Reference,
    ) -> Result<(), Error> {
        // Score truth independently of any predicted tracking error. Both
        // quaternion signs give the same angle, including at a half turn.
        portable::validate_motion(&q, &w)?;
        portable::validate_reference(reference)?;
        let inverse = q.conjugate();
        let Q([scalar, x, y, z]) = inverse.product(reference.attitude);
        let delta = w - rotate(inverse, reference.rate_inertial_rad_s.vector());
        self.record_error(V([x, y, z]), scalar.abs(), delta)
    }

    pub fn passive(&mut self, model: &Model) {
        for ((wheel, h), stats) in model
            .vehicle
            .wheels
            .iter()
            .zip(&mut self.plant.h)
            .zip(&mut self.plant.limits)
        {
            // Match the initial zero-torque advance, including signed zero.
            *h = (*h + 0.).clamp(-wheel.capacity_nms, wheel.capacity_nms);
            self.plant.stored = self.plant.stored + wheel.axis_body.scale(*h);
            stats.peak_momentum_nms = h.abs();
            stats.margin_nms = wheel.capacity_nms - h.abs();
        }
    }

    #[inline]
    pub fn advance(&mut self, config: &Config, interval: Interval) {
        for (((wheel, h), u), stats) in config
            .spec()
            .vehicle
            .wheels
            .iter()
            .zip(&mut self.plant.h)
            .zip(&self.plant.applied)
            .zip(&mut self.plant.limits)
        {
            let cap = wheel.capacity_nms;
            *h = (*h + u * interval.elapsed_s).clamp(-cap, cap);
            stats.peak_momentum_nms = stats.peak_momentum_nms.max(h.abs());
            stats.margin_nms = cap - stats.peak_momentum_nms;
        }
    }

    #[inline]
    pub fn sample(
        &mut self,
        config: &Config,
        input: Input<'_>,
        interval: Interval,
    ) -> Result<(), Error> {
        let held = Held {
            command_nm: &mut self.command,
            predicted_reaction_nm: &mut self.plant.reaction,
            requested_nm: &mut self.requested,
            limited_nm: &mut self.plant.applied,
            clips: &mut self.plant.clips,
            trace: None,
        };
        let observation = match input {
            Input::Ideal(estimate, reference) => portable::prepare(
                config,
                &estimate,
                Demand::Track(reference),
                &self.plant.h,
                interval,
                held,
            )?
            .evaluate(&mut self.plant.stage)?,
            Input::Physical(request, q, w) => {
                let sample = portable::preflight(config, &self.plant.h, interval, held)?;
                portable::validate_motion(&q, &w)?;
                sample.apply(request, &mut self.plant.stage)?
            }
        };
        self.plant.stored = observation.stored_nms;
        if let Some(e) = observation.tracking {
            self.record_error(e.vector, e.abs_scalar, e.delta_rate)?;
        }
        if let Status::Commanded { hold_s } = observation.status {
            for ((stats, flags), u) in self
                .plant
                .limits
                .iter_mut()
                .zip(&self.plant.clips)
                .zip(&self.plant.applied)
            {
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

pub enum Input<'a> {
    Ideal(Estimate, &'a orbital_foundation_rotation::Reference),
    Physical(&'a [f64], Q, V),
}
