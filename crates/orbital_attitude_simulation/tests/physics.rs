use orbital_attitude_simulation::*;
use orbital_foundation_rotation::Quaternion;
use orbital_foundation_rotation::Vector3;

const X: [f64; 3] = [1., 0., 0.];
const Y: [f64; 3] = [0., 1., 0.];
const Z: [f64; 3] = [0., 0., 1.];
const MODEL: Model = Model {
    vehicle: Vehicle {
        inertia_kg_m2: [[2., 0., 0.], [0., 2., 0.], [0., 0., 3.]],
        wheels: &[],
    },
    allocation: Allocation { rows_body: &[] },
    plates: &[],
    gravity_gradient: false,
    drag: false,
    srp: false,
    bias_nm: Vector3::ZERO,
    mu_km3_s2: 398600.4418,
    radius_km: 6378.1363,
};
const RUN: Run = Run {
    initial: Initial {
        attitude: Quaternion([1., 0., 0., 0.]),
        body_rate_rad_s: Vector3::ZERO,
        wheel_momentum_nms: &[],
    },
    epoch_s: 0.,
    duration_s: 2.25,
    step_s: 1.,
    mode: Mode::Passive,
    solver: Solver {
        max_steps: 2000000,
        max_step_s: 30.,
        min_step_s: 1e-9,
        rtol: 1e-10,
        atol_q: 1e-12,
        atol_rate: 1e-13,
        atol_impulse: 1e-12,
    },
    diagnostics: true,
    orbit: None,
};
fn wheel(axis: [f64; 3]) -> Wheel<'static> {
    Wheel {
        axis_body: Vector3(axis),
        capacity_nms: 0.2,
        rated_nm: 0.04,
        rotor_kg_m2: 0.,
        curve: &[],
    }
}
fn near(a: f64, b: f64) {
    assert!((a - b).abs() < 1e-10, "{a} vs {b}")
}
#[test]
fn torque_free_coning_and_bias_impulse() {
    let mut run = RUN;
    run.initial.body_rate_rad_s = Vector3([0.1, 0., 0.2]);
    run.step_s = 0.125;
    run.prepare(&MODEL)
        .unwrap()
        .simulate(|n, d| {
            let w = d.unwrap().body_rate_rad_s;
            let (s, c) = (0.1 * n.epoch_s).sin_cos();
            near(w.0[0], 0.1 * c);
            near(w.0[1], 0.1 * s);
            near(w.0[2], 0.2);
            Ok(())
        })
        .unwrap();
    let model = Model {
        bias_nm: Vector3([0.01, 0., 0.]),
        ..MODEL
    };
    RUN.prepare(&model)
        .unwrap()
        .simulate(|n, d| {
            let d = d.unwrap();
            let l = 0.01 * n.epoch_s;
            near(d.impulse_inertial_nms.0[0], l);
            near(d.momentum_inertial_nms.0[0], l);
            near(d.body_rate_rad_s.0[0], l / 2.);
            Ok(())
        })
        .unwrap();
}
#[test]
fn principal_axis_holds() {
    let wheels = [X, Y, Z].map(wheel);
    let model = Model {
        vehicle: Vehicle {
            wheels: &wheels,
            ..MODEL.vehicle
        },
        allocation: Allocation {
            rows_body: &[Vector3(X), Vector3(Y), Vector3(Z)],
        },
        ..MODEL
    };
    let target = 0.4_f64;
    let rows = [[
        (target / 2.).cos(),
        (target / 2.).sin(),
        0.,
        0.,
        0.,
        0.,
        0.,
        0.,
        0.,
        0.,
    ]; 4];
    for tracking in [false, true] {
        let mut run = RUN;
        run.initial.wheel_momentum_nms = &[0.; 3];
        run.mode = if tracking {
            Mode::IdealTracking {
                tick_s: 1.,
                settle_s: 1.,
                gains: Gains {
                    omega_n: 0.2,
                    zeta: 1.,
                },
                references: Rows::Typed(&rows),
            }
        } else {
            Mode::OpenLoop {
                tick_s: 1.,
                command_nm: &[0.06, 0., 0.],
            }
        };
        let (mut theta, mut rate, mut h, mut u) = (0., 0., 0., 0.);
        let outcome = run
            .prepare(&model)
            .unwrap()
            .simulate(|n, d| {
                let d = d.unwrap();
                near(2. * n.attitude.0[1].atan2(n.attitude.0[0]), theta);
                near(d.body_rate_rad_s.0[0], rate);
                near(d.wheel_momentum_nms[0], h);
                let dt = (run.duration_s - n.epoch_s).min(1.);
                if dt > 0. {
                    u = if tracking {
                        -2. * (0.08 * ((target - theta) / 2.).sin() - 0.4 * rate)
                    } else {
                        0.04
                    };
                }
                near(d.applied_wheel_nm[0], u);
                near(d.reaction_nm.0[0], -u);
                theta += rate * dt - u * dt * dt / 4.;
                rate -= u * dt / 2.;
                h += u * dt;
                Ok(())
            })
            .unwrap();
        if tracking {
            assert_eq!(outcome.summary.error_samples, 3)
        } else {
            assert_eq!(outcome.summary.wheels[0].torque, (3, 2.25))
        }
    }
}

#[test]
fn environmental_moments_and_unaligned_tape() {
    // r lies halfway between X and Z. A stationary vehicle sees the
    // co-rotating atmosphere along +Y. Sunlight arrives from +X.
    let plates = [X, [0., -1., 0.]].map(|normal_b| Plate {
        normal_b: Vector3(normal_b),
        cop_b_m: Vector3(Z),
        area_m2: 1.,
        cd: 2.,
        rho_spec: 0.,
        rho_diff: 0.,
    });
    let model = Model {
        gravity_gradient: true,
        drag: true,
        srp: true,
        plates: &plates,
        ..MODEL
    };
    let mut bytes = vec![0];
    let au = 149597870.7_f64;
    for t in [0., RUN.duration_s] {
        for x in [
            t,
            5000.,
            0.,
            5000.,
            0.,
            0.,
            0.,
            5000. + au,
            0.,
            5000.,
            1e-12_f64.ln(),
        ] {
            bytes.extend(x.to_ne_bytes());
        }
    }
    let orbit = Orbit {
        tape: Rows::Packed(&bytes[1..]),
        step_s: 30.,
    };
    let run = Run {
        orbit: Some(orbit),
        ..RUN
    };
    run.prepare(&model)
        .unwrap()
        .simulate(|n, d| {
            if n.epoch_s == 0. {
                let [g, drag, sun, _] = d.unwrap().disturbances_nm;
                near(g.0[1], -1.5 * model.mu_km3_s2 / 50e6_f64.powf(1.5));
                // The face normal must point into the wind for drag.
                near(drag.0[0], -1e-12 * (7.292115e-5_f64 * 5e6).powi(2));
                near(sun.0[1], -1361. / 299792458.);
            }
            Ok(())
        })
        .unwrap();
    // The body is wholly behind the source. Simulation refuses this geometry.
    let rows =
        [0., RUN.duration_s].map(|t| [t, 3e6, 0., 0., 0., 0., 0., 1.5e6, 0., 0., 1e-12_f64.ln()]);
    let behind = Run {
        orbit: Some(Orbit {
            tape: Rows::Typed(&rows),
            step_s: 30.,
        }),
        ..RUN
    };
    assert_eq!(
        behind
            .prepare(&model)
            .unwrap()
            .simulate(|_, _| Ok(()))
            .unwrap_err(),
        Error::InvalidSolarGeometry
    );
}
#[test]
fn invalid_models_and_grids() {
    for x in [0., -1., f64::NAN, f64::INFINITY] {
        for bad in [
            Run {
                duration_s: x,
                ..RUN
            },
            Run { step_s: x, ..RUN },
            Run {
                solver: Solver {
                    rtol: x,
                    ..RUN.solver
                },
                ..RUN
            },
        ] {
            assert!(bad.prepare(&MODEL).is_err());
        }
        assert!(RUN
            .prepare(&Model {
                radius_km: x,
                ..MODEL
            })
            .is_err());
    }
    for bad in [
        Run {
            epoch_s: 1e20,
            ..RUN
        },
        Run {
            duration_s: 1_000_001.,
            ..RUN
        },
        Run {
            step_s: f64::MIN_POSITIVE,
            ..RUN
        },
        Run {
            solver: Solver {
                max_steps: usize::MAX,
                ..RUN.solver
            },
            ..RUN
        },
        Run {
            solver: Solver {
                min_step_s: 31.,
                ..RUN.solver
            },
            ..RUN
        },
        Run {
            initial: Initial {
                attitude: Quaternion([0.; 4]),
                ..RUN.initial
            },
            ..RUN
        },
        Run {
            initial: Initial {
                wheel_momentum_nms: &[0.],
                ..RUN.initial
            },
            ..RUN
        },
        Run {
            mode: Mode::OpenLoop {
                tick_s: 1.,
                command_nm: &[],
            },
            ..RUN
        },
    ] {
        assert!(bad.prepare(&MODEL).is_err());
    }
    for bad in [
        Model {
            vehicle: Vehicle {
                inertia_kg_m2: [X, X, Z],
                ..MODEL.vehicle
            },
            ..MODEL
        },
        Model {
            vehicle: Vehicle {
                inertia_kg_m2: [[1e-200, 0., 0.], [0., 1e-200, 0.], [0., 0., 1e-200]],
                ..MODEL.vehicle
            },
            ..MODEL
        },
        Model {
            drag: true,
            ..MODEL
        },
        Model {
            gravity_gradient: true,
            ..MODEL
        },
        Model {
            bias_nm: Vector3([f64::NAN; 3]),
            ..MODEL
        },
        Model {
            vehicle: Vehicle {
                wheels: &[wheel(X); 65],
                ..MODEL.vehicle
            },
            ..MODEL
        },
    ] {
        assert!(RUN.prepare(&bad).is_err());
    }
    let mut plate = Plate {
        normal_b: Vector3(X),
        cop_b_m: Vector3(Y),
        area_m2: 1.,
        cd: 2.,
        rho_spec: 0.9,
        rho_diff: 0.2,
    };
    for normal in [X, [2., 0., 0.]] {
        plate.normal_b = Vector3(normal);
        assert!(RUN
            .prepare(&Model {
                plates: &[plate],
                ..MODEL
            })
            .is_err());
        plate.rho_spec = 0.;
    }
    let env = Model {
        gravity_gradient: true,
        ..MODEL
    };
    for rows in [Rows::Packed(&[0; 175]), Rows::Typed(&[[0.; 11]; 2])] {
        let r = Run {
            orbit: Some(Orbit {
                tape: rows,
                step_s: 30.,
            }),
            ..RUN
        };
        assert!(r.prepare(&env).is_err());
    }
}
#[test]
fn invalid_control_and_late_failure() {
    let wheels = [X, Y, Z].map(wheel);
    let model = Model {
        vehicle: Vehicle {
            wheels: &wheels,
            ..MODEL.vehicle
        },
        allocation: Allocation {
            rows_body: &[Vector3(X), Vector3(Y), Vector3(Z)],
        },
        ..MODEL
    };
    let initial = Initial {
        wheel_momentum_nms: &[0.; 3],
        ..RUN.initial
    };
    let mut r = Run {
        initial,
        mode: Mode::OpenLoop {
            command_nm: &[0.; 3],
            tick_s: 1.,
        },
        ..RUN
    };
    for step_s in [0.5, 1.5, f64::MAX] {
        assert!(Run { step_s, ..r }.prepare(&model).is_err())
    }
    r.initial.wheel_momentum_nms = &[0., 0., 0.3];
    assert!(r.prepare(&model).is_err());
    r.initial = initial;
    let track = |references, settle_s| Mode::IdealTracking {
        tick_s: 1.,
        gains: Gains {
            omega_n: 0.2,
            zeta: 1.,
        },
        references,
        settle_s,
    };
    let mut refs = [[1., 0., 0., 0., 0., 0., 0., 0., 0., 0.]; 4];
    refs[3][0] = f64::NAN;
    for mode in [
        track(Rows::Packed(&[0; 319]), 0.),
        track(Rows::Typed(&refs), 3.),
    ] {
        assert!(Run { mode, ..r }.prepare(&model).is_err())
    }
    r.mode = track(Rows::Typed(&refs), 0.);
    let mut count = 0;
    let err = r
        .prepare(&model)
        .unwrap()
        .simulate(|_, _| {
            count += 1;
            Ok(())
        })
        .unwrap_err();
    assert_eq!(err, Error::Control(TickError::ReferenceAttitude));
    assert_eq!(count, 3);
}
#[test]
fn exhausted_budgets_and_ambiguous_motion() {
    let mut run = RUN;
    run.initial.body_rate_rad_s = Vector3([4., 0., 0.]);
    let fail = |r: Run| {
        r.prepare(&MODEL)
            .unwrap()
            .simulate(|_, _| Ok(()))
            .unwrap_err()
    };
    assert_eq!(fail(run), Error::AmbiguousAttitudeInterval);
    run.solver.max_steps = 1;
    assert_eq!(fail(run), Error::StepLimit);
    run.solver.min_step_s = 1.;
    run.solver.max_step_s = 1.;
    run.solver.max_steps = 100;
    assert_eq!(fail(run), Error::StepUnderflow);
    run.initial.body_rate_rad_s = Vector3([f64::MAX, 0., 0.]);
    assert_eq!(fail(run), Error::NumericalRange);
    assert_eq!(
        RUN.prepare(&MODEL)
            .unwrap()
            .simulate(|_, _| Err(Error::Output))
            .unwrap_err(),
        Error::Output
    );
}

#[test]
fn terminal_rate_error_overflow_without_history() {
    let wheels = [X, Y, Z].map(wheel);
    let mut rows = [[1., 0., 0., 0., 0., 0., 0., 0., 0., 0.]; 4];
    // Finite spatial rate, but its squared magnitude overflows. The terminal
    // sample refreshes the error without evaluating another command.
    rows[3][4] = 1e200;
    let run = Run {
        initial: Initial {
            wheel_momentum_nms: &[0.; 3],
            ..RUN.initial
        },
        mode: Mode::IdealTracking {
            tick_s: 1.,
            gains: Gains {
                omega_n: 0.2,
                zeta: 1.,
            },
            references: Rows::Typed(&rows),
            settle_s: 0.,
        },
        diagnostics: false,
        ..RUN
    };
    let plan = run
        .prepare(&Model {
            vehicle: Vehicle {
                wheels: &wheels,
                ..MODEL.vehicle
            },
            allocation: Allocation {
                rows_body: &[Vector3(X), Vector3(Y), Vector3(Z)],
            },
            ..MODEL
        })
        .unwrap();
    assert_eq!(
        plan.simulate(|_, _| Ok(())).unwrap_err(),
        Error::NumericalRange
    );
}
