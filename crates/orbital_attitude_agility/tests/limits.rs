use orbital_attitude_agility::{AxisLimits, Caps, Error, Facet, Prepared, Region};
use orbital_foundation_rotation::Vector3 as V;

const X: V = V([1., 0., 0.]);
const Y: V = V([0., 1., 0.]);
const Z: V = V([0., 0., 1.]);
const CAP: Caps = Caps {
    plus: 2.,
    minus: 1.,
    motor: 3.,
};

#[test]
fn ties_and_asymmetric_null_momentum() {
    let caps = [CAP; 3];
    let rows = [X, X, Z];
    let m = Prepared::new(&caps, &rows, &[], &[]).unwrap();
    let mut out = [AxisLimits::default(); 3];
    m.evaluate_into(&[X, V([-1., 0., 0.]), Y], 4., 5., &mut out)
        .unwrap();
    assert_eq!(
        out[0],
        AxisLimits {
            rate: 2.,
            accel: 3.,
            rate_binding: 1,
            accel_binding: 1,
            leaf: 0
        }
    );
    assert_eq!(out[1], AxisLimits { rate: 1., ..out[0] });
    assert_eq!(
        out[2],
        AxisLimits {
            rate: 4.,
            accel: 5.,
            ..Default::default()
        }
    );
    for (rate, binding) in [(2., 0), (2_f64.next_down(), 0), (2_f64.next_up(), 1)] {
        let x = m.limits(X, rate, 3.).unwrap();
        assert_eq!((x.rate_binding, x.accel_binding), (binding, 0));
    }
    let caps = [Caps { motor: 0., ..CAP }];
    let m = Prepared::new(&caps, &[X], &[], &[]).unwrap();
    assert_eq!(m.limits(Y, 4., 5.).unwrap().accel, 5.);
    assert_eq!(m.limits(X, 4., 5.).unwrap().accel, 0.);
}

#[test]
fn a_rounded_quotient_can_rebind_on_the_next_wheel() {
    // (7 / 25) * 25 rounds above 7. Comparing precomputed quotients
    // would incorrectly report wheel one for both constraints.
    let caps = [Caps {
        plus: 7.,
        minus: 7.,
        motor: 7.,
    }; 2];
    let rows = [V([25., 0., 0.]); 2];
    let m = Prepared::new(&caps, &rows, &[], &[]).unwrap();
    let x = m.limits(X, 1., 1.).unwrap();
    assert_eq!((x.rate_binding, x.accel_binding), (2, 2));
}

#[test]
fn planar_and_outer_fan_order() {
    let planar = [
        Facet {
            gauge: Y,
            region: Region::Leaf(1),
        },
        Facet {
            gauge: Z,
            region: Region::Leaf(2),
        },
    ];
    let fan = [
        Facet {
            gauge: X,
            region: Region::Leaf(0),
        },
        Facet {
            gauge: Y,
            region: Region::Planar { start: 0, end: 2 },
        },
    ];
    let m = Prepared::new(&[CAP], &[X, Y, Z], &fan, &planar).unwrap();
    for (x, y, z, leaf) in [
        (1., 1., 1., 0),
        (1., 1_f64.next_down(), 1., 0),
        (1., 1_f64.next_up(), 1., 1),
        (0., -1., 1., 1),
        (0., 1., 1_f64.next_up(), 2),
    ] {
        assert_eq!(m.limits(V([x, y, z]), 4., 5.).unwrap().leaf, leaf);
    }
}

#[test]
fn redundant_x_wheels_share_support_but_not_motor_ratings() {
    // Unit inertia and two parallel X wheels. The projected box has
    // half-widths (4,2,2). The split follows momentum, even for unequal motors.
    let rows = [V([0.5, 0., 0.]), Y, Z, V([0.5, 0., 0.])];
    let mut caps = [Caps { minus: 2., ..CAP }; 4];
    caps[3].motor = 0.5;
    let m = Prepared::new(&caps, &rows, &[], &[]).unwrap();
    for a in [[1., 0., 0.], [-1., 0.25, 0.5], [0., -1., 1.]] {
        let [x, y, z] = a.map(f64::abs);
        let limits = m.limits(V(a), 100., 100.).unwrap();
        assert_eq!(limits.rate, 1. / (x / 4.).max(y / 2.).max(z / 2.));
        assert_eq!(limits.accel, 1. / x.max(y / 3.).max(z / 3.));
    }
}

#[test]
fn malformed_models_and_numeric_range() {
    let nested = [Facet {
        gauge: X,
        region: Region::Planar { start: 0, end: 1 },
    }];
    assert!(Prepared::new(&[], &[], &[], &[]).is_err());
    assert!(Prepared::new(&[CAP; 2], &[X], &[], &[]).is_err());
    assert!(Prepared::new(&[CAP], &[X], &nested, &nested).is_err());
    assert!(Prepared::new(&[CAP], &[X], &nested, &[]).is_err());
    assert!(Prepared::new(&[Caps { plus: 0., ..CAP }], &[X], &[], &[]).is_err());
    assert!(Prepared::new(&[CAP], &[V([f64::NAN, 0., 0.])], &[], &[]).is_err());
    let m = Prepared::new(&[CAP], &[X], &[], &[]).unwrap();
    assert_eq!(
        m.evaluate_into(&[X], 1., 1., &mut []),
        Err(Error::LengthMismatch)
    );
    for x in [f64::NAN, f64::INFINITY, f64::MAX] {
        assert_eq!(m.limits(V([x, 0., 0.]), 2., 3.), Err(Error::Arithmetic));
    }
}
