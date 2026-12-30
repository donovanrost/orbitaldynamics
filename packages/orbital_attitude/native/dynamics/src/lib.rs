mod agility;
mod envelope;
mod math;
mod pointing;
use math::*;
use orbital_attitude_simulation::{self as sim, Error, Mode, RowSource, TickError};
use rustler::{Binary, Env, OwnedBinary};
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
/// Unaligned native-endian guidance and forcing binaries. The NIF validates
/// whole-row lengths before construction. Only 10 and 11 word rows are used.
#[derive(Clone, Copy)]
struct PackedRows<'a, const N: usize>(&'a [u8]);

impl<const N: usize> RowSource<N> for PackedRows<'_, N> {
    fn len(&self) -> usize {
        self.0.len() / size_of::<[f64; N]>()
    }
    fn row(&self, index: usize) -> Option<[f64; N]> {
        let width = size_of::<[f64; N]>();
        let bytes = self.0.get(index.checked_mul(width)?..)?.get(..width)?;
        Some(std::array::from_fn(|i| {
            f64::from_ne_bytes(bytes[i * 8..i * 8 + 8].try_into().unwrap())
        }))
    }
}

type Matrix = (Triple, Triple, Triple);
fn matrix(m: Matrix) -> [[f64; 3]; 3] {
    [v(m.0).0, v(m.1).0, v(m.2).0]
}
#[derive(rustler::NifMap)]
#[rustler(decode)]
struct Model {
    j: Matrix,
    gravity_gradient: bool,
    drag: bool,
    srp: bool,
    bias_nm: Triple,
    mu_km3_s2: f64,
    radius_km: f64,
    plates: Vec<Plate>,
    wheels: Vec<Wheel>,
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

#[derive(rustler::NifMap)]
#[rustler(encode)]
struct Summary {
    integrator: Stats,
    wheels: Vec<Limits>,
    max_momentum_residual_nms: f64,
    max_error_deg: f64,
    rms_error_deg: f64,
    error_samples: usize,
}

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
#[derive(rustler::NifMap)]
#[rustler(encode)]
pub struct Limits {
    pub peak_momentum_nms: f64,
    pub margin_nms: f64,
    pub peak_torque_nm: f64,
    pub torque: (usize, f64),
    pub envelope: (usize, f64),
    pub momentum: (usize, f64),
}
#[derive(rustler::NifMap)]
#[rustler(decode)]
pub struct Plate {
    normal_b: Triple,
    cop_b_m: Triple,
    area_m2: f64,
    cd: f64,
    rho_spec: f64,
    rho_diff: f64,
}

#[derive(rustler::NifMap)]
#[rustler(encode)]
pub struct Stats {
    pub accepted: usize,
    pub rejected: usize,
    pub rhs: usize,
    pub max_norm_defect: f64,
}
impl Wheel {
    pub fn view(&self) -> sim::Wheel<'_> {
        sim::Wheel {
            axis_body: v(self.axis),
            capacity_nms: self.cap,
            rated_nm: self.rated,
            rotor_kg_m2: self.rotor,
            curve: &self.curve,
        }
    }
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

impl From<Error> for Failure {
    fn from(e: Error) -> Self {
        match e {
            Error::InvalidInput(_) | Error::Configuration(_) => Self::InvalidInput,
            Error::Control(t) => t.into(),
            Error::InvalidGrid | Error::Output => Self::InvalidGrid,
            Error::InvalidOrbit => Self::InvalidOrbit,
            Error::InvalidSolarGeometry => Self::InvalidSolarGeometry,
            Error::NumericalRange => Self::NumericalRange,
            Error::StepLimit => Self::StepLimit,
            Error::StepUnderflow => Self::StepUnderflow,
            Error::AmbiguousAttitudeInterval => Self::AmbiguousAttitudeInterval,
        }
    }
}

impl From<sim::Summary> for Summary {
    fn from(s: sim::Summary) -> Self {
        let i = s.integrator;
        Self {
            integrator: Stats {
                accepted: i.accepted,
                rejected: i.rejected,
                rhs: i.rhs,
                max_norm_defect: i.max_norm_defect,
            },
            wheels: s
                .wheels
                .into_iter()
                .map(|w| Limits {
                    peak_momentum_nms: w.peak_momentum_nms,
                    margin_nms: w.margin_nms,
                    peak_torque_nm: w.peak_torque_nm,
                    torque: w.torque,
                    envelope: w.envelope,
                    momentum: w.momentum,
                })
                .collect(),
            max_momentum_residual_nms: s.max_momentum_residual_nms,
            max_error_deg: s.max_error_deg,
            rms_error_deg: s.rms_error_deg,
            error_samples: s.error_samples,
        }
    }
}

struct Writer<'a>(&'a mut [u8]);
impl Writer<'_> {
    fn put(&mut self, values: &[f64]) -> Result<(), Error> {
        let row = self
            .0
            .split_off_mut(..values.len() * 8)
            .ok_or(Error::Output)?;
        for (chunk, x) in row.as_chunks_mut::<8>().0.iter_mut().zip(values) {
            *chunk = x.to_ne_bytes()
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
        || n > 64
        || s.outputs < 2
        || s.outputs > 1_000_001
        || s.ticks > 1_000_000
        || s.stride == 0
        || (tracking
            && (passive || guidance.len() != size_of::<sim::ReferenceRow>() * (s.ticks + 1)))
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

    let mut rows = [V::ZERO; 64];
    for (row, w) in rows.iter_mut().zip(&m.wheels) {
        *row = v(w.allocation);
    }
    let wheels = m.wheels.iter().map(Wheel::view).collect::<Vec<_>>();
    let plates = m
        .plates
        .iter()
        .map(|p| sim::Plate {
            normal_b: v(p.normal_b),
            cop_b_m: v(p.cop_b_m),
            area_m2: p.area_m2,
            cd: p.cd,
            rho_spec: p.rho_spec,
            rho_diff: p.rho_diff,
        })
        .collect::<Vec<_>>();
    let model = sim::Model {
        vehicle: sim::Vehicle {
            inertia_kg_m2: matrix(m.j),
            wheels: &wheels,
        },
        allocation: sim::Allocation {
            rows_body: &rows[..n],
        },
    };
    let environment = sim::Environment {
        inertia_kg_m2: model.vehicle.inertia_kg_m2,
        spin_rad_s: sim::WGS84_SPIN_RAD_S,
        solar_radius_km: sim::SOLAR_RADIUS_KM,
        flux_w_m2: sim::SOLAR_FLUX_W_M2,
        bias_nm: v(m.bias_nm),
        plates: &plates,
        gravity_gradient: m.gravity_gradient,
        drag: m.drag,
        srp: m.srp,
        mu_km3_s2: m.mu_km3_s2,
        radius_km: m.radius_km,
    };
    let mode = if passive {
        Mode::Passive
    } else if tracking {
        Mode::IdealTracking {
            tick_s: s.tick_s,
            gains: sim::Gains {
                omega_n: s.wn,
                zeta: s.zeta,
            },
            references: PackedRows::<10>(&guidance),
            settle_s: s.settle_s,
        }
    } else {
        Mode::OpenLoop {
            tick_s: s.tick_s,
            command_nm: &s.command,
        }
    };
    let run = sim::Run {
        epoch_s: s.epoch,
        duration_s: s.duration_s,
        step_s: s.step_s,
        diagnostics: s.diagnostics,
        mode,
        initial: sim::Initial {
            attitude: Q(initial[..4].try_into().unwrap()),
            body_rate_rad_s: V(initial[4..].try_into().unwrap()),
            wheel_momentum_nms: &momentum,
        },
        orbit: environmental.then_some(sim::Orbit {
            tape: PackedRows::<11>(&tape),
            step_s: s.tape_step_s,
        }),
        solver: sim::Solver {
            max_steps: s.max_steps,
            min_step_s: s.min_step_s,
            max_step_s: s.max_step_s,
            rtol: s.rtol,
            atol_q: s.atol_q,
            atol_rate: s.atol_rate,
            atol_impulse: s.atol_impulse,
        },
    };
    let plan = run.prepare(&model, &environment)?;
    if (plan.ticks(), plan.stride(), plan.outputs()) != (s.ticks, s.stride, s.outputs) {
        return Err(Failure::InvalidGrid);
    }
    // At most 1,000,001 rows and 64 wheels. Both products fit even on 32-bit hosts.
    let bytes = if s.diagnostics {
        plan.outputs() * (31 + 3 * n) * 8
    } else {
        0
    };
    if bytes > 512_000_000 {
        return Err(Failure::HistoryLimit);
    }
    let mut profile = OwnedBinary::new(plan.outputs() * 64).ok_or(Failure::Allocation)?;
    let mut history = OwnedBinary::new(bytes).ok_or(Failure::Allocation)?;
    let mut p = Writer(&mut profile);
    let mut h = Writer(&mut history);
    let outcome = plan.simulate(|node, diagnostics| {
        p.put(&[node.epoch_s])?;
        p.put(&node.attitude.0)?;
        p.put(&node.spatial_rate_deg_s.0)?;
        if let Some(d) = diagnostics {
            h.put(&d.body_rate_rad_s.0)?;
            h.put(d.wheel_momentum_nms)?;
            h.put(d.requested_wheel_nm)?;
            h.put(d.applied_wheel_nm)?;
            h.put(&d.command_nm.0)?;
            h.put(&d.reaction_nm.0)?;
            for torque in d.loads.components.ok_or(Error::NumericalRange)? {
                h.put(&torque.0)?
            }
            h.put(&[d.tracking_error_deg, d.rate_error_deg_s])?;
            h.put(&d.momentum_inertial_nms.0)?;
            h.put(&d.impulse_inertial_nms.0)?;
            h.put(&[d.locked_energy_j, d.norm_defect])?;
        }
        Ok(())
    })?;
    if !p.0.is_empty() || !h.0.is_empty() {
        return Err(Failure::InvalidGrid);
    }
    Ok((
        profile.release(env),
        history.release(env),
        outcome.wheel_momentum_nms,
        outcome.summary.into(),
    ))
}
rustler::init!("Elixir.Orbital.Attitude.Native");
mod slew;

#[test]
fn unaligned_native_rows() {
    fn check<const N: usize>() {
        let mut bytes = vec![0x42];
        for i in 0..2 * N {
            bytes.extend((-(i as f64)).to_ne_bytes());
        }
        let rows = PackedRows::<N>(&bytes[1..]);
        assert_eq!(rows.len(), 2);
        for i in 0..2 {
            assert_eq!(
                rows.row(i).unwrap().map(f64::to_bits),
                std::array::from_fn(|j| (-((i * N + j) as f64)).to_bits())
            );
        }
        assert_eq!(rows.row(2), None);
        assert_eq!(rows.row(usize::MAX), None);
        assert_eq!(PackedRows::<N>(&bytes[1..bytes.len() - 1]).row(1), None);
    }
    check::<10>();
    check::<11>();
}
