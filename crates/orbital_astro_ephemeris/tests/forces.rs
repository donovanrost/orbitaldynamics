use orbital_astro_ephemeris::{
    third_body::{Body, Kernel, ThirdBody},
    *,
};
use orbital_trajectory::ephemeris::{Clock, Ephemeris, Epoch, Frame, Instant, OrbitError, Scale};

fn norm(v: V) -> f64 {
    orbital_trajectory::dot(v, v).sqrt()
}
fn distance(a: V, b: V) -> f64 {
    norm(std::array::from_fn(|i| a[i] - b[i]))
}

#[test]
fn decimal_direct_oracle() {
    let csv =
        include_str!("../../../packages/orbital_astro/test/fixtures/third_body/acceleration.csv");
    let mut rows = 0;
    for line in csv.lines().skip(1) {
        let (case, numbers) = line.split_once(',').unwrap();
        let [gm, sx, sy, sz, rx, ry, rz, ax, ay, az]: [f64; 10] = numbers
            .split(',')
            .map(|x| x.parse().unwrap())
            .collect::<Vec<_>>()
            .try_into()
            .unwrap();
        let (s, r, want) = ([sx, sy, sz], [rx, ry, rz], [ax, ay, az]);
        let a = Kernel::new(gm).unwrap().evaluate(s, r).unwrap();
        let error = distance(a, want);
        assert!(error <= 1e-14 * norm(want), "{case}: {error}");
        if case == "jupiter_barycenter_leo" {
            let d: V = std::array::from_fn(|i| s[i] - r[i]);
            let direct =
                std::array::from_fn(|i| gm * d[i] / norm(d).powi(3) - gm * s[i] / norm(s).powi(3));
            assert!(distance(direct, want) > 100. * error);
        }
        rows += 1;
    }
    assert_eq!(rows, 18);
}

#[test]
fn gradient() {
    let k = Kernel::new(132712440041.27942).unwrap();
    let s = [143000000., 39000000., -14800000.];
    let r = [6600., 1300., -1700.];
    // Python Decimal at 80 digits: differentiate the direct field,
    // GM * (3*d_i*d_j / |d|² - delta_ij) / |d|³, d = s - r.
    let expected = [
        [
            7.086715696152328e-14,
            3.027976621722185e-14,
            -1.1489846184932168e-14,
        ],
        [
            3.027976621722185e-14,
            -3.189900510892389e-14,
            -3.1336345902140526e-15,
        ],
        [
            -1.1489846184932168e-14,
            -3.1336345902140526e-15,
            -3.896815185259939e-14,
        ],
    ];
    let g = k.gradient(s, r).unwrap();
    for j in 0..3 {
        let eval = |delta| {
            let mut p = r;
            p[j] += delta;
            k.evaluate(s, p).unwrap()
        };
        let (a, b) = (eval(1.), eval(-1.));
        for i in 0..3 {
            assert!((g[i][j] - expected[i][j]).abs() < 1e-28);
            assert!((g[i][j] - (a[i] - b[i]) / 2.).abs() < 1e-24);
        }
    }
}

#[test]
fn domain_and_range() {
    let k = Kernel::new(1.).unwrap();
    let z = [0.; 3];
    assert_eq!(k.evaluate(z, z), Err(Error::Encounter));
    assert_eq!(k.evaluate(z, [1.; 3]), Err(Error::ZeroRange));
    assert_eq!(k.evaluate([1e200; 3], [1e200; 3]), Err(Error::NonFinite));
    for x in [1e-110, 1e110, 1e200] {
        assert_eq!(k.evaluate([x; 3], z), Err(Error::NonFinite));
    }
    for gm in [0., -1., f64::NAN, f64::INFINITY] {
        assert!(Kernel::new(gm).is_err())
    }
}

fn source(id: i64, lo: f64, value: V) -> Source {
    Source::new(
        Metadata {
            target: id,
            observer: 399,
            axes: Axes::Eme2000,
            identity: id.to_string(),
            lo,
            hi: lo + 2.,
            output: Output::Position,
        },
        vec![Piece {
            lo,
            hi: lo + 2.,
            include_lo: true,
            include_hi: true,
            chain: vec![Grid {
                init: lo,
                step: 2.,
                first: 0,
                records: vec![Record {
                    mid: lo + 1.,
                    radius: 1.,
                    position: vec![value],
                    velocity: None,
                }],
            }],
        }],
    )
    .unwrap()
}
fn body(source: &Source) -> Body<'_> {
    Body {
        source,
        gm: 1.,
        gm_source: "test",
    }
}

#[test]
fn shared_setup_and_direct_errors_have_different_priority() {
    let sun = source(10, 0., [1.; 3]);
    let moon = source(301, 1., [2.; 3]);
    let model = ThirdBody::new(vec![body(&sun), body(&moon)]).unwrap();
    assert!(ThirdBody::new(vec![body(&sun), body(&sun)]).is_err());
    assert!(ThirdBody::new(vec![]).is_err());
    let plan = StagePlan::new([&moon, &sun, &sun]).unwrap();
    assert_eq!(plan.slots(), 2);
    let conflict = source(10, 0., [8.; 3]);
    assert!(plan.bind_sun(&conflict).is_err());
    let bound = model.bind(&plan).unwrap();
    let mut buf = [[0.; 3]; 2];
    assert_eq!(model.acceleration(Tdb(0.), [1.; 3]), Err(Error::Encounter));
    assert!(matches!(
        plan.evaluate(Tdb(0.), &mut buf),
        Err(Error::Coverage { target: 301, .. })
    ));
    let other = StagePlan::new([&sun, &moon]).unwrap();
    let stage = other.evaluate(Tdb(1.), &mut buf).unwrap();
    assert_eq!(bound.acceleration(&stage, [0.; 3]), Err(Error::InvalidPlan));
    let stage = plan.evaluate(Tdb(1.), &mut buf).unwrap();
    assert_eq!(plan.bind_sun(&sun).unwrap().position(&stage), Ok([1.; 3]));
    assert!(plan.bind_sun(&moon).is_err());
    assert_eq!(
        bound.acceleration(&stage, [3.; 3]),
        model.acceleration(Tdb(1.), [3.; 3])
    );
}

#[test]
fn absolute_tdb_only() {
    let s = source(10, 820497600., [1.; 3]);
    let sun = s.sun().unwrap();
    let clock = Clock::J2000(Scale::Tdb);
    assert_eq!(sun.domain().bind(Frame::Eme2000, clock), Ok(()));
    assert_eq!(
        sun.domain().bind(Frame::Gcrf, clock),
        Err(OrbitError::Mismatch)
    );
    let at = Instant {
        sec: 820497601,
        fs: 0,
    };
    assert_eq!(
        sun.position_at(clock.split(at).unwrap())
            .unwrap()
            .position_km,
        [1.; 3]
    );
    assert_eq!(
        sun.position_at(Clock::J2000(Scale::Tt).split(at).unwrap()),
        Err(OrbitError::Mismatch)
    );
    assert!(matches!(
        sun.position_at(Epoch::native(1.).unwrap()),
        Err(OrbitError::OutsideSpan(_))
    ));
    assert!(matches!(
        sun.position_at(clock.split(Instant { fs: 1, ..at }).unwrap()),
        Err(OrbitError::Resolution(_))
    ));
}

#[test]
fn switch_surface_bits() {
    // Frozen from scalar Kernel.evaluate with r on the x axis.
    let k = Kernel::new(1.25).unwrap();
    for (r, bits) in [
        (4f64.next_down(), 0x3fae000000000001),
        (4., 0x3fae000000000000),
        (4f64.next_up(), 0x3fae000000000006),
        ((-8f64).next_down(), 0xbf8e000000000006),
        (-8., 0xbf8e000000000000),
        ((-8f64).next_up(), 0xbf8dfffffffffffc),
    ] {
        assert_eq!(
            k.evaluate([8., 0., 0.], [r, 0., 0.]).unwrap()[0].to_bits(),
            bits
        );
    }
}
