use super::*;
use control::{Control, Input};

use orbital_attitude_control::{decode_reference, Config, Estimate, Interval};
use step::State;

/// Momentum residual is the maximum norm of H − H₀ − external impulse at
/// output nodes. Tracking statistics include every tick from settle time
/// through the terminal observation, even when diagnostics are disabled.
#[derive(Debug, Default)]
pub struct Summary {
    pub integrator: Stats,
    pub wheels: Vec<Limits>,
    pub max_momentum_residual_nms: f64,
    pub max_error_deg: f64,
    pub rms_error_deg: f64,
    pub error_samples: usize,
}

/// Simulated plant truth at one output epoch. Spatial rate is inertial.
#[derive(Debug, Clone, Copy)]
pub struct Node {
    pub epoch_s: f64,
    pub attitude: Q,
    pub spatial_rate_deg_s: V,
}

/// All diagnostic values are finite and borrowed wheel slices are valid only
/// for this call. Body torques are right-sided
/// except at the terminal sample, which retains the last hold. External loads use the output attitude.
#[derive(Debug)]
pub struct Diagnostics<'a> {
    pub body_rate_rad_s: V,
    pub wheel_momentum_nms: &'a [f64],
    pub requested_wheel_nm: &'a [f64],
    pub applied_wheel_nm: &'a [f64],
    pub command_nm: V,
    pub reaction_nm: V,
    pub loads: Loads,
    pub tracking_error_deg: f64,
    pub rate_error_deg_s: f64,
    pub momentum_inertial_nms: V,
    pub impulse_inertial_nms: V,
    pub locked_energy_j: f64,
    pub norm_defect: f64,
}

/// Final plant truth and statistics, including ticks skipped by the output stride.
#[derive(Debug)]
pub struct Outcome {
    pub attitude: Q,
    pub body_rate_rad_s: V,
    pub wheel_momentum_nms: Vec<f64>,
    pub summary: Summary,
}

type SinkResult = Result<(), Error>;
struct Output<F> {
    sink: F,
    count: usize,
    previous: Option<(f64, Q, f64)>,
    initial_h: V,
    summary: Summary,
}
impl<F> Output<F> {
    fn sample<D, T: TorqueModel, R: RowSource<10>, O: RowSource<11>>(
        &mut self,
        plan: &Plan<'_, T, R, O>,
        c: &Control,
        driver: &D,
        t: f64,
        (y, defect): (State, f64),
    ) -> Result<(), Error>
    where
        F: FnMut(Node, Option<Diagnostics<'_>>, &D, &Control) -> SinkResult,
    {
        let m = &plan.model;
        let s = &plan.run;
        let q = q4(&y);
        let w = vec3(&y[4..]);
        let impulse = vec3(&y[7..]);
        let epoch = s.epoch_s + t;
        let speed = norm(w);
        if let Some((last, p, rate)) = self.previous {
            let dot: f64 = (0..4).map(|i| p.0[i] * q.0[i]).sum();
            if epoch <= last
                || dot < 1e-12
                || (epoch - last) * rate.max(speed) >= std::f64::consts::PI
            {
                return Err(Error::AmbiguousAttitudeInterval);
            }
        }
        self.previous = Some((epoch, q, speed));

        let spatial_rate_deg_s = V(rotate(q, w).0.map(f64::to_degrees));
        if !epoch.is_finite()
            || !q
                .0
                .iter()
                .chain(&spatial_rate_deg_s.0)
                .all(|v| v.is_finite())
        {
            return Err(Error::NumericalRange);
        }
        let node = Node {
            epoch_s: epoch,
            attitude: q,
            spatial_rate_deg_s,
        };
        let jw = mv(m.vehicle.inertia_kg_m2, w);
        let momentum = rotate(q, jw + c.plant.stored);
        if self.count == 0 {
            self.initial_h = momentum
        }
        let residual = norm((momentum - self.initial_h) - impulse);
        if !residual.is_finite() {
            return Err(Error::NumericalRange);
        }
        self.summary.max_momentum_residual_nms =
            self.summary.max_momentum_residual_nms.max(residual);
        self.count += 1;

        let diagnostics = if s.diagnostics {
            let loads = plan.loads(t, q, w)?;
            let locked_energy_j = 0.5 * w.dot(jw);
            if !locked_energy_j.is_finite()
                || !defect.is_finite()
                || !loads
                    .components
                    .iter()
                    .flatten()
                    .flat_map(|v| &v.0)
                    .all(|v| v.is_finite())
            {
                return Err(Error::NumericalRange);
            }
            // Finite spatial rate and residual rule out nonfinite body rate,
            // momentum and impulse. Wheel momentum is clamped to finite capacity.
            // Control validates requests, limits and reactions before publishing,
            // checks rate error and computes the bounded angle with atan2.
            Some(Diagnostics {
                body_rate_rad_s: w,
                wheel_momentum_nms: &c.plant.h,
                requested_wheel_nm: &c.requested,
                applied_wheel_nm: &c.plant.applied,
                command_nm: c.command,
                reaction_nm: c.plant.reaction,
                loads,
                tracking_error_deg: c.angle,
                rate_error_deg_s: c.rate_error,
                momentum_inertial_nms: momentum,
                impulse_inertial_nms: impulse,
                locked_energy_j,
                norm_defect: defect,
            })
        } else {
            None
        };
        (self.sink)(node, diagnostics, driver, c)
    }
}

pub(crate) trait Driver {
    fn accepted(&mut self, _i: usize, _step: &step::Step) -> Result<(), Error> {
        Ok(())
    }
    fn times(&self, i: usize, ticks: usize, tick_s: f64, duration: f64) -> (f64, f64) {
        let passive = ticks == 0;
        let t = if !passive && i == ticks {
            duration
        } else {
            i as f64 * tick_s
        };
        let end = if passive || i + 1 >= ticks {
            duration
        } else {
            (i + 1) as f64 * tick_s
        };

        (t, end)
    }
    fn tick(
        &mut self,
        config: &Config,
        control: &mut Control,
        i: usize,
        y: &State,
        interval: Interval,
    ) -> Result<f64, Error>;
}

struct BuiltIn<'a, R>(Mode<'a, R>);
impl<R: RowSource<10>> Driver for BuiltIn<'_, R> {
    #[inline]
    fn tick(
        &mut self,
        config: &Config,
        control: &mut Control,
        i: usize,
        y: &State,
        interval: Interval,
    ) -> Result<f64, Error> {
        let reference;
        let (input, settle_s) = match self.0 {
            Mode::IdealTracking {
                references,
                settle_s,
                ..
            } => {
                fn ideal_knowledge(y: &State) -> Estimate {
                    Estimate {
                        attitude: q4(y),
                        body_rate: vec3(&y[4..]),
                    }
                }
                reference = decode_reference(
                    references
                        .row(i)
                        .ok_or(Error::InvalidInput("reference rows"))?,
                );
                (Input::Ideal(ideal_knowledge(y), &reference), settle_s)
            }
            Mode::OpenLoop { command_nm, .. } => (
                Input::Physical(command_nm, q4(y), vec3(&y[4..])),
                f64::INFINITY,
            ),
            Mode::Passive | Mode::Measured { .. } => return Err(Error::InvalidGrid),
        };
        control.advance(config, interval);
        control.sample(config, input, interval)?;
        Ok(settle_s)
    }
}

impl<T: TorqueModel, R: RowSource<10>, O: RowSource<11>> Plan<'_, T, R, O> {
    #[inline(always)]
    fn loads(&self, elapsed_s: f64, attitude: Q, body_rate_rad_s: V) -> Result<Loads, Error> {
        let forcing = self
            .run
            .orbit
            .map(|orbit| orbit.sample(elapsed_s))
            .transpose()?;
        let loads = self.torque.loads(&Stage {
            elapsed_s,
            attitude,
            body_rate_rad_s,
            forcing,
        })?;
        if !loads.body_nm.0.iter().all(|v| v.is_finite()) {
            return Err(Error::NumericalRange);
        }
        Ok(loads)
    }

    /// Run a whole arc. The sink may return [Error::Output] on exhaustion.
    /// Discard all provisional writes on any error, including an invalid late
    /// reference, ambiguous attitude interval, numerical failure or step limit.
    pub fn simulate(
        &self,
        mut sink: impl FnMut(Node, Option<Diagnostics<'_>>) -> Result<(), Error>,
    ) -> Result<Outcome, Error> {
        if matches!(self.run.mode, Mode::Measured { .. }) {
            return Err(Error::InvalidInput("built-in mode"));
        }
        self.run_driver(BuiltIn(self.run.mode), |node, diagnostics, _, _| {
            sink(node, diagnostics)
        })
    }

    pub(crate) fn run_driver<D: Driver>(
        &self,
        mut driver: D,
        sink: impl FnMut(Node, Option<Diagnostics<'_>>, &D, &Control) -> SinkResult,
    ) -> Result<Outcome, Error> {
        let initial = self.run.initial;
        let mut control = Control::new(initial.wheel_momentum_nms.to_vec());
        let mut output = Output {
            sink,
            count: 0,
            previous: None,
            initial_h: ZERO,
            summary: Summary::default(),
        };
        let (stats, y) = if self.torque.unforced(forces::ZeroCheck) {
            propagate::<false, _, _, _, _>(self, &mut control, &mut output, &mut driver)?
        } else {
            propagate::<true, _, _, _, _>(self, &mut control, &mut output, &mut driver)?
        };
        if output.count != self.outputs {
            return Err(Error::InvalidGrid);
        }
        let mut summary = output.summary;
        summary.integrator = stats;
        summary.wheels = control.plant.limits;
        if summary.error_samples > 0 {
            summary.rms_error_deg = (summary.rms_error_deg / summary.error_samples as f64).sqrt()
        }
        Ok(Outcome {
            attitude: q4(&y),
            body_rate_rad_s: vec3(&y[4..]),
            wheel_momentum_nms: control.plant.h,
            summary,
        })
    }
}

fn propagate<
    const EXTERNAL: bool,
    D: Driver,
    T: TorqueModel,
    R: RowSource<10>,
    O: RowSource<11>,
>(
    plan: &Plan<'_, T, R, O>,
    control: &mut Control,
    output: &mut Output<impl FnMut(Node, Option<Diagnostics<'_>>, &D, &Control) -> SinkResult>,
    driver: &mut D,
) -> Result<(Stats, State), Error> {
    let m = &plan.model;
    let s = &plan.run;
    let mut y = [0.; 10];
    y[..4].copy_from_slice(&s.initial.attitude.0);
    y[4..7].copy_from_slice(&s.initial.body_rate_rad_s.0);
    let passive = plan.ticks == 0;
    if passive {
        control.passive(m)
    }
    let tick_s = plan.config.spec().period_s;
    let mut stats = Stats::default();
    let mut defect = 0.;
    let mut last = 0.;
    let j = m.vehicle.inertia_kg_m2;
    let inv = plan.inverse;
    for i in 0..=plan.ticks {
        let (t, end) = driver.times(i, plan.ticks, tick_s, s.duration_s);
        if !passive {
            let settle_s = driver.tick(
                &plan.config,
                control,
                i,
                &y,
                Interval {
                    elapsed_s: t - last,
                    hold_s: end - t,
                },
            )?;
            if t >= settle_s {
                let sum = &mut output.summary;
                sum.max_error_deg = sum.max_error_deg.max(control.angle);
                sum.rms_error_deg += control.angle.powi(2);
                sum.error_samples += 1;
            }
        }
        if i % plan.stride == 0 || i == plan.ticks {
            output.sample(plan, control, driver, t, (y, defect))?
        }
        if !passive && i == plan.ticks {
            break;
        }
        let rhs = |time: f64, state: State| {
            let q = q4(&state);
            let w = vec3(&state[4..]);
            // Only external torque and its inertial impulse need a stage rotation.
            // Wheel reaction still acts on the body throughout the hold.
            let (torque, impulse_rate) = if !EXTERNAL {
                (ZERO, ZERO)
            } else {
                let rotation = q.normalize_with(f64::sqrt).0;
                let torque = plan.loads(time, rotation, w)?.body_nm;
                (torque, rotate(rotation, torque))
            };
            let stored = control.plant.stored - control.plant.reaction.scale(time - t);
            let dw = mv(
                inv,
                (torque + control.plant.reaction) - w.cross(mv(j, w) + stored),
            );
            let dq = q.product(Q([0., w.0[0], w.0[1], w.0[2]])).0;
            Ok([
                dq[0] * 0.5,
                dq[1] * 0.5,
                dq[2] * 0.5,
                dq[3] * 0.5,
                dw.0[0],
                dw.0[1],
                dw.0[2],
                impulse_rate.0[0],
                impulse_rate.0[1],
                impulse_rate.0[2],
            ])
        };
        (y, defect) = step::advance(&s.solver, &mut stats, t, end, y, rhs, |step| {
            driver.accepted(i, step)?;
            while passive && output.count < plan.outputs {
                let at = if output.count + 1 == plan.outputs {
                    s.duration_s
                } else {
                    output.count as f64 * s.step_s
                };
                if at > step.end {
                    break;
                }

                output.sample(plan, control, driver, at, step.sample(at))?;
            }
            Ok(())
        })?;
        last = t;
    }
    Ok((stats, y))
}
