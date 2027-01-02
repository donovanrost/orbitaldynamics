use orbital_foundation_neurri::{AngularVelocity, Displacement, Error, Position, Velocity};

type Vector = [f64; 3];
type RoundTrip = fn(Vector) -> Result<Vector, Error>;

const CANONICAL: [RoundTrip; 4] = [
    |v| Position::from_km(v).map(Position::km),
    |v| Displacement::from_km(v).map(Displacement::km),
    |v| Velocity::from_km_per_s(v).map(Velocity::km_per_s),
    |v| AngularVelocity::from_rad_per_s(v).map(AngularVelocity::rad_per_s),
];
const METRES: [RoundTrip; 3] = [
    |v| Position::from_m(v).map(Position::km),
    |v| Displacement::from_m(v).map(Displacement::km),
    |v| Velocity::from_m_per_s(v).map(Velocity::km_per_s),
];

fn bits(v: Vector) -> [u64; 3] {
    v.map(f64::to_bits)
}

#[test]
fn canonical_bits_survive() {
    for admit in CANONICAL {
        for sign in [-1., 1.] {
            for x in [
                f64::MAX,
                f64::MIN_POSITIVE,
                f64::MIN_POSITIVE.next_down(),
                f64::from_bits(1),
            ] {
                let v = [sign * x; 3];
                assert_eq!(bits(admit(v).unwrap()), bits(v));
            }
        }
    }
}

#[test]
fn signed_zero_and_nonfinite_components() {
    for admit in CANONICAL.into_iter().chain(METRES) {
        for v in [[0., -0., 0.], [-0., 0., -0.]] {
            assert_eq!(bits(admit(v).unwrap()), bits(v));
        }
        for component in 0..3 {
            for invalid in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
                let mut v = [1.; 3];
                v[component..].fill(invalid);
                assert_eq!(admit(v), Err(Error::NonFinite { component }));
            }
        }
    }
}

#[test]
fn equivalent_units_round_once() {
    const SITE: Result<Position, Error> = Position::from_m([6_378_137., 62.5, -9.]);
    let expected = Position::from_km([6378.137, 0.0625, -0.009]).unwrap().km();
    assert_eq!(bits(SITE.unwrap().km()), bits(expected));
    assert_ne!(-9. * 0.001, expected[2]);
    for admit in METRES {
        assert_eq!(
            bits(admit([6_378_137., 62.5, -9.]).unwrap()),
            bits(expected)
        );
    }
    let speed = Velocity::from_m_per_s([-7500., 1., -0.]).unwrap();
    let canonical = Velocity::from_km_per_s([-7.5, 0.001, -0.]).unwrap();
    assert_eq!(bits(speed.km_per_s()), bits(canonical.km_per_s()));
}

#[test]
fn conversion_limits_and_first_error() {
    let min = f64::MIN_POSITIVE;
    let threshold = 1000. * min;
    for admit in METRES {
        for sign in [-1., 1.] {
            let v = [threshold, threshold.next_up(), f64::MAX].map(|x| x * sign);
            let expected = [min, min.next_up(), 1.7976931348623156e305].map(|x| x * sign);
            assert_eq!(bits(admit(v).unwrap()), bits(expected));
            for x in [threshold.next_down(), min, f64::from_bits(1)] {
                for component in 0..3 {
                    let mut v = [1.; 3];
                    v[component] = sign * x;
                    v[component + 1..].fill(f64::NAN);
                    assert_eq!(admit(v), Err(Error::Underflow { component }));
                }
            }
            assert_eq!(
                admit([1., f64::INFINITY, sign * min]),
                Err(Error::NonFinite { component: 1 })
            );
        }
    }
}
