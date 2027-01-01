use orbital_attitude_control::{
    estimator::{Event, Message, Output, Packet},
    Estimate,
};
use orbital_attitude_simulation::*;
use orbital_foundation_rotation::{Quaternion as Q, Vector3 as V};
const SECOND: u64 = 1_000_000_000;
const MODEL: Model = Model {
    vehicle: Vehicle {
        inertia_kg_m2: [[2., 0., 0.], [0., 3., 0.], [0., 0., 4.]],
        wheels: &[Wheel {
            axis_body: V([1., 0., 0.]),
            rated_nm: 0.2,
            capacity_nms: 1.,
            rotor_kg_m2: 0.,
            curve: &[],
        }],
    },
    allocation: Allocation {
        rows_body: &[V::ZERO],
    },
};
fn run() -> Run<'static> {
    Run {
        epoch_s: 0.,
        duration_s: 2.25,
        step_s: 1.,
        initial: Initial {
            attitude: Q([1., 0., 0., 0.]),
            body_rate_rad_s: V::ZERO,
            wheel_momentum_nms: &[0.95],
        },
        mode: Mode::Measured {
            tick_ns: SECOND,
            wheel_max_age_ns: SECOND,
            references: None,
            settle_s: 0.,
        },
        solver: Solver::default(),
        diagnostics: true,
        orbit: None,
    }
}
fn message<T>(now: u64, value: T) -> Message<T> {
    Message {
        value,
        valid: true,
        sample: now,
        arrival: now,
    }
}
struct Tach<'a>(&'a mut Vec<u64>);
impl Sensors for Tach<'_> {
    fn midpoint(&mut self, t: u64, _: V) -> Result<(), Error> {
        self.0.push(t);
        Ok(())
    }
    fn endpoint(&mut self, t: u64, _: SensorSample<'_>) -> Result<Measurements<'_>, Error> {
        self.0.push(t);
        Ok(Measurements {
            mid: None,
            end: None,
            tracker: None,
            wheels: Some(message(t, &[0.1])),
        })
    }
}
struct Fixed;
impl Estimator for Fixed {
    fn estimate(&mut self, p: Packet) -> Output {
        Output {
            message: message(
                p.now,
                Estimate {
                    attitude: Q([1., 0., 0., 0.]),
                    body_rate: V::ZERO,
                },
            ),
            event: Event::Accepted,
            nis: None,
            bound_udeg: 0,
        }
    }
}
struct Request(f64, Decision);
impl Controller for Request {
    fn tick(&mut self, t: Tick<'_>, u: &mut [f64]) -> Result<Decision, Error> {
        if t.hold_ns == 0 {
            return Ok(Decision::Terminal);
        }
        u.fill(self.0);
        Ok(self.1)
    }
}

#[test]
fn biased_tach_cannot_override_physical_capacity() {
    let plan = run().prepare(&MODEL, &NoLoad).unwrap();
    let mut times = vec![];
    let mut nodes = vec![];
    let result = plan
        .simulate_measured(
            Tach(&mut times),
            Fixed,
            Request(0.3, Decision::Active),
            |sample| {
                let d = sample.diagnostics.unwrap();
                let t = sample.node.epoch_s;
                let h = 1. - 0.95;
                let angle = -h / 2. * (t - 0.5).max(0.);
                assert!((sample.node.attitude.0[1] - (angle / 2.).sin()).abs() < 1e-11);
                assert!((d.body_rate_rad_s.0[0] + h / 2. * t.min(1.)).abs() < 1e-13);
                assert_eq!(d.wheel_momentum_nms, if t == 0. { &[0.95] } else { &[1.] });
                assert_eq!(d.applied_wheel_nm, &[if t == 0. { h } else { 0. }]);
                assert_eq!(d.requested_wheel_nm, &[0.3]);
                assert!(sample.clips[0].rating && sample.clips[0].momentum);
                nodes.push(sample.decision);
                Ok(())
            },
        )
        .unwrap();
    assert_eq!(
        nodes,
        [
            Decision::Active,
            Decision::Active,
            Decision::Active,
            Decision::Terminal
        ]
    );
    assert_eq!(result.summary.wheels[0].momentum, (3, 2.25));
    assert_eq!(
        times,
        [
            0,
            500_000_000,
            SECOND,
            1_500_000_000,
            2 * SECOND,
            2_125_000_000,
            2_250_000_000
        ]
    );
}

#[test]
fn rejected_steps_do_not_draw_and_output_stride_is_independent() {
    let mut case = run();
    case.initial.body_rate_rad_s = V([0.3, 0.1, 0.2]);
    case.solver.rtol = 1e-13;
    case.solver.atol_q = 1e-15;
    case.solver.atol_rate = 1e-15;
    let mut previous = None;
    for diag in [true, false] {
        case.diagnostics = diag;
        case.step_s = if diag { 1. } else { 2. };
        let mut times = vec![];
        let result = case
            .prepare(&MODEL, &NoLoad)
            .unwrap()
            .simulate_measured(
                Tach(&mut times),
                Fixed,
                Request(0., Decision::Suppressed),
                |node| {
                    assert_eq!(node.diagnostics.is_some(), diag);
                    Ok(())
                },
            )
            .unwrap();
        let stats = result.summary.integrator;
        assert!(stats.rejected > 0);
        assert_eq!(times.len(), 7);
        let trace = (
            times,
            result.attitude.0.map(f64::to_bits),
            stats.accepted,
            stats.rejected,
            stats.rhs,
        );
        if let Some(old) = previous.replace(trace.clone()) {
            assert_eq!(old, trace)
        }
    }
}

#[test]
fn admission_and_publication_are_fail_closed() {
    for (duration_s, step_s) in [
        (1.000000001, 1.),
        (1., 1.5),
        (1., 1.0000000001),
        (2.0000000001, 1.),
        (1e7, 1.),
    ] {
        assert!(Run {
            duration_s,
            step_s,
            ..run()
        }
        .prepare(&MODEL, &NoLoad)
        .is_err());
    }
    let plan = run().prepare(&MODEL, &NoLoad).unwrap();
    assert!(plan.simulate(|_, _| panic!()).is_err());
    let mut calls = vec![];
    let passive = Run {
        mode: Mode::Passive,
        ..run()
    }
    .prepare(&MODEL, &NoLoad)
    .unwrap();
    assert!(passive
        .simulate_measured(
            Tach(&mut calls),
            Fixed,
            Request(0., Decision::Active),
            |_| panic!()
        )
        .is_err());
    assert!(calls.is_empty());
    for request in [
        Request(f64::NAN, Decision::Active),
        Request(1., Decision::Suppressed),
        Request(0., Decision::Terminal),
    ] {
        assert!(plan
            .simulate_measured(Tach(&mut calls), Fixed, request, |_| panic!())
            .is_err());
    }
    let mut pending = vec![];
    let mut committed = vec![];
    let result = plan.simulate_measured(
        Tach(&mut calls),
        Fixed,
        Request(0., Decision::Active),
        |sample| {
            pending.push(sample.node);
            if sample.decision == Decision::Terminal {
                Err(Error::Output)
            } else {
                Ok(())
            }
        },
    );
    if result.is_ok() {
        committed.append(&mut pending)
    }
    assert_eq!(result.unwrap_err(), Error::Output);
    assert_eq!(pending.len(), 4);
    assert!(committed.is_empty());
}

#[test]
fn odd_nanosecond_hold_rounds_midpoint_down() {
    let case = Run {
        duration_s: 5e-9,
        ..run()
    };
    let mut times = vec![];
    case.prepare(&MODEL, &NoLoad)
        .unwrap()
        .simulate_measured(
            Tach(&mut times),
            Fixed,
            Request(0., Decision::Active),
            |_| Ok(()),
        )
        .unwrap();
    assert_eq!(times, [0, 2, 5]);
}

#[test]
fn biased_telemetry_changes_prediction_only() {
    use orbital_attitude_control::{self as portable, Capacity, Config, Held, Spec, Staged};
    struct Biased {
        bias: f64,
        tach: [f64; 1],
    }
    impl Sensors for Biased {
        fn midpoint(&mut self, _: u64, _: V) -> Result<(), Error> {
            Ok(())
        }
        fn endpoint(&mut self, t: u64, truth: SensorSample<'_>) -> Result<Measurements<'_>, Error> {
            self.tach[0] = truth.wheel_momentum_nms[0] - self.bias;
            Ok(Measurements {
                mid: None,
                end: Some(message(t, truth.body_rate_rad_s + V([self.bias, 0., 0.]))),
                tracker: None,
                wheels: Some(message(t, &self.tach)),
            })
        }
    }
    struct Gyro;
    impl Estimator for Gyro {
        fn estimate(&mut self, packet: Packet) -> Output {
            let mut out = Fixed.estimate(packet);
            out.message.value.body_rate = packet.end.unwrap().value;
            out
        }
    }
    struct Predict<'a>(&'a Config<'a>, &'a mut Vec<u64>);
    impl Controller for Predict<'_> {
        fn tick(&mut self, t: Tick<'_>, u: &mut [f64]) -> Result<Decision, Error> {
            if t.hold_ns == 0 {
                return Ok(Decision::Terminal);
            }
            u.fill(0.3);
            let mut reaction = V::ZERO;
            let held = Held {
                command_nm: &mut V([0.; 3]),
                predicted_reaction_nm: &mut reaction,
                requested_nm: &mut [0.],
                limited_nm: &mut [0.],
                clips: &mut [portable::Clips::default()],
                trace: None,
            };
            portable::prepare(
                self.0,
                &t.estimate.value,
                portable::Demand::OpenLoop(u),
                t.wheels.unwrap().value,
                portable::Interval {
                    elapsed_s: t.elapsed_ns as f64 / 1e9,
                    hold_s: t.hold_ns as f64 / 1e9,
                },
                held,
            )?
            .evaluate(&mut [Staged::default()])?;
            self.1.push(reaction.0[0].to_bits());
            Ok(Decision::Active)
        }
    }
    let cfg = Config::new(
        Spec {
            vehicle: MODEL.vehicle,
            allocation: MODEL.allocation,
            period_s: 1.,
            gains: None,
        },
        Capacity {
            wheels: 1,
            curve_points: 0,
        },
    )
    .unwrap();
    let trial = |bias| {
        let mut trace = vec![];
        let mut predicted = vec![];
        let outcome = run()
            .prepare(&MODEL, &NoLoad)
            .unwrap()
            .simulate_measured(
                Biased { bias, tach: [0.] },
                Gyro,
                Predict(&cfg, &mut predicted),
                |s| {
                    let d = s.diagnostics.unwrap();
                    trace.push((
                        s.node.attitude.0.map(f64::to_bits),
                        d.body_rate_rad_s.0.map(f64::to_bits),
                        d.wheel_momentum_nms[0].to_bits(),
                        d.applied_wheel_nm[0].to_bits(),
                        d.reaction_nm.0.map(f64::to_bits),
                    ));
                    Ok(())
                },
            )
            .unwrap();
        (trace, format!("{outcome:?}"), predicted)
    };
    let a = trial(0.);
    let b = trial(0.001);
    assert_eq!(a.0, b.0);
    assert_eq!(a.1, b.1);
    assert_ne!(a.2, b.2);
}

#[test]
fn invalid_estimate_cannot_command_even_when_the_controller_ignores_the_gate() {
    struct Fault;
    impl Estimator for Fault {
        fn estimate(&mut self, p: Packet) -> Output {
            let mut o = Fixed.estimate(p);
            o.message.value.body_rate = V([f64::NAN; 3]);
            o
        }
    }
    assert!(run()
        .prepare(&MODEL, &NoLoad)
        .unwrap()
        .simulate_measured(
            Tach(&mut vec![]),
            Fault,
            Request(0.1, Decision::Active),
            |_| panic!()
        )
        .is_err());
}

#[test]
fn evaluator_scores_hidden_motion_even_between_output_nodes() {
    let target = [[1., 0., 0., 0., 0., 0., 0., 0., 0., 0.]; 4];
    let mut arc = run();
    arc.step_s = 2.;
    arc.initial.body_rate_rad_s = V([0.1, 0., 0.]);
    arc.mode = Mode::Measured {
        tick_ns: SECOND,
        wheel_max_age_ns: 0,
        references: Some(&target),
        settle_s: 1.,
    };
    let result = arc
        .prepare(&MODEL, &NoLoad)
        .unwrap()
        .simulate_measured(
            Tach(&mut vec![]),
            Fixed,
            Request(0., Decision::Suppressed),
            |sample| {
                let d = sample.diagnostics.unwrap();
                let angle = (0.1 * sample.node.epoch_s).to_degrees();
                assert!((d.tracking_error_deg - angle).abs() < 1e-8);
                assert!((d.rate_error_deg_s - 0.1_f64.to_degrees()).abs() < 1e-12);
                Ok(())
            },
        )
        .unwrap();
    assert_eq!(result.summary.error_samples, 3);
    assert!((result.summary.max_error_deg - 0.225_f64.to_degrees()).abs() < 1e-8);
}
