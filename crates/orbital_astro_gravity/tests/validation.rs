use orbital_astro_gravity::{
    packed::{self, Layout},
    Coefficients, Error, Field, Outputs,
};

const SOURCE: Coefficients<'static> = Coefficients {
    degree: 0,
    order: 0,
    mu_km3_s2: 1.,
    radius_km: 1.,
    pairs: &[[1., 0.]],
};
const R: [f64; 3] = [2., 0., 0.];

fn rejected(source: Coefficients<'_>, error: Error) {
    assert_eq!(Field::prepare(source, Outputs::Both).err(), Some(error));
}

#[test]
fn dimensions_before_arithmetic() {
    for degree in [361, usize::MAX] {
        rejected(Coefficients { degree, ..SOURCE }, Error::Degree);
    }
    rejected(
        Coefficients {
            order: usize::MAX,
            ..SOURCE
        },
        Error::Order,
    );
    for pairs in [&[][..], &[[0.; 2]; 2]] {
        rejected(
            Coefficients { pairs, ..SOURCE },
            Error::Length {
                expected: 1,
                actual: pairs.len(),
            },
        );
    }
    for l in [Layout::Acceleration, Layout::Partials] {
        assert_eq!(l.packed_len(usize::MAX, usize::MAX), Err(Error::Degree));
        assert_eq!(l.packed_len(363, 0), Err(Error::Degree));
        assert_eq!(l.packed_len(362, usize::MAX), Err(Error::Order));
    }
    assert_eq!(Layout::Partials.packed_len(362, 362), Ok(9_516_408));
    assert_eq!(
        packed::partials(&[], usize::MAX, 0, 0., [0.; 3]),
        Err(Error::Degree)
    );
    assert_eq!(
        packed::acceleration(&[], 0, 1, 0., [0.; 3]),
        Err(Error::Order)
    );
}

#[test]
fn invalid_sources() {
    for v in [0., -1., f64::INFINITY, f64::NEG_INFINITY, f64::NAN] {
        rejected(
            Coefficients {
                mu_km3_s2: v,
                ..SOURCE
            },
            Error::Constant,
        );
        rejected(
            Coefficients {
                radius_km: v,
                ..SOURCE
            },
            Error::Constant,
        );
        assert_eq!(
            packed::acceleration(&[0; 72], 0, 0, v, R),
            Err(Error::Constant)
        );
    }
    for pair in [[f64::NAN, 0.], [0., f64::INFINITY], [0., 1.]] {
        rejected(
            Coefficients {
                pairs: &[pair],
                ..SOURCE
            },
            Error::Coefficient,
        );
    }
    rejected(
        Coefficients {
            degree: 1,
            pairs: &[[1., 0.], [0.; 2], [1., 0.]],
            ..SOURCE
        },
        Error::Coefficient,
    );
    rejected(
        Coefficients {
            radius_km: 1e-150,
            ..SOURCE
        },
        Error::Constant,
    );
    rejected(
        Coefficients {
            mu_km3_s2: f64::MAX,
            pairs: &[[10., 0.]],
            ..SOURCE
        },
        Error::NonFinite,
    );
}

#[test]
fn unaligned_words_and_exact_lengths() {
    let expected = Layout::Acceleration.packed_len(0, 0).unwrap();
    for actual in [expected - 8, expected - 1, expected + 1, expected + 8] {
        assert_eq!(
            packed::acceleration(&vec![0; actual], 0, 0, 1., R),
            Err(Error::Length { expected, actual })
        );
    }
    let mut data = vec![0; expected + 1];
    let bytes = &mut data[1..];
    bytes[24..32].copy_from_slice(&2.0_f64.to_ne_bytes());
    assert_eq!(packed::acceleration(bytes, 0, 0, 1., R), Ok([1., 0., 0.]));
    bytes[24..32].copy_from_slice(&f64::NAN.to_ne_bytes());
    assert_eq!(
        packed::acceleration(bytes, 0, 0, 1., R),
        Err(Error::NonFinite)
    );
}

#[test]
fn positions_and_layouts() {
    let a = Field::prepare(SOURCE, Outputs::Acceleration).unwrap();
    let p = Field::prepare(SOURCE, Outputs::Partials).unwrap();
    assert_eq!(a.partials(R), Err(Error::MissingLayout));
    assert_eq!(p.acceleration(R), Err(Error::MissingLayout));
    assert_eq!(
        a.acceleration(R).unwrap(),
        p.partials(R).unwrap().acceleration
    );
    for x in [
        0.,
        f64::NAN,
        f64::INFINITY,
        f64::NEG_INFINITY,
        f64::MAX,
        1e-300,
    ] {
        let r = [x, 0., 0.];
        assert_eq!(a.acceleration(r), Err(Error::Position));
        assert_eq!(p.partials(r), Err(Error::Position));
    }
    assert_eq!(p.partials([1e-120, 0., 0.]), Err(Error::NonFinite));
}
