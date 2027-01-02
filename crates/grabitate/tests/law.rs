use grabitate::{
    Error::{Origin, Range},
    InvalidParameter, PointMass,
    Quantity::*,
};
use neurri::{Displacement, Position};
type V = [f64; 3];
const MU: f64 = 398_600.441_8;
fn mass(mu: f64) -> PointMass {
    PointMass::from_km3_per_s2(mu).unwrap()
}
fn position(r: V) -> Position {
    Position::from_km(r).unwrap()
}
fn direction(d: V) -> Displacement {
    Displacement::from_km(d).unwrap()
}
fn dot(a: V, b: V) -> f64 {
    a.into_iter().zip(b).map(|(x, y)| x * y).sum()
}
fn close(x: f64, y: f64, tol: f64) {
    assert!((x - y).abs() <= tol, "{x:e} vs {y:e}, limit {tol:e}");
}
fn bits(v: V) -> [u64; 3] {
    v.map(f64::to_bits)
}

#[test]
fn independent_radial_unit_vector_reference() {
    for r in [
        [6000., 3000., 2000.],
        [6000., 3000., 2002.],
        [7000., -1250., 800.],
        [-6000., 2100., -3500.],
        [0.0001, -0.0002, 0.0003],
        [0.006, 0.003, 0.002],
        [7000., -0., 0.],
    ] {
        let p = position(r);
        let m = mass(MU);
        let a = m.acceleration(p).unwrap().km_per_s2();
        let jac = m.position_jacobian(p).unwrap();
        let j = jac.per_s2();
        assert_eq!(bits(jac.acceleration().km_per_s2()), bits(a));
        let rho = r[0].hypot(r[1]).hypot(r[2]);
        let n = r.map(|x| x / rho);
        let g = MU / rho.powi(2);
        let k = g / rho;
        let transverse = [-n[1], n[0], 0.];
        close(j[0][0] + j[1][1] + j[2][2], 0., 3e-14 * k);
        for i in 0..3 {
            close(a[i], -g * n[i], 2e-14 * g);
            close(dot(j[i], n), 2. * k * n[i], 3e-14 * k);
            close(dot(j[i], transverse), -k * transverse[i], 3e-14 * k);
            for h in 0..3 {
                close(
                    j[i][h],
                    k * (3. * n[i] * n[h] - f64::from(i == h)),
                    3e-14 * k,
                );
                close(j[i][h], j[h][i], 3e-14 * k);
            }
        }
        for d in [r, [1., 0., 0.], [1., -2., 0.5], transverse] {
            let v = m.directional(p, direction(d)).unwrap();
            assert_eq!(bits(v.acceleration().km_per_s2()), bits(a));
            assert_eq!(bits(v.direction().km()), bits(d));
            let b = dot(n, d);
            let dd = dot(d, d);
            for i in 0..3 {
                let first = v.first_km_per_s2()[i];
                let second = v.second_km_per_s2()[i];
                close(first, k * (3. * n[i] * b - d[i]), 3e-14 * k * dd.sqrt());
                close(first, dot(j[i], d), 3e-14 * k * dd.sqrt());
                close(
                    second,
                    3. * k / rho * (2. * b * d[i] + n[i] * (dd - 5. * b * b)),
                    2e-13 * k * dd / rho,
                );
                if d == r {
                    close(first, -2. * a[i], 3e-14 * g);
                    close(second, 6. * a[i], 2e-13 * g);
                }
            }
        }
        assert_eq!(
            bits(m.acceleration(position(r.map(|x| -x))).unwrap().km_per_s2()),
            bits(a.map(|x| -x))
        );
        assert_eq!(
            bits(
                m.acceleration(position(r.map(|x| 2. * x)))
                    .unwrap()
                    .km_per_s2()
            ),
            bits(a.map(|x| x / 4.))
        );
    }
}

#[test]
fn coordinate_units_and_input_evidence() {
    let m = PointMass::from_m3_per_s2(398_600_441_800_000.).unwrap();
    assert_eq!(m.km3_per_s2().to_bits(), MU.to_bits());
    let r = [6000., 3000., 2000.];
    let p = Position::from_m(r.map(|x| x * 1000.)).unwrap();
    let j = m.position_jacobian(p).unwrap();
    assert_eq!(j, mass(MU).position_jacobian(position(r)).unwrap());
    let d = [1., -2., 0.5];
    let km = m.directional(p, direction(d)).unwrap();
    let metres = m.directional(p, Displacement::from_m(d).unwrap()).unwrap();
    for i in 0..3 {
        close(
            metres.first_km_per_s2()[i],
            km.first_km_per_s2()[i] * 1e-3,
            1e-22,
        );
        close(
            metres.second_km_per_s2()[i],
            km.second_km_per_s2()[i] * 1e-6,
            2e-28,
        );
        // Both output and position in metres. The Jacobian is unchanged.
        let si = r.map(|x| x * 1000.);
        let k = 398_600_441_800_000. / 7_000_000_f64.powi(3);
        close(j.acceleration().km_per_s2()[i] * 1000., -k * si[i], 2e-13);
        for h in 0..3 {
            close(
                j.per_s2()[i][h],
                k * (3. * si[i] * si[h] / 7_000_000_f64.powi(2) - f64::from(i == h)),
                3e-14 * k,
            );
        }
    }
    let p = position([-0., 1., 0.]);
    let v = m.directional(p, direction([-0., 0., -0.])).unwrap();
    assert_eq!(bits(v.direction().km()), bits([-0., 0., -0.]));
    assert_eq!(bits(v.acceleration().position().km()), bits(p.km()));
    assert_eq!(v.acceleration().model(), m);
    assert_eq!(bits(v.acceleration().km_per_s2()), bits([0., -MU, -0.]));
    assert_eq!(v.first_km_per_s2(), [0.; 3]);
    assert_eq!(v.second_km_per_s2(), [0.; 3]);
}

#[test]
fn parameter_and_value_limits() {
    for mu in [0., -0., -1., f64::NAN, f64::INFINITY, f64::from_bits(1)] {
        assert_eq!(PointMass::from_km3_per_s2(mu), Err(InvalidParameter));
    }
    assert_eq!(
        PointMass::from_m3_per_s2(f64::MIN_POSITIVE),
        Err(InvalidParameter)
    );
    for r in [[0.; 3], [-0., 0., -0.]] {
        let p = position(r);
        assert_eq!(mass(1.).acceleration(p), Err(Origin));
        assert_eq!(mass(1.).position_jacobian(p), Err(Origin));
        assert_eq!(mass(1.).directional(p, direction([0.; 3])), Err(Origin));
    }
    let eval = |mu, x| mass(mu).acceleration(position([x, 0., 0.]));
    for (mu, x) in [
        (1., 1e-200),
        (1., 2.8e-103),
        (10., 5.65e102),
        (1., 4e102),
        (10., 3e-103),
        (1., f64::MAX),
    ] {
        assert_eq!(eval(mu, x), Err(Range(Acceleration)));
    }
    for (mu, x) in [(1., 2.82e-103), (10., 5.64e102), (1., 3e102), (1., 3e-103)] {
        eval(mu, x).unwrap();
    }
    mass(MU)
        .acceleration(position([7000., 1e-300, 0.]))
        .unwrap();
}

#[test]
fn unavailable_derivatives_are_not_zeros() {
    let x = |r| position([r, 0., 0.]);
    for (mu, r) in [(1e308, 1.), (1e20, 1e90)] {
        mass(mu).acceleration(x(r)).unwrap();
        assert_eq!(mass(mu).position_jacobian(x(r)), Err(Range(Jacobian)));
    }
    for (mu, r, d, reason) in [
        (MU, 7000., 1e-200, DirectionalFirst),
        (MU, 7000., 1e200, DirectionalFirst),
        (1e20, 1e90, 1e30, DirectionalFirst),
        (1e20, 1e90, 1e40, DirectionalSecond),
        (1e-150, 1e-50, 1e-140, DirectionalSecond),
        (1., 1., 1e154, DirectionalSecond),
        (1., 1e10, 1e-150, DirectionalSecond),
    ] {
        mass(mu).acceleration(x(r)).unwrap();
        assert_eq!(
            mass(mu).directional(x(r), direction([d, 0., 0.])),
            Err(Range(reason))
        );
    }
}
