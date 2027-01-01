use orbital_foundation_rotation::{Quaternion, RadPerSec, RadPerSec2, Reference, Vector3};
#[path = "contract/config.rs"]
mod config;
#[path = "contract/fixtures.rs"]
mod fixtures;
use orbital_attitude_control::*;

pub const LIMIT: Capacity = Capacity {
    wheels: 4,
    curve_points: 3,
};
pub const X: Vector3 = Vector3([1., 0., 0.]);
pub const Y: Vector3 = Vector3([0., 1., 0.]);
pub const Z: Vector3 = Vector3([0., 0., 1.]);
pub const BAD: [f64; 3] = [f64::NAN, f64::INFINITY, f64::NEG_INFINITY];

pub fn wheel(axis: Vector3) -> Wheel<'static> {
    Wheel {
        axis_body: axis,
        capacity_nms: 0.2,
        rated_nm: 0.04,
        rotor_kg_m2: 0.,
        curve: &[],
    }
}
pub fn spec<'a>(wheels: &'a [Wheel<'a>], rows_body: &'a [Vector3]) -> Spec<'a> {
    Spec {
        vehicle: Vehicle {
            wheels,
            inertia_kg_m2: [[2., 0., 0.], [0., 3., 0.], [0., 0., 4.]],
        },
        allocation: Allocation { rows_body },
        period_s: 1.,
        gains: (wheels.len() >= 3).then_some(Gains {
            omega_n: 0.2,
            zeta: 1.,
        }),
    }
}

const REST: Estimate = Estimate {
    attitude: Quaternion([1., 0., 0., 0.]),
    body_rate: Vector3::ZERO,
};
const REFERENCE: Reference = Reference {
    attitude: REST.attitude,
    rate_inertial_rad_s: RadPerSec::ZERO,
    acceleration_inertial_rad_s2: RadPerSec2::ZERO,
};
const FULL: Interval = Interval {
    elapsed_s: 0.,
    hold_s: 1.,
};

#[derive(Clone, Copy)]
struct Input<'a> {
    estimate: Estimate,
    demand: Demand<'a>,
    feedback: &'a [f64],
    interval: Interval,
    lengths: [usize; 4],
    tracking: bool,
}

const VALID: Input = Input {
    estimate: REST,
    demand: Demand::Track(&REFERENCE),
    feedback: &[-0.2, 0., 0.2],
    interval: FULL,
    lengths: [3; 4],
    tracking: true,
};

#[derive(Clone, Copy)]
struct Storage<const N: usize> {
    command: Vector3,
    reaction: Vector3,
    requested: [f64; N],
    limited: [f64; N],
    clips: [Clips; N],
    trace: [Option<Envelope>; N],
}
impl<const N: usize> Storage<N> {
    fn seeded() -> Self {
        Self {
            command: Vector3([-0., 2., 3.]),
            reaction: Vector3([4., -0., 6.]),
            requested: [-0.; N],
            limited: [0.04; N],
            clips: [Clips {
                envelope: true,
                ..Clips::default()
            }; N],
            trace: [Some(Envelope {
                reach_rad_s: 100.,
                bound_nm: -0.,
            }); N],
        }
    }
    fn held(&mut self) -> Held<'_> {
        Held {
            command_nm: &mut self.command,
            predicted_reaction_nm: &mut self.reaction,
            requested_nm: &mut self.requested,
            limited_nm: &mut self.limited,
            clips: &mut self.clips,
            trace: Some(&mut self.trace),
        }
    }
    fn bits(self) -> impl std::fmt::Debug + PartialEq {
        (
            self.command.0.map(f64::to_bits),
            self.reaction.0.map(f64::to_bits),
            self.requested.map(f64::to_bits),
            self.limited.map(f64::to_bits),
            self.clips,
            self.trace
                .map(|e| e.map(|v| (v.reach_rad_s.to_bits(), v.bound_nm.to_bits()))),
        )
    }
}

fn sample(input: Input<'_>) -> Result<Status, TickError> {
    let wheels = [X, Y, Z].map(wheel);
    let mut s = spec(&wheels, &[X, Y, Z]);
    if !input.tracking {
        s.gains = None;
    }
    let config = Config::new(s, LIMIT).unwrap();
    let mut out = Storage::<4>::seeded();
    let before = out.bits();
    let [r, l, c, t] = input.lengths;
    let mut held = out.held();
    held.requested_nm = &mut held.requested_nm[..r];
    held.limited_nm = &mut held.limited_nm[..l];
    held.clips = &mut held.clips[..c];
    held.trace = held.trace.map(|trace| &mut trace[..t]);
    let result = prepare(
        &config,
        &input.estimate,
        input.demand,
        input.feedback,
        input.interval,
        held,
    )
    .map(|p| {
        let status = p.status();
        assert_eq!(
            p.into_command_storage().is_none(),
            status == Status::Terminal
        );
        status
    });
    assert_eq!(out.bits(), before);
    result
}

#[test]
fn lengths_and_mode_are_checked_before_writes() {
    use TickError as E;
    for n in [2, 4] {
        for (i, error) in [
            E::RequestedLength,
            E::LimitedLength,
            E::ClipsLength,
            E::TraceLength,
        ]
        .into_iter()
        .enumerate()
        {
            let mut input = VALID;
            input.lengths[i] = n;
            assert_eq!(sample(input), Err(error));
        }
        let v = &[0.; 4][..n];
        assert_eq!(
            sample(Input {
                feedback: v,
                ..VALID
            }),
            Err(E::FeedbackLength)
        );
        assert_eq!(
            sample(Input {
                demand: Demand::OpenLoop(v),
                ..VALID
            }),
            Err(E::DemandLength)
        );
    }
    assert_eq!(
        sample(Input {
            tracking: false,
            ..VALID
        }),
        Err(E::TrackingUnsupported)
    );
}

#[test]
fn timing_boundaries_and_observe_only() {
    let at = |elapsed_s, hold_s| {
        sample(Input {
            interval: Interval { elapsed_s, hold_s },
            ..VALID
        })
    };
    for x in BAD.into_iter().chain([-f64::from_bits(1)]) {
        assert_eq!(at(x, 1.), Err(TickError::Elapsed));
        assert_eq!(at(0., x), Err(TickError::Hold));
    }
    for h in [-0., 0.] {
        assert_eq!(at(1., h), Ok(Status::Terminal));
    }
    let max = 1. + 4e6 * f64::EPSILON;
    for hold_s in [f64::from_bits(1), 1., max] {
        assert_eq!(at(2., hold_s), Ok(Status::Commanded { hold_s }));
    }
    assert_eq!(at(0., max.next_up()), Err(TickError::Hold));
}

#[test]
fn invalid_samples_leave_every_bit_untouched() {
    use TickError as E;
    for x in BAD {
        let mut estimate = REST;
        estimate.body_rate.0[2] = x;
        assert_eq!(sample(Input { estimate, ..VALID }), Err(E::BodyRate));
        let mut r = REFERENCE;
        r.rate_inertial_rad_s = RadPerSec::new(Vector3([0., 0., x]));
        let track = |r: &Reference| {
            sample(Input {
                demand: Demand::Track(r),
                ..VALID
            })
        };
        assert_eq!(track(&r), Err(E::ReferenceRate));
        r = REFERENCE;
        r.acceleration_inertial_rad_s2 = RadPerSec2::new(Vector3([0., 0., x]));
        assert_eq!(track(&r), Err(E::ReferenceAcceleration));
        assert_eq!(
            sample(Input {
                feedback: &[0., 0., x],
                ..VALID
            }),
            Err(E::Feedback(2))
        );
        assert_eq!(
            sample(Input {
                demand: Demand::OpenLoop(&[0., 0., x]),
                ..VALID
            }),
            Err(E::Demand(2))
        );
    }
    for x in BAD.into_iter().chain([0., 1. + 1.1e-12, 1. - 1.1e-12]) {
        let attitude = [x, 0., 0., 0.];
        assert_eq!(
            sample(Input {
                estimate: Estimate {
                    attitude: Quaternion(attitude),
                    ..REST
                },
                ..VALID
            }),
            Err(E::EstimateAttitude)
        );
        assert_eq!(
            sample(Input {
                demand: Demand::Track(&Reference {
                    attitude: Quaternion(attitude),
                    ..REFERENCE
                }),
                ..VALID
            }),
            Err(E::ReferenceAttitude)
        );
    }
    for sign in [-1., 1.] {
        sample(Input {
            estimate: Estimate {
                attitude: Quaternion([sign * (1. + 0.9e-12), 0., 0., 0.]),
                ..REST
            },
            ..VALID
        })
        .unwrap();
        assert_eq!(
            sample(Input {
                feedback: &[0., 0., sign * 0.2_f64.next_up()],
                ..VALID
            }),
            Err(E::OverCapacity(2))
        );
    }
}

#[test]
fn a_wheelless_model_is_passive_only() {
    let cfg = Config::new(spec(&[], &[]), LIMIT).unwrap();
    let mut out = Storage::<0>::seeded();
    let before = out.bits();
    assert_eq!(
        prepare(&cfg, &REST, Demand::OpenLoop(&[]), &[], FULL, out.held()).unwrap_err(),
        TickError::DemandLength
    );
    assert_eq!(out.bits(), before);
}

#[path = "contract/evaluation.rs"]
mod evaluation;

#[path = "support/rotations.rs"]
mod rotations;

#[test]
fn exact_rotations_and_tracking_signs() {
    use rotations::*;
    algebra(
        |a, b| Quaternion(a).product(Quaternion(b)).0,
        |q| Quaternion(q).normalize_with(f64::sqrt).0 .0,
    );
    let wheels = [X, Y, Z].map(wheel);
    let cfg = Config::new(spec(&wheels, &[X, Y, Z]), LIMIT).unwrap();
    for a in group() {
        for b in group() {
            let estimate = Estimate {
                attitude: Quaternion(real(a)),
                ..REST
            };
            let reference = Reference {
                attitude: Quaternion(real(b)),
                rate_inertial_rad_s: RadPerSec::new(Vector3([1., 2., 3.])),
                ..REFERENCE
            };
            let mut storage = Storage::<3>::seeded();
            let e = prepare(
                &cfg,
                &estimate,
                Demand::Track(&reference),
                VALID.feedback,
                FULL,
                storage.held(),
            )
            .unwrap()
            .evaluate(&mut [Staged::default(); 3])
            .unwrap()
            .tracking
            .unwrap();
            let d = signed_product(a, b, true);
            let negative = d.into_iter().find(|x| *x != 0.).unwrap() < 0.;
            let [w, x, y, z] = d;
            let sign = if negative { -1. } else { 1. };
            assert_eq!((e.negated, e.half_turn), (negative, w == 0.));
            assert_eq!(
                e.vector.0.map(f64::to_bits),
                [x, y, z].map(|v| (sign * v).to_bits()),
                "{a:?} {b:?}"
            );
            assert_eq!(e.abs_scalar.to_bits(), w.abs().to_bits());
            assert_eq!(e.delta_rate, Vector3(image(inverse(a)).map(|x| -x)));
        }
    }
}

#[test]
fn attitude_and_axis_boundaries() {
    let check = |q, valid| {
        let reference = Reference {
            attitude: q,
            ..REFERENCE
        };
        for (input, error) in [
            (
                Input {
                    estimate: Estimate {
                        attitude: q,
                        ..REST
                    },
                    ..VALID
                },
                TickError::EstimateAttitude,
            ),
            (
                Input {
                    demand: Demand::Track(&reference),
                    ..VALID
                },
                TickError::ReferenceAttitude,
            ),
        ] {
            let result = sample(input);
            if valid {
                assert!(result.is_ok());
            } else {
                assert_eq!(result, Err(error));
            }
        }
    };
    for step in [f64::next_down, f64::next_up] {
        let mut x = 1.;
        while (step(x) * step(x) - 1.).abs() <= 2e-12 {
            x = step(x);
        }
        for (s, valid) in [(x, true), (step(x), false)] {
            check(Quaternion([s, -0., 0., 0.]), valid);
            let wheels = [wheel(Vector3([s, 0., 0.]))];
            let cfg = Config::new(spec(&wheels, &[Vector3::ZERO]), LIMIT);
            if valid {
                assert_eq!(cfg.unwrap().spec().vehicle.wheels[0].axis_body.0[0], s);
            } else {
                assert!(matches!(cfg, Err(ConfigError::Axis(0))));
            }
        }
    }
    for i in 0..4 {
        for x in [0., 1e-200, f64::from_bits(1), 2., f64::MAX]
            .into_iter()
            .chain(BAD)
        {
            let mut q = [0.; 4];
            q[i] = x;
            check(Quaternion(q), false);
        }
    }
}

#[test]
fn physical_requests_preserve_open_loop_errors_and_held_bits() {
    let wheels = [X, Y, Z].map(wheel);
    let cfg = Config::new(spec(&wheels, &[X, Y, Z]), LIMIT).unwrap();
    for hold_s in [1., 1e-12, 0., -1.] {
        for (q, rate) in [
            (REST.attitude, X),
            (Quaternion([0.; 4]), Vector3(BAD)),
            (REST.attitude, Vector3(BAD)),
        ] {
            for h in [&[0.2, -0.1, 0.][..], &[0., 0.], &BAD, &[0.3; 3]] {
                for request in [&[1., -0., -1.][..], &[1.], &BAD] {
                    let interval = Interval {
                        elapsed_s: 0.,
                        hold_s,
                    };
                    let mut expected = Storage::<3>::seeded();
                    let mut actual = expected;
                    let mut stage = [Staged::default(); 3];
                    let estimate = Estimate {
                        attitude: q,
                        body_rate: rate,
                    };
                    let reference = prepare(
                        &cfg,
                        &estimate,
                        Demand::OpenLoop(request),
                        h,
                        interval,
                        expected.held(),
                    )
                    .and_then(|p| p.evaluate(&mut stage));
                    let physical = preflight(&cfg, h, interval, actual.held()).and_then(|p| {
                        validate_motion(&q, &rate)?;
                        p.apply(request, &mut stage)
                    });
                    let bits = |o: Observation| {
                        (
                            o.status,
                            o.stored_nms.0.map(f64::to_bits),
                            o.tracking.is_none(),
                        )
                    };
                    assert_eq!(reference.map(bits), physical.map(bits));
                    assert_eq!(expected.bits(), actual.bits());
                }
            }
        }
    }
}
