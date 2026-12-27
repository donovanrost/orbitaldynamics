mod control;
mod forces;
mod math;
mod pointing;
mod step;

use control::{Control, Limits, Wheel};
use forces::{total, Orbit, Plate};
use math::*;
use orbital_attitude_control::{
    Demand, Estimate, Interval, Reference, ReferenceRow, REFERENCE_WIDTH,
};
use rustler::{Binary, Env, OwnedBinary};
use step::{State, Stats};

#[derive(rustler::NifUnitEnum)]
enum Failure {
    Allocation,
    AmbiguousAttitudeInterval,
    HistoryLimit,
    InvalidGrid,
    InvalidInput,
    InvalidOrbit,
    InvalidSolarGeometry,
    NumericalRange,
    StepLimit,
    StepUnderflow,
}
type Matrix = (Triple, Triple, Triple);
fn matrix(m: Matrix) -> M {
    [v(m.0), v(m.1), v(m.2)]
}
#[derive(rustler::NifMap)]
#[rustler(decode)]
struct Model {
    j: Matrix,
    inverse: Matrix,
    gravity_gradient: bool,
    drag: bool,
    srp: bool,
    bias_nm: Triple,
    mu_km3_s2: f64,
    radius_km: f64,
    plates: Vec<Plate>,
    wheels: Vec<Wheel>,
}
impl Model {
    fn inertia(&self) -> M {
        matrix(self.j)
    }
}

#[derive(rustler::NifMap)]
#[rustler(decode)]
struct Settings {
    epoch: f64,
    duration_s: f64,
    step_s: f64,
    tick_s: f64,
    tape_step_s: f64,
    ticks: usize,
    outputs: usize,
    stride: usize,
    diagnostics: bool,
    settle_s: f64,
    max_steps: usize,
    max_step_s: f64,
    min_step_s: f64,
    rtol: f64,
    atol_q: f64,
    atol_rate: f64,
    atol_impulse: f64,
    wn: f64,
    zeta: f64,
    command: Vec<f64>,
}

#[derive(Default, rustler::NifMap)]
#[rustler(encode)]
struct Summary {
    integrator: Stats,
    wheels: Vec<Limits>,
    max_momentum_residual_nms: f64,
    max_error_deg: f64,
    rms_error_deg: f64,
    error_samples: usize,
}

fn read<const N: usize>(bytes: &[u8], index: usize) -> [f64; N] {
    std::array::from_fn(|i| {
        let pos = (index * N + i) * 8;
        f64::from_ne_bytes(bytes[pos..pos + 8].try_into().unwrap())
    })
}
fn write(buf: &mut [u8], offset: &mut usize, values: &[f64]) -> Result<(), Failure> {
    for &x in values {
        if !x.is_finite() {
            return Err(Failure::NumericalRange);
        }
        buf[*offset..*offset + 8].copy_from_slice(&x.to_ne_bytes());
        *offset += 8;
    }
    Ok(())
}

struct Output {
    profile: OwnedBinary,
    history: OwnedBinary,
    offset: usize,
    count: usize,
    previous: Option<(f64, Q, f64)>,
    initial_h: V,
    summary: Summary,
}
impl Output {
    fn sample(
        &mut self,
        m: &Model,
        s: &Settings,
        orbit: &Orbit,
        c: &Control,
        t: f64,
        (y, defect): (State, f64),
    ) -> Result<(), Failure> {
        let q = q4(&y);
        let w = vec3(&y[4..]);
        let impulse = vec3(&y[7..]);
        let epoch = s.epoch + t;
        let speed = norm(w);
        if let Some((last, p, rate)) = self.previous {
            let dot: f64 = (0..4).map(|i| p[i] * q[i]).sum();
            if epoch <= last
                || dot < 1e-12
                || (epoch - last) * rate.max(speed) >= std::f64::consts::PI
            {
                return Err(Failure::AmbiguousAttitudeInterval);
            }
        }
        self.previous = Some((epoch, q, speed));
        let mut pos = self.count * 64;
        write(&mut self.profile, &mut pos, &[epoch])?;
        write(&mut self.profile, &mut pos, &q)?;
        write(
            &mut self.profile,
            &mut pos,
            &rotate(q, w).map(f64::to_degrees),
        )?;
        let jw = mv(m.inertia(), w);
        let momentum = rotate(q, add(jw, c.stored));
        if self.count == 0 {
            self.initial_h = momentum
        }
        let residual = norm(sub(sub(momentum, self.initial_h), impulse));
        if !residual.is_finite() {
            return Err(Failure::NumericalRange);
        }
        self.summary.max_momentum_residual_nms =
            self.summary.max_momentum_residual_nms.max(residual);
        self.count += 1;
        if s.diagnostics {
            let mut put = |x: &[f64]| write(&mut self.history, &mut self.offset, x);
            put(&w)?;
            put(&c.h)?;
            put(&c.requested)?;
            put(&c.applied)?;
            put(&c.command)?;
            put(&c.reaction)?;
            for torque in orbit.torques(m, t, q)? {
                put(&torque)?
            }
            put(&[c.angle, c.rate_error])?;
            put(&momentum)?;
            put(&impulse)?;
            put(&[0.5 * dot(w, jw), defect])?;
        }
        Ok(())
    }
}
type Run<'a> = (Binary<'a>, Binary<'a>, Vec<f64>, Summary);

#[rustler::nif(schedule = "DirtyCpu")]
fn integrate<'a>(
    env: Env<'a>,
    m: Model,
    s: Settings,
    initial: Vec<f64>,
    momentum: Vec<f64>,
    tape: Binary<'a>,
    guidance: Binary<'a>,
) -> Result<Run<'a>, Failure> {
    let n = m.wheels.len();
    let passive = s.ticks == 0;
    let tracking = !guidance.is_empty();
    let environmental = m.gravity_gradient || m.drag || m.srp;
    if initial.len() != 7
        || momentum.len() != n
        || s.command.len() != n
        || n > control::MAX_WHEELS
        || s.outputs < 2
        || s.outputs > 1_000_001
        || s.ticks > 1_000_000
        || s.stride == 0
        || (tracking && (passive || guidance.len() != size_of::<ReferenceRow>() * (s.ticks + 1)))
        || (!passive && s.outputs != s.ticks.div_ceil(s.stride) + 1)
        || (environmental && (tape.len() < 176 || !tape.len().is_multiple_of(88)))
        || (!environmental && !tape.is_empty())
        || (passive && m.wheels.iter().any(|w| !w.cap.is_finite() || w.cap <= 0.))
        || s.duration_s <= 0.
        || s.step_s <= 0.
        || s.max_step_s <= 0.
        || s.max_steps > 10_000_000
    {
        return Err(Failure::InvalidInput);
    }
    let orbit = Orbit {
        tape: &tape,
        interval: s.tape_step_s,
    };
    let bytes = if s.diagnostics {
        s.outputs * (31 + 3 * n) * 8
    } else {
        0
    };
    if bytes > 512_000_000 {
        return Err(Failure::HistoryLimit);
    }
    let mut control = Control::new(momentum);
    let mut output = Output {
        profile: OwnedBinary::new(s.outputs * 64).ok_or(Failure::Allocation)?,
        history: OwnedBinary::new(bytes).ok_or(Failure::Allocation)?,
        count: 0,
        offset: 0,
        previous: None,
        initial_h: ZERO,
        summary: Summary::default(),
    };
    let mut y = [0.; 10];
    y[..7].copy_from_slice(&initial);
    let run = if !environmental && v(m.bias_nm) == ZERO {
        propagate::<false>
    } else {
        propagate::<true>
    };
    let stats = run(&m, &s, &orbit, &guidance, y, &mut control, &mut output)?;
    if output.count != s.outputs || output.offset != bytes {
        return Err(Failure::InvalidGrid);
    }
    let mut summary = output.summary;
    summary.integrator = stats;
    summary.wheels = control.limits;
    if summary.error_samples > 0 {
        summary.rms_error_deg = (summary.rms_error_deg / summary.error_samples as f64).sqrt()
    }
    Ok((
        output.profile.release(env),
        output.history.release(env),
        control.h,
        summary,
    ))
}

// Select the external torque model once for all stages of a propagation.
fn propagate<const EXTERNAL: bool>(
    m: &Model,
    s: &Settings,
    orbit: &Orbit,
    guidance: &[u8],
    mut y: State,
    control: &mut Control,
    output: &mut Output,
) -> Result<Stats, Failure> {
    let passive = s.ticks == 0;
    let tracking = !guidance.is_empty();
    let wheels;
    let config = if passive {
        control.passive(m);
        None
    } else {
        wheels = m.wheels.iter().map(Wheel::view).collect::<Vec<_>>();
        Some(control::configure(m, s, tracking, &wheels)?)
    };
    let mut stats = Stats::default();
    let mut defect = 0.;
    let mut last = 0.;
    let j = m.inertia();
    let inv = matrix(m.inverse);
    for i in 0..=s.ticks {
        let t = if !passive && i == s.ticks {
            s.duration_s
        } else {
            i as f64 * s.tick_s
        };
        let end = if passive || i + 1 >= s.ticks {
            s.duration_s
        } else {
            (i + 1) as f64 * s.tick_s
        };
        if let Some(cfg) = &config {
            let reference = tracking.then(|| Reference::from(read::<REFERENCE_WIDTH>(guidance, i)));
            let demand = match &reference {
                Some(r) => Demand::Track(r),
                None => Demand::OpenLoop(&s.command),
            };
            control.sample(
                cfg,
                Estimate {
                    attitude: q4(&y),
                    body_rate: vec3(&y[4..]),
                },
                demand,
                Interval {
                    elapsed_s: t - last,
                    hold_s: end - t,
                },
            )?;
            if tracking && t >= s.settle_s {
                let sum = &mut output.summary;
                sum.max_error_deg = sum.max_error_deg.max(control.angle);
                sum.rms_error_deg += control.angle.powi(2);
                sum.error_samples += 1;
            }
        }
        if i % s.stride == 0 || i == s.ticks {
            output.sample(m, s, orbit, control, t, (y, defect))?
        }
        if !passive && i == s.ticks {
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
                let rotation = unit(q).0;
                let torque = total(orbit.torques(m, time, rotation)?);
                (torque, rotate(rotation, torque))
            };
            let stored = sub(control.stored, mul(control.reaction, time - t));
            let dw = mv(
                inv,
                sub(
                    add(torque, control.reaction),
                    cross(w, add(mv(j, w), stored)),
                ),
            );
            let dq = product(q, [0., w[0], w[1], w[2]]);
            Ok([
                dq[0] * 0.5,
                dq[1] * 0.5,
                dq[2] * 0.5,
                dq[3] * 0.5,
                dw[0],
                dw[1],
                dw[2],
                impulse_rate[0],
                impulse_rate[1],
                impulse_rate[2],
            ])
        };
        (y, defect) = step::advance(s, &mut stats, t, end, y, rhs, |step| {
            while passive && output.count < s.outputs {
                let at = if output.count + 1 == s.outputs {
                    s.duration_s
                } else {
                    output.count as f64 * s.step_s
                };
                if at > step.end {
                    break;
                }

                output.sample(m, s, orbit, control, at, step.sample(at))?;
            }
            Ok(())
        })?;
        last = t;
    }
    Ok(stats)
}

rustler::init!("Elixir.Orbital.Attitude.Native");
