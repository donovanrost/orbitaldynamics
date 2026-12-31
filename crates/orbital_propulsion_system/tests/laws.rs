use orbital_propulsion_system::*;

fn unit(axis: [f64; 3]) -> Unit {
    Unit::checked(1., 220., Vector3(axis), f64::sqrt).unwrap()
}

#[test]
fn admitted_axes_and_serialized_flow() {
    let limit = 1.0000000001_f64;
    for x in [
        limit.next_down(),
        limit,
        limit.next_up(),
        f64::NAN,
        f64::INFINITY,
        f64::NEG_INFINITY,
    ] {
        let axis = Vector3([x, 0., 0.]);
        let ok = x == limit.next_down();
        assert_eq!(Unit::checked(1., 220., axis, f64::sqrt).is_some(), ok);
        assert_eq!(
            OperatingPoint::checked(1., 220., 1. / (220. * G0_M_S2), axis, f64::sqrt).is_some(),
            ok
        );
    }
    let axis = Vector3([1., 0., 0.]);
    for bad in [0., -1., f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
        assert!(Unit::checked(bad, 220., axis, f64::sqrt).is_none());
        assert!(Unit::checked(1., bad, axis, f64::sqrt).is_none());
        assert!(OperatingPoint::checked(1., 220., bad, axis, f64::sqrt).is_none());
    }
    assert!(OperatingPoint::checked(1., 220., 1., axis, f64::sqrt).is_none());
}

#[test]
fn strict_cancellation_precedes_efficiency() {
    let t = 2e-12_f64;
    assert_eq!(combine(&[], 1., f64::sqrt), Err(PointError::Empty));
    for y in [0., t.next_down(), t, t.next_up()] {
        let pair = [unit([1., 0., 0.]), unit([-1., y, 0.])];
        assert_eq!(combine(&pair, 1., f64::sqrt).is_ok(), y > t);
        for bad in [0., 1.1, f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
            assert_eq!(
                combine(&pair, bad, f64::sqrt),
                Err(if y > t {
                    PointError::Efficiency
                } else {
                    PointError::Cancelled
                })
            );
        }
    }
}

#[test]
fn cant_and_efficiency_reduce_thrust_at_unchanged_flow() {
    let pair = [unit([0.6, 0.8, 0.]), unit([0.6, -0.8, 0.])];
    let p = combine(&pair, 0.5, f64::sqrt).unwrap();
    assert_eq!(p.thrust_n(), 0.6);
    assert!((p.isp_s() - 66.).abs() < 1e-13);
    assert_eq!(p.mass_flow_kg_s(), 2. / (220. * 9.80665));
    assert_eq!(p.axis_body(), Vector3([1., 0., 0.]));
}

#[test]
fn tank_boundaries() {
    let tank = Tank {
        max_load_kg: 5.,
        volume: Some(Volume {
            volume_m3: 1.,
            density_kg_m3: 5.,
        }),
    };
    for load in [
        0.,
        5.0_f64.next_down(),
        5.,
        5.0_f64.next_up(),
        -1.,
        f64::NAN,
        f64::INFINITY,
        f64::NEG_INFINITY,
    ] {
        assert_eq!(
            tank.load(1., load, &[], &mut []).is_ok(),
            (0.0..=5.).contains(&load)
        );
    }
    for dry in [
        0.,
        0.0_f64.next_up(),
        -1.,
        f64::NAN,
        f64::INFINITY,
        f64::NEG_INFINITY,
    ] {
        assert_eq!(
            tank.load(dry, 0., &[], &mut []).is_ok(),
            dry.is_finite() && dry > 0.
        );
    }
    let rows = [Reserve::Kg(1.), Reserve::FractionOfMaxLoad(0.8)];
    let mut out = [0.; 2];
    let p = tank.load(45., 5., &rows, &mut out).unwrap();
    assert_eq!(out, [1., 4.]);
    assert_eq!(p.ullage_m3(), Some(0.));
    assert_eq!(p.balance().usable_kg(), 0.);
    assert_eq!(p.balance().floor_kg(), 50.);
    assert_eq!(
        tank.load(1., 4., &rows, &mut out),
        Err(LoadError::InsufficientLoad)
    );
    assert_eq!(
        tank.load(1., 5., &rows, &mut []),
        Err(LoadError::OutputLength)
    );
}

#[test]
fn charge_at_the_relative_boundary_and_refuse_without_debit() {
    let start = Balance::checked(45., 1.).unwrap();
    // The first 90 binary64 steps above one fall within 2e-14.
    for n in [0, 90, 91] {
        let mut b = start;
        let required = f64::from_bits(1f64.to_bits() + n);
        let c = b.charge(required).unwrap();
        assert_eq!(c.shortfall_kg, required - 1.);
        assert_eq!(c.exhausted, n == 91);
        if c.exhausted {
            assert_eq!(b, start);
            assert_eq!(c.charged_kg, 0.)
        } else {
            assert_eq!(b.usable_kg(), 0.);
            assert_eq!(b.consumed_kg(), 1.);
        }
    }
    let mut b = start;
    for bad in [-1., f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
        assert_eq!(b.charge(bad), Err(ChargeError::InvalidDemand));
        assert_eq!(b, start);
    }
    for demand in [0., 0.25, 0.75] {
        assert!(!b.charge(demand).unwrap().exhausted)
    }
    assert_eq!(b.consumed_kg(), 1.);
    assert!(b.charge(0.01).unwrap().exhausted);
    assert_eq!(b.mass_kg(), 45.);
}

#[test]
fn reject_unrepresentable_results() {
    let jet = Unit::checked(1e200, 220., Vector3([1., 0., 0.]), f64::sqrt).unwrap();
    assert_eq!(
        combine(&[jet; 4], 1., f64::sqrt),
        Err(PointError::Arithmetic)
    );
    assert!(Balance::checked(f64::MAX, f64::MAX).is_none());
    let tank = Tank {
        max_load_kg: 200.,
        volume: None,
    };
    assert_eq!(
        tank.load(45., 5., &[Reserve::FractionOfMaxLoad(1e307)], &mut [0.]),
        Err(LoadError::InsufficientLoad)
    );
}
