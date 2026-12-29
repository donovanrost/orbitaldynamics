use super::*;
use orbital_attitude_control::{ConfigError as E, *};
use orbital_foundation_rotation::Vector3;

fn check(s: Spec<'_>) -> Result<(), E> {
    Config::new(s, LIMIT).map(drop)
}

#[test]
fn physical_inertia_and_sampled_gains() {
    let w = [X, Y, Z].map(wheel);
    let mut s = spec(&w);
    let planar = [X, Y, Vector3([0., 0., 2.])];
    for m in [
        [X, Y, Y],
        [X, Y, Vector3::ZERO],
        [X, Y, Vector3([0., 0., 2.0001])],
        [Vector3([1., 2., 0.]), Vector3([2., 1., 0.]), Z],
    ] {
        assert_eq!(
            check(Spec {
                inertia_kg_m2: m.map(|v| v.0),
                ..s
            }),
            Err(E::Inertia)
        );
    }
    s.inertia_kg_m2 = planar.map(|v| v.0);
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
                    inertia_kg_m2: m.map(|v| v.0),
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
        allocation: Vector3::ZERO,
        rotor_kg_m2: 0.001,
        curve: &[(0., 0.1), (100., 0.04), (200., 0.)],
        ..wheel(X)
    };
    let validate = |a: Wheel<'_>| check(spec(&[a]));
    validate(w).unwrap();
    check(spec(&[])).unwrap();
    assert_eq!(check(spec(&[w; 5])), Err(E::WheelCount));
    assert_eq!(
        check(Spec {
            wheels: &[w],
            ..spec(&[w; 3])
        }),
        Err(E::TrackingAxes)
    );
    assert_eq!(validate(wheel(X)), Err(E::Allocation(0)));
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
                axis: Vector3([x, 0., 0.]),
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
        let mut wheels = [X, Y, Z].map(wheel);
        wheels[2].allocation.0[1] = x;
        assert_eq!(check(spec(&wheels)), Err(E::Allocation(2)));
    }
}

#[test]
fn allocation_requires_the_prepared_rows_in_order() {
    let mut w = [X, Y, Z].map(wheel);
    w[1].allocation.0[0] = -0.;
    assert_eq!(
        Config::new(spec(&w), LIMIT).unwrap().spec().wheels[1]
            .allocation
            .0[0]
            .to_bits(),
        (-0_f64).to_bits()
    );
    w[1].allocation = Z;
    w[2].allocation = Y;
    assert_eq!(check(spec(&w)), Err(E::Allocation(1)));
    // acquisition_0.json uses the Gram inverse. Scaling the axes by 3/4
    // instead would change the last bits of every allocation component.
    let mut tetra = [[1., 1., 1.], [1., -1., -1.], [-1., 1., -1.], [-1., -1., 1.]].map(|v| Wheel {
        allocation: Vector3(v.map(|sign| sign * 0.43301270189221924)),
        rotor_kg_m2: 0.0005,
        curve: &[(0., 0.04), (400., 0.02)],
        ..wheel(Vector3(v.map(|sign| sign * 0.5773502691896258)))
    });
    let prepared = Spec {
        inertia_kg_m2: [[12., 0., 0.], [0., 14., 0.], [0., 0., 10.]],
        ..spec(&tetra)
    };
    let cfg = Config::new(prepared, LIMIT).unwrap();
    for (stored, supplied) in cfg.spec().wheels.iter().zip(&tetra) {
        assert_eq!(
            stored.allocation.0.map(f64::to_bits),
            supplied.allocation.0.map(f64::to_bits)
        );
    }
    tetra[3].allocation.0[0] += 1e-6;
    assert_eq!(check(spec(&tetra)), Err(E::Allocation(3)));

    // Gram condition ≈ 4 sqrt(1.25)/sin²(theta) for x,y,(cos,0,sin).
    for (sine, ok) in [(2.12e-5_f64, true), (2.11e-5, false)] {
        let cosine = (1. - sine * sine).sqrt();
        let mut skew = [X, Y, Vector3([cosine, 0., sine])].map(wheel);
        skew[0].allocation = Vector3([1., 0., -cosine / sine]);
        skew[2].allocation = Vector3([0., 0., 1. / sine]);
        assert_eq!(check(spec(&skew)).is_ok(), ok);
        if ok {
            skew[0].allocation.0[2] = 0.;
            skew[2].allocation.0[0] = -cosine / sine;
            assert_eq!(check(spec(&skew)), Err(E::Allocation(0)));
        }
    }
}
