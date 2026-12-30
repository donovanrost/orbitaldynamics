use super::*;
use orbital_foundation_rotation::{Quaternion, RadPerSec, RadPerSec2, Vector3};

fn check<const N: usize>(
    wheels: [Wheel<'_>; N],
    rows: [Vector3; N],
    estimate: Estimate,
    demand: Demand<'_>,
    h: [f64; N],
    dt: f64,
    expected: TickError,
) {
    let cfg = Config::new(
        spec(&wheels, &rows),
        Capacity {
            wheels: N,
            curve_points: 3,
        },
    )
    .unwrap();
    for trace in [true, false] {
        let mut out = Storage::<N>::seeded();
        out.requested = std::array::from_fn(|i| f64::from_bits(0x7ff8_0000_0000_0000 + i as u64));
        out.limited = std::array::from_fn(|i| -(i as f64));
        let before = out.bits();
        let mut held = out.held();
        if !trace {
            held.trace = None
        }
        let p = prepare(
            &cfg,
            &estimate,
            demand,
            &h,
            Interval { hold_s: dt, ..FULL },
            held,
        )
        .unwrap();
        let mut stage = [Staged::default(); N];
        let len = if expected == TickError::StageLength {
            N - 1
        } else {
            N
        };
        assert_eq!(p.evaluate(&mut stage[..len]).unwrap_err(), expected);
        assert_eq!(out.bits(), before);
    }
}

#[test]
fn arithmetic_failures_preserve_the_entire_hold() {
    use super::Demand;
    use TickError::*;
    let m = f64::MAX;
    let xyz = [X, Y, Z].map(wheel);
    let track = Demand::Track(&REFERENCE);
    check(xyz, [X, Y, Z], REST, track, [0.; 3], 1., StageLength);
    let spin = Estimate {
        body_rate: Vector3([1e200, 1e200, 0.]),
        ..REST
    };
    check(xyz, [X, Y, Z], spin, track, [0.; 3], 1., Command);
    check(
        xyz,
        [X, Y, Z],
        Estimate {
            body_rate: Vector3([m, 0., 0.]),
            ..REST
        },
        Demand::Track(&Reference {
            rate_inertial_rad_s: RadPerSec::new(Vector3([-m, 0., 0.])),
            ..REFERENCE
        }),
        [0.; 3],
        0.,
        TrackingRate,
    );
    let mut pair = [Wheel {
        capacity_nms: m,
        ..wheel(X)
    }; 2];
    check(
        pair,
        [Vector3::ZERO; 2],
        REST,
        Demand::OpenLoop(&[m, m]),
        [0.; 2],
        1.,
        OpenLoopCommand,
    );
    check(
        pair,
        [Vector3::ZERO; 2],
        REST,
        Demand::OpenLoop(&[0.; 2]),
        [m, m],
        0.,
        StoredMomentum,
    );
    check(
        pair,
        [Vector3::ZERO; 2],
        REST,
        Demand::OpenLoop(&[0.; 2]),
        [0., m],
        1.,
        MomentumRange(1),
    );
    pair[1].capacity_nms = 1.;
    pair[1].rotor_kg_m2 = 1. / m;
    pair[1].curve = &[(0., 1.), (f64::MAX, 0.)];
    check(
        pair,
        [Vector3::ZERO; 2],
        REST,
        Demand::OpenLoop(&[0., 1.]),
        [0., 1.],
        1.,
        EnvelopeSpeed(1),
    );

    // The skew basis maps a finite Y torque to an overflowing request.
    let mut skew = xyz;
    skew[1].axis_body = Vector3([0.8, 0.6, 0.]);

    let r = Reference {
        acceleration_inertial_rad_s2: RadPerSec2::new(Vector3([0., m * 0.3, 0.])),
        ..REFERENCE
    };
    check(
        skew,
        [Vector3([1., -4. / 3., 0.]), Vector3([0., 5. / 3., 0.]), Z],
        REST,
        Demand::Track(&r),
        [0.; 3],
        1.,
        Request(0),
    );

    // Opposite middle request cancels in command but clips in reaction.
    let mut five = [X, X, X, Y, Z].map(wheel);
    for w in &mut five[..3] {
        w.capacity_nms = m;
        w.rated_nm = m;
    }
    five[1].rated_nm = 1.;
    check(
        five,
        [X.scale(1. / 3.), X.scale(1. / 3.), X.scale(1. / 3.), Y, Z],
        REST,
        Demand::OpenLoop(&[m, -m, m, 0., 0.]),
        [0.; 5],
        1.,
        Reaction,
    );

    let cfg = Config::new(spec(&xyz, &[X, Y, Z]), LIMIT).unwrap();
    let mut out = Storage::<3>::seeded();
    let before = out.bits();
    let obs = prepare(
        &cfg,
        &spin,
        track,
        &[0.; 3],
        Interval {
            hold_s: -0.,
            ..FULL
        },
        out.held(),
    )
    .unwrap()
    .evaluate(&mut [Staged::default(); 3])
    .unwrap();
    assert_eq!(obs.status, Status::Terminal);
    assert_eq!(obs.tracking.unwrap().delta_rate, spin.body_rate);
    assert_eq!(out.bits(), before);
}

fn open(w: Wheel<'_>, h: f64, u: f64, dt: f64) -> Storage<1> {
    let wheels = [w];
    let cfg = Config::new(
        Spec {
            period_s: 2.,
            ..spec(&wheels, &[Vector3::ZERO])
        },
        LIMIT,
    )
    .unwrap();
    let mut out = Storage::seeded();
    prepare(
        &cfg,
        &REST,
        Demand::OpenLoop(&[u]),
        &[h],
        Interval { hold_s: dt, ..FULL },
        out.held(),
    )
    .unwrap()
    .evaluate(&mut [Staged::default()])
    .unwrap();
    out
}

#[test]
fn reach_clipping_order_braking_and_extreme_holds() {
    let w = Wheel {
        rotor_kg_m2: 0.001,
        curve: &[(0., 0.04), (100., 0.04), (200., 0.02)],
        ..wheel(X)
    };
    let example = open(w, 0.14, 0.03, 1.);
    let trace = example.trace[0].unwrap();
    assert_eq!(trace.reach_rad_s, 170.);
    assert!((example.limited[0] - 0.026).abs() < 1e-16);
    for sign in [-1., 1.] {
        let all = open(w, sign * 0.19, sign * 0.1, 1.);
        assert_eq!(
            all.clips[0],
            Clips {
                rating: true,
                envelope: true,
                momentum: true
            }
        );
        assert!((all.limited[0] - sign * 0.01).abs() < 1e-16);
        assert_eq!(all.trace[0].unwrap().reach_rad_s, 200.);
        let brake = open(w, -sign * 0.05, sign * 0.04, 1.);
        assert!(brake.trace[0].is_none());
        let weak = Wheel {
            curve: &[(0., 0.03), (200., 0.01)],
            ..w
        };
        let cross = open(weak, -sign * 0.02, sign * 0.04, 1.);
        assert!(cross.clips[0].envelope);
        assert!((cross.limited[0] - sign * 0.028).abs() < 1e-16);
        let zero = open(w, 0.1, sign * 0., 1.);
        assert_eq!(zero.trace[0].is_some(), sign > 0.);
        assert_eq!(zero.limited[0].to_bits(), (sign * 0.).to_bits());
    }
    let tiny = open(w, 0., 0.04, f64::from_bits(1));
    assert_eq!(tiny.limited, [0.04]);
    let big = Wheel {
        rated_nm: f64::MAX,
        ..w
    };
    let overflow = open(big, -0.1, f64::MAX, 2.);
    assert_eq!(overflow.trace[0].unwrap().reach_rad_s, 200.);
    assert_eq!(overflow.limited, [0.02]);
}

#[test]
fn half_turn_and_moving_reference() {
    let wheels = [X, Y, Z].map(wheel);
    let cfg = Config::new(spec(&wheels, &[X, Y, Z]), LIMIT).unwrap();
    let mut out = Storage::<3>::seeded();
    for axis in [X, Y, Z] {
        for sign in [-1., 1.] {
            let [x, y, z] = axis.0.map(|a| sign * a);
            let r = Reference {
                attitude: Quaternion([sign * 0., x, y, z]),
                ..REFERENCE
            };
            let obs = prepare(&cfg, &REST, Demand::Track(&r), &[0.; 3], FULL, out.held())
                .unwrap()
                .evaluate(&mut [Staged::default(); 3])
                .unwrap();
            let e = obs.tracking.unwrap();
            assert!(e.half_turn);
            assert_eq!(e.negated, sign < 0.);
            assert_eq!(e.vector, axis);
        }
    }
    // Half-turn about X maps inertial -Y to body Y. w=X, wr=Y,
    // a=2Z-X×Y=Z, PD=(-.4,.4,0), gyro=X×(2X+.1Y)=.1Z.
    let estimate = Estimate {
        attitude: Quaternion([0., 1., 0., 0.]),
        body_rate: X,
    };
    let r = Reference {
        attitude: estimate.attitude,
        rate_inertial_rad_s: RadPerSec::new(Vector3([0., -1., 0.])),
        acceleration_inertial_rad_s2: RadPerSec2::new(Vector3([0., 0., -2.])),
    };
    prepare(
        &cfg,
        &estimate,
        Demand::Track(&r),
        &[0., 0.1, 0.],
        FULL,
        out.held(),
    )
    .unwrap()
    .evaluate(&mut [Staged::default(); 3])
    .unwrap();
    for (i, v) in [-0.8, 1.2, 4.1].into_iter().enumerate() {
        assert!((out.command.0[i] - v).abs() < 1e-14);
        assert_eq!(out.requested[i], -out.command.0[i]);
        assert_eq!(out.reaction.0[i], -out.limited[i]);
    }
}

#[test]
fn axial_closed_form() {
    for target in [Some(std::f64::consts::PI), Some(2. * 0.02_f64.atan()), None] {
        let wheels = [X, Y, Z].map(wheel);
        let cfg = Config::new(spec(&wheels, &[X, Y, Z]), LIMIT).unwrap();
        let mut out = Storage::<3>::seeded();
        let (axis, j, mut h) = if target.is_some() {
            (2, 4., 0.)
        } else {
            (0, 2., 0.145)
        };
        let (mut theta, mut omega) = (0_f64, 0_f64);
        for dt in [1., 1., 0.25] {
            let mut estimate = REST;
            estimate.attitude.0[0] = (theta / 2.).cos();
            estimate.attitude.0[axis + 1] = (theta / 2.).sin();
            estimate.body_rate.0[axis] = omega;
            let mut feedback = [0.; 3];
            feedback[axis] = h;
            let mut r = REFERENCE;
            let (demand, tau) = if let Some(t) = target {
                r.attitude = if t == std::f64::consts::PI {
                    Quaternion([0., 0., 0., 1.])
                } else {
                    Quaternion([(t / 2.).cos(), 0., 0., (t / 2.).sin()])
                };
                (
                    Demand::Track(&r),
                    j * (0.08 * ((t - theta) / 2.).sin() - 0.4 * omega),
                )
            } else {
                (Demand::OpenLoop(&[0.03, 0., 0.]), -0.03)
            };
            prepare(
                &cfg,
                &estimate,
                demand,
                &feedback,
                Interval {
                    elapsed_s: if theta == 0. { 0. } else { 1. },
                    hold_s: dt,
                },
                out.held(),
            )
            .unwrap()
            .evaluate(&mut [Staged::default(); 3])
            .unwrap();
            let expected = (-tau).signum() * tau.abs().min(0.04).min((0.2 + tau.signum() * h) / dt);
            assert!((out.command.0[axis] - tau).abs() < 1e-14);
            assert!((out.limited[axis] - expected).abs() < 1e-14);
            theta += omega * dt - expected * dt * dt / (2. * j);
            omega -= expected * dt / j;
            h += expected * dt;
        }
    }
}

#[test]
fn tetrahedral_minimum_norm_and_reaction() {
    let axes = [[1., 1., 1.], [1., -1., -1.], [-1., 1., -1.], [-1., -1., 1.]];
    let wheels = axes.map(|v| {
        let axis = v.map(|x| x / 3_f64.sqrt());
        wheel(Vector3(axis))
    });
    let rows = wheels.map(|w| w.axis_body.scale(0.75));
    let cfg = Config::new(spec(&wheels, &rows), LIMIT).unwrap();
    let mut out = Storage::<4>::seeded();
    let r = Reference {
        acceleration_inertial_rad_s2: RadPerSec2::new(Vector3([0.01, 0.02, -0.03])),
        ..REFERENCE
    };
    prepare(&cfg, &REST, Demand::Track(&r), &[0.; 4], FULL, out.held())
        .unwrap()
        .evaluate(&mut [Staged::default(); 4])
        .unwrap();
    for (i, [x, y, z]) in axes.into_iter().enumerate() {
        let expected = -3_f64.sqrt() / 4. * (x * 0.02 + y * 0.06 - z * 0.12);
        assert!((out.requested[i] - expected).abs() < 1e-15);
    }
    for k in 0..3 {
        let sum: f64 = axes.iter().zip(out.limited).map(|(v, u)| v[k] * u).sum();
        assert!((out.reaction.0[k] + sum / 3_f64.sqrt()).abs() < 1e-15);
    }
}
