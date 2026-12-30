use orbital_attitude_slew::*;
const X: V = V([1., 0., 0.]);
const Y: V = V([0., 1., 0.]);
const Z: V = V([0., 0., 1.]);
const CAPS: Caps = Caps {
    rate: 4.,
    accel: 1.,
};
fn triad(j: [V; 3], total_inertial_nms: V) -> WheelPlan<'static> {
    use orbital_attitude_vehicle::{Vehicle as Hardware, Wheel};
    const fn wheel(axis_body: V) -> Wheel<'static> {
        Wheel {
            axis_body,
            capacity_nms: 0.2,
            rated_nm: 0.1,
            rotor_kg_m2: 0.,
            curve: &[],
        }
    }
    const WHEELS: [Wheel; 3] = [wheel(X), wheel(Y), wheel(Z)];
    WheelPlan::BodyTriad {
        hardware: Hardware {
            inertia_kg_m2: j.map(|v| v.0),
            wheels: &WHEELS,
        },
        momentum_headroom: 0.1,
        torque_headroom: 0.2,
        total_inertial_nms,
    }
}
const J: [V; 3] = [V([2., 0., 0.]), V([0., 3., 0.]), V([0., 0., 4.])];
fn pose(deg: f64, t: f64) -> Endpoint {
    let h = deg * std::f64::consts::PI / 360.;
    Endpoint {
        attitude: Q::checked(Quaternion([h.cos(), 0., 0., h.sin()])).unwrap(),
        epoch_s: t,
        rate_inertial_deg_s: V::ZERO,
    }
}
fn cone() -> Cone {
    Cone::new("sensor", X, Some(X), 10., 180.).unwrap()
}
fn vehicle() -> Vehicle {
    Vehicle::new(CAPS, 1., None).unwrap()
}
#[test]
fn signed_half_turns_and_interior() {
    let q = pose(0., 0.).attitude;
    let c = Cone::new("north", X, Some(Y), 5., 180.).unwrap();
    for d in [-180., 180., 720.] {
        let arc = Arc::new(q, Z.scale(d));
        let result = clearance(&[arc], std::slice::from_ref(&c), false);
        if d < 0. {
            assert!(matches!(result, Clearance::Clear { .. }))
        } else {
            let Clearance::Unsafe(b) = result else {
                panic!()
            };
            assert!((b.travel_deg - 90.).abs() < 1e-12 && (b.margin_deg + 5.).abs() < 1e-12);
        }
    }
    for sign in [1., -1.] {
        let end = Endpoint {
            attitude: Q::checked(Quaternion([0., 0., 0., sign])).unwrap(),
            ..pose(0., 80.)
        };
        let t = direct(&vehicle(), pose(0., 0.), end, Hold::Terminal).unwrap();
        assert_eq!(t.phases[1].acceleration, Z.scale(sign));
    }
}
#[test]
fn closed_bands_holds_and_unavailable() {
    let a = pose(0., 0.);
    let b = pose(0., 50.);
    let arc = Arc::new(a.attitude, V::ZERO);
    for high in [false, true] {
        for offset in [-1e-6, -5e-11, 0., 5e-11, 1e-6] {
            let (lo, hi) = if high {
                (0., 90. + offset)
            } else {
                (90. - offset, 180.)
            };
            let c = Cone::new("edge", X, Some(Y), lo, hi).unwrap();
            for candidate in [true, false] {
                let result = clearance(&[arc], std::slice::from_ref(&c), candidate);
                if offset < -1e-10 {
                    assert!(matches!(result,Clearance::Unsafe(b) if b.upper==high))
                } else if offset < 0. || (candidate && offset < 1e-8) {
                    assert!(matches!(result, Clearance::Unresolved { .. }))
                } else {
                    assert!(matches!(result, Clearance::Clear { .. }))
                }
            }
        }
    }
    for hold in [Hold::Terminal, Hold::BeforeSlew] {
        let t = direct(&vehicle(), a, b, hold).unwrap();
        assert_eq!(t.pointing_at(13., X).unwrap(), X);
        assert!(matches!(
            plan(&vehicle(), a, b, hold, &[cone()]),
            Err(Error::EndpointInCone(_))
        ));
        let missing = Cone::new("missing", X, None, 0., 180.).unwrap();
        assert!(matches!(
            plan(&vehicle(), a, b, hold, &[missing]),
            Err(Error::Unavailable { cone: 0 })
        ));
    }
}
#[test]
fn exclusions_and_timing() {
    let a = pose(-45., 0.);
    let b = pose(45., 150.);
    let v = vehicle();
    assert!(matches!(
        plan(&v, a, pose(45., 5.), Hold::BeforeSlew, &[cone()]),
        Err(Error::InsufficientTime { .. })
    ));
    assert!(matches!(
        plan(&v, a, pose(45., 28.), Hold::BeforeSlew, &[cone()]),
        Err(Error::NoDetourWithinWindow { .. })
    ));
    let equator = Cone::new("equator", X, Some(Z), 89., 91.).unwrap();
    assert!(matches!(
        plan(&v, a, b, Hold::BeforeSlew, &[cone(), equator]),
        Err(Error::SearchExhausted { .. })
    ));
    assert_eq!(
        attitude_for(X, X, a.attitude),
        Err(Error::RollReferenceSingular)
    );
    let fast = Endpoint {
        rate_inertial_deg_s: Z.scale(5.),
        ..a
    };
    assert!(matches!(
        direct(&v, fast, b, Hold::BeforeSlew),
        Err(Error::EndpointRate)
    ));
    let spin = Endpoint {
        rate_inertial_deg_s: Z.scale(2.),
        ..a
    };
    let t = direct(&v, spin, b, Hold::BeforeSlew).unwrap();
    assert_eq!(
        t.at_epoch(2.)
            .unwrap()
            .acceleration_inertial_deg_s2
            .vector(),
        V::ZERO
    );
    assert_eq!(
        t.at_epoch(0.)
            .unwrap()
            .acceleration_inertial_deg_s2
            .vector(),
        Z.scale(-1.)
    );
}
#[test]
fn wheel_checks() {
    let a = pose(-45., 0.);
    let b = pose(45., 150.);
    for j in [
        [X, Y, Z.scale(3.)],
        [X, Y, V::ZERO],
        [X, Y, V([0.1, 0., 1.])],
    ] {
        assert!(matches!(
            Vehicle::new(CAPS, 1., Some(triad(j, V::ZERO))),
            Err(Error::Inertia)
        ));
    }
    let with = |l| Vehicle::new(CAPS, 1., Some(triad(J, l))).unwrap();
    assert!(matches!(
        direct(&with(Z.scale(0.19)), a, b, Hold::BeforeSlew),
        Err(Error::Capacity)
    ));
    assert!(matches!(
        direct(&with(X.scale(0.21)), a, b, Hold::BeforeSlew),
        Err(Error::Envelope)
    ));
    assert!(matches!(
        direct(
            &with(V::ZERO),
            Endpoint {
                rate_inertial_deg_s: X,
                ..a
            },
            b,
            Hold::BeforeSlew
        ),
        Err(Error::EndpointRateWithWheels)
    ));
    let l = Z.scale(0.04);
    let p = plan(&with(l), a, b, Hold::BeforeSlew, &[cone()]).unwrap();
    assert_eq!(
        p.transition.momentum.unwrap().final_wheels_nms.as_slice(),
        &l.0
    );
    assert!(p.search.unwrap().best.is_some());
}
#[test]
fn integrate_body_axis_independently() {
    for hold in [Hold::BeforeSlew, Hold::Terminal] {
        let p = plan(&vehicle(), pose(-45., 0.), pose(45., 150.), hold, &[cone()]).unwrap();
        let best = p.search.as_ref().unwrap().best.as_ref().unwrap();
        // Mirror routes have identical durations and margins. Positive sign wins.
        assert_eq!(best.index % 2, 0);
        let t = p.transition;
        let mut axis = V([0.5f64.sqrt(), -0.5f64.sqrt(), 0.]);
        let mut min = 180f64;
        for phase in &t.phases {
            let dt = (phase.end_s - phase.start_s) / 4000.;
            for i in 0..4000 {
                let w = |x: f64| {
                    (phase.rate + phase.acceleration.scale((i as f64 + x) * dt))
                        .scale(std::f64::consts::PI / 180.)
                };
                // Integrate b' = omega cross b by RK4, carrying state across boundaries.
                let k1 = w(0.).cross(axis);
                let k2 = w(0.5).cross(axis + k1.scale(dt / 2.));
                let k3 = w(0.5).cross(axis + k2.scale(dt / 2.));
                let k4 = w(1.).cross(axis + k3.scale(dt));
                axis = axis + (k1 + k2.scale(2.) + k3.scale(2.) + k4).scale(dt / 6.);
                min = min.min(axis.dot(X).acos().to_degrees() - 10.);
            }
            assert!(axis.dot(t.pointing_at(phase.end_s, X).unwrap()) > 1. - 1e-11);
        }
        assert!(min > 0. && (min - best.margin_deg).abs() < 1e-5);
    }
}
// Pre-switch Motion.transition, including the via and phase clock, from
// the same triad case replayed by the two ground workers.
#[test]
fn ground_layout() {
    let vehicle = Vehicle::new(CAPS, 1., Some(triad(J, V::ZERO))).unwrap();
    let a = pose(-45., 0.);
    let p = plan(&vehicle, a, pose(45., 150.), Hold::BeforeSlew, &[cone()]).unwrap();
    let mut lines = include_str!("triad.txt").lines();
    let check = |line: &str, values: &[f64]| {
        let expected: Vec<f64> = line
            .split_whitespace()
            .map(|v| v.parse().unwrap())
            .collect();
        assert_eq!(expected.len(), values.len());
        for (&x, &y) in expected.iter().zip(values) {
            if cfg!(all(target_os = "macos", target_arch = "aarch64")) {
                assert_eq!(x, y);
            } else {
                assert!((x - y).abs() <= 1e-12 + 1e-12 * x.abs());
            }
        }
    };
    let t = p.transition;
    let Clearance::Clear { margins_deg, .. } = p.clearance else {
        panic!()
    };
    check(
        lines.next().unwrap(),
        &[
            t.origin_s,
            t.origin_s + t.available_s,
            t.required_s,
            margins_deg[0],
        ],
    );
    let best = p.search.unwrap().best.unwrap();
    let vias: Vec<_> = best
        .legs
        .iter()
        .skip(1)
        .flat_map(|l| l.arc.q.quaternion().0)
        .collect();
    check(lines.next().unwrap(), &vias);
    for phase in t.phases {
        let (name, row) = lines.next().unwrap().split_once(' ').unwrap();
        assert_eq!(
            name,
            match phase.kind {
                Kind::Brake => "brake",
                Kind::Ramp => "ramp_to_tracking",
                Kind::Settle => "settle",
                Kind::Hold => "hold",
                Kind::Accelerate => "slew_accelerate",
                Kind::Cruise => "slew_cruise",
                Kind::Decelerate => "slew_decelerate",
            }
        );
        let mut values = vec![
            phase.leg.map_or(0, |i| i + 1) as f64,
            phase.start_s,
            phase.end_s,
        ];
        values.extend(phase.q.quaternion().0);
        values.extend(phase.rate.0);
        values.extend(phase.acceleration.0);
        check(row, &values);
    }
    assert!(lines.next().is_none());
    assert!(matches!(
        plan(&vehicle, a, pose(45., 30.), Hold::BeforeSlew, &[cone()]),
        Err(Error::InsufficientTime { .. })
    ));
}

#[test]
fn deferred_uncertainty_never_masks_a_proven_failure() {
    let a = pose(-45., 0.);
    let b = pose(45., 150.);
    let spin = Endpoint {
        rate_inertial_deg_s: Z.scale(4.),
        ..a
    };
    let edge = || Cone::new("edge", X, Some(X), 0., 45. - 5e-11).unwrap();
    let brake = Cone::new(
        "brake",
        X,
        Some(pose(-41., 0.).attitude.rotate(X)),
        2.,
        180.,
    )
    .unwrap();
    let missing = Cone::new("unknown", X, None, 0., 180.).unwrap();
    let run = |from, to, cones: &[Cone]| plan(&vehicle(), from, to, Hold::BeforeSlew, cones);
    assert!(matches!(
        run(a, b, &[edge(), cone()]),
        Err(Error::SearchExhausted { .. })
    ));
    assert!(matches!(
        run(spin, b, &[edge(), brake]),
        Err(Error::BrakeOrRamp(_))
    ));
    assert!(matches!(
        run(a, b, &[missing, cone()]),
        Err(Error::SearchExhausted { .. })
    ));
    // The brake moves away from the uncertain source before the search.
    // The detour can now clear the edge, but the immutable endpoint cannot.
    let end = pose(40., 150.);
    assert!(run(spin, end, &[cone()]).unwrap().search.is_some());
    assert!(matches!(
        run(spin, end, &[edge(), cone()]),
        Err(Error::Unresolved { cone: 0, .. })
    ));
}

#[test]
fn invalid_numbers_fail_closed() {
    let a = pose(0., 0.);
    for value in [f64::NAN, f64::INFINITY] {
        let v = V([value, 0., 0.]);
        assert!(direct(&vehicle(), a, pose(45., value), Hold::BeforeSlew).is_err());
        assert!(direct(
            &vehicle(),
            Endpoint {
                rate_inertial_deg_s: v,
                ..a
            },
            pose(45., 150.),
            Hold::BeforeSlew
        )
        .is_err());
        assert!(Cone::new("bad", v, Some(X), 5., 180.).is_err());
        assert!(Cone::new("bad", X, Some(Y), value, 180.).is_err());
        assert!(matches!(
            clearance(&[Arc::new(a.attitude, v)], &[cone()], false),
            Clearance::Unresolved { .. }
        ));
    }
}

#[test]
fn body_triad_rejects_unsupported_hardware() {
    use orbital_attitude_vehicle::{Error as HardwareError, Vehicle as Hardware, Wheel};
    let mut wheels = [X, Y, Z].map(|axis_body| Wheel {
        axis_body,
        capacity_nms: 0.2,
        rated_nm: 0.1,
        rotor_kg_m2: 0.01,
        curve: &[],
    });
    let failure = |wheels: &[Wheel]| {
        Vehicle::new(
            CAPS,
            1.,
            Some(WheelPlan::BodyTriad {
                hardware: Hardware {
                    inertia_kg_m2: J.map(|v| v.0),
                    wheels,
                },
                momentum_headroom: 0.,
                torque_headroom: 0.,
                total_inertial_nms: V::ZERO,
            }),
        )
        .err()
    };
    assert_eq!(failure(&wheels[..2]), Some(Error::WheelCount));
    wheels[0].axis_body = Y;
    assert_eq!(
        failure(&wheels),
        Some(Error::Hardware(HardwareError::Axis(0)))
    );
    wheels[0].axis_body = V([1., -0., 0.]);
    assert_eq!(failure(&wheels), None);
    wheels[1].curve = &[(0., 0.1), (20., 0.1)];
    assert_eq!(failure(&wheels), Some(Error::UnsupportedCurve(1)));
    wheels[1].rated_nm = 0.;
    assert_eq!(failure(&wheels), Some(Error::InvalidLimits));
}
