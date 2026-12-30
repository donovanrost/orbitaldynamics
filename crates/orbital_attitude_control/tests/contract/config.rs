use super::*;
use orbital_attitude_control::{ConfigError as E, *};
use orbital_foundation_rotation::Vector3;

fn check(s: Spec<'_>) -> Result<(), E> {
    Config::new(s, LIMIT).map(drop)
}

#[test]
fn physical_inertia_and_sampled_gains() {
    let w = [X, Y, Z].map(wheel);
    let mut s = spec(&w, &[X, Y, Z]);
    let planar = [X, Y, Vector3([0., 0., 2.])];
    for m in [
        [X, Y, Y],
        [X, Y, Vector3::ZERO],
        [X, Y, Vector3([0., 0., 2.0001])],
        [Vector3([1., 2., 0.]), Vector3([2., 1., 0.]), Z],
    ] {
        assert_eq!(
            check(Spec {
                vehicle: Vehicle {
                    inertia_kg_m2: m.map(|v| v.0),
                    ..s.vehicle
                },
                ..s
            }),
            Err(E::Inertia)
        );
    }
    s.vehicle.inertia_kg_m2 = planar.map(|v| v.0);
    check(s).unwrap();
    for x in BAD.into_iter().chain([0., -1., f64::from_bits(1)]) {
        assert_eq!(check(Spec { period_s: x, ..s }), Err(E::Period));
    }
    check(Spec {
        period_s: f64::MIN_POSITIVE,
        ..s
    })
    .unwrap();
    for x in BAD.into_iter().chain([0., -1.]) {
        for g in [
            Gains {
                omega_n: x,
                zeta: 1.,
            },
            Gains {
                omega_n: 1.,
                zeta: x,
            },
        ] {
            assert_eq!(
                check(Spec {
                    gains: Some(g),
                    ..s
                }),
                Err(E::Gains)
            );
        }
    }
    for (zeta, bound) in [(1., 1_f64), (0.125, 0.5)] {
        for omega_n in [bound, bound.next_up(), bound.next_down()] {
            s.gains = Some(Gains { omega_n, zeta });
            assert_eq!(check(s).is_ok(), omega_n < bound);
        }
    }
    for x in BAD {
        for i in 0..9 {
            let mut m = planar;
            m[i / 3].0[i % 3] = x;
            assert_eq!(
                check(Spec {
                    vehicle: Vehicle {
                        inertia_kg_m2: m.map(|v| v.0),
                        ..s.vehicle
                    },
                    ..s
                }),
                Err(E::Inertia)
            );
        }
    }
}

#[test]
fn wheel_and_curve_boundaries() {
    let w = Wheel {
        rotor_kg_m2: 0.001,
        curve: &[(0., 0.1), (100., 0.04), (200., 0.)],
        ..wheel(X)
    };
    let validate = |a: Wheel<'_>| check(spec(&[a], &[Vector3::ZERO]));
    validate(w).unwrap();
    check(spec(&[], &[])).unwrap();
    assert_eq!(check(spec(&[w; 5], &[])), Err(E::WheelCount));
    assert_eq!(
        check(Spec {
            vehicle: Vehicle {
                wheels: &[w],
                ..spec(&[], &[]).vehicle
            },
            ..spec(&[w; 3], &[X, Y, Z])
        }),
        Err(E::TrackingAxes)
    );
    assert_eq!(check(spec(&[wheel(X)], &[X])), Err(E::Allocation(0)));
    for x in BAD.into_iter().chain([-1., 0.]) {
        assert_eq!(validate(Wheel { rated_nm: x, ..w }), Err(E::Rating(0)));
        assert_eq!(
            validate(Wheel {
                capacity_nms: x,
                ..w
            }),
            Err(E::Capacity(0))
        );
        if x != 0. {
            assert_eq!(
                validate(Wheel {
                    rotor_kg_m2: x,
                    ..w
                }),
                Err(E::Rotor(0))
            );
        }
        assert_eq!(
            validate(Wheel {
                axis_body: Vector3([x, 0., 0.]),
                ..w
            })
            .is_ok(),
            x == -1.
        );
    }
    assert_eq!(
        validate(Wheel {
            rotor_kg_m2: 0.,
            ..w
        }),
        Err(E::Curve(0))
    );
    for curve in [&[(0., 1.)][..], &[(0., 1.); 4]] {
        assert_eq!(validate(Wheel { curve, ..w }), Err(E::CurveLength(0)));
    }
    for curve in [
        [(1., 1.), (200., 1.)],
        [(0., 1.), (199., 1.)],
        [(0., 1.), (200., -1.)],
        [(0., 1.), (200., 2.)],
    ] {
        assert_eq!(validate(Wheel { curve: &curve, ..w }), Err(E::Curve(0)));
    }
    for x in BAD.into_iter().chain([0., 200.]) {
        let curve = [(0., 1.), (x, 1.), (200., 0.)];
        assert_eq!(validate(Wheel { curve: &curve, ..w }), Err(E::Curve(0)));
    }
    for x in BAD {
        assert_eq!(
            validate(Wheel {
                curve: &[(0., x), (200., 0.)],
                ..w
            }),
            Err(E::Curve(0))
        );
        let wheels = [X, Y, Z].map(wheel);
        let mut rows = [X, Y, Z];
        rows[2].0[1] = x;
        assert_eq!(check(spec(&wheels, &rows)), Err(E::Allocation(2)));
    }
}

#[test]
fn allocation_requires_the_prepared_rows_in_order() {
    let mut rows = [X, Y, Z];
    let w = [X, Y, Z].map(wheel);
    rows[1].0[0] = -0.;
    assert_eq!(
        Config::new(spec(&w, &rows), LIMIT)
            .unwrap()
            .spec()
            .allocation
            .rows_body[1]
            .0[0]
            .to_bits(),
        (-0_f64).to_bits()
    );
    rows[1] = Z;
    rows[2] = Y;
    assert_eq!(check(spec(&w, &rows)), Err(E::Allocation(1)));
    // acquisition_0.json uses the Gram inverse. Scaling the axes by 3/4
    // instead would change the last bits of every allocation component.
    let axes = [[1., 1., 1.], [1., -1., -1.], [-1., 1., -1.], [-1., -1., 1.]];
    let mut rows = axes.map(|v| Vector3(v.map(|sign| sign * 0.43301270189221924)));
    let tetra = axes.map(|v| Wheel {
        rotor_kg_m2: 0.0005,
        curve: &[(0., 0.04), (400., 0.02)],
        ..wheel(Vector3(v.map(|sign| sign * 0.5773502691896258)))
    });
    let mut prepared = spec(&tetra, &rows);
    prepared.vehicle.inertia_kg_m2 = [[12., 0., 0.], [0., 14., 0.], [0., 0., 10.]];
    let cfg = Config::new(prepared, LIMIT).unwrap();
    for (stored, supplied) in cfg.spec().allocation.rows_body.iter().zip(&rows) {
        assert_eq!(stored.0.map(f64::to_bits), supplied.0.map(f64::to_bits));
    }
    rows[3].0[0] += 1e-6;
    assert_eq!(check(spec(&tetra, &rows)), Err(E::Allocation(3)));

    // Gram condition ≈ 4 sqrt(1.25)/sin²(theta) for x,y,(cos,0,sin).
    for (sine, ok) in [(2.12e-5_f64, true), (2.11e-5, false)] {
        let cosine = (1. - sine * sine).sqrt();
        let mut rows = [X, Y, Z];
        let skew = [X, Y, Vector3([cosine, 0., sine])].map(wheel);
        rows[0] = Vector3([1., 0., -cosine / sine]);
        rows[2] = Vector3([0., 0., 1. / sine]);
        assert_eq!(check(spec(&skew, &rows)).is_ok(), ok);
        if ok {
            rows[0].0[2] = 0.;
            rows[2].0[0] = -cosine / sine;
            assert_eq!(check(spec(&skew, &rows)), Err(E::Allocation(0)));
        }
    }
}

#[test]
fn allocation_length_is_checked_after_wheel_hardware() {
    let mut wheels = [X, Y, Z].map(wheel);
    assert_eq!(check(spec(&wheels, &[X, Y])), Err(E::Allocation(2)));
    assert_eq!(check(spec(&wheels, &[X, Y, Z, Z])), Err(E::Allocation(3)));
    assert_eq!(check(spec(&wheels[..1], &[])), Err(E::Allocation(0)));
    assert_eq!(check(spec(&[], &[Vector3::ZERO])), Err(E::Allocation(0)));
    wheels[2].rated_nm = 0.;
    assert_eq!(check(spec(&wheels, &[])), Err(E::Rating(2)));
    let mut bad = spec(&wheels, &[]);
    bad.period_s = 0.;
    assert_eq!(check(bad), Err(E::Period));
    bad.vehicle.inertia_kg_m2[0][1] = 1e-14;
    assert_eq!(check(bad), Err(E::Inertia));
}
