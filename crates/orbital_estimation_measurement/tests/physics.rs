use orbital_estimation_measurement::*;
const C: f64 = 299_792.458;
const STATE: State = [6900., 1200., 500., -1., 6., 3.];

fn site() -> Site {
    Site {
        origin: [6378., 0., 0.],
        velocity: [0.; 3],
        drift: None,
        east: [0., 1., 0.],
        north: [0., 0., 1.],
        up: [1., 0., 0.],
        omega: [0.; 3],
        axis: [0., 0., 1.],
        spin: 0.,
        min_sin: 0.,
        mu: 0.,
        j2: 0.,
        radius: 6378.,
        height: 0.,
        atmosphere: None,
        refraction: false,
    }
}
fn close(a: f64, b: f64, tol: f64) {
    assert!((a - b).abs() <= tol, "{a} versus {b} (limit {tol})")
}

#[test]
fn linear_motion_light_time_and_rate() {
    let s = site();
    // Collinear, constant speed, fixed station. At a ground tag the
    // bounce satisfies c*tau = x +/- v*tau, with two equal legs.
    let x = [7378., 0., 0., 6., 0., 0.];
    for tag in [Tag::Receive, Tag::Transmit] {
        for path in [
            Path::Downlink,
            Path::TwoWay(Scale::RoundTrip),
            Path::TwoWay(Scale::Half),
        ] {
            let at = Endpoint {
                receiver: &s,
                path,
                tag,
            };
            let (speed, factor) = match (tag, path) {
                (Tag::Transmit, Path::Downlink) => (C, 1.),
                (Tag::Receive, Path::TwoWay(Scale::RoundTrip)) => (C + 6., 2.),
                (Tag::Transmit, Path::TwoWay(Scale::RoundTrip)) => (C - 6., 2.),
                (Tag::Receive, _) => (C + 6., 1.),
                _ => (C - 6., 1.),
            };
            let p = at.evaluate(Kind::Range, x).unwrap();
            close(p.light_times[0][0], 1000. / speed, 3e-18);
            if !matches!(path, Path::Downlink) {
                close(p.light_times[0][1], 1000. / speed, 3e-18)
            }
            close(p.values[0], factor * 1000. * C / speed, 2e-12);
            close(
                at.evaluate(Kind::RangeRate, x).unwrap().values[0],
                factor * 6. * C / speed,
                5e-14,
            );
        }
    }
}
fn moving() -> Site {
    let mut s = site();
    s.mu = 398600.4418;
    s.j2 = 0.00108263;
    s.spin = 7.292115e-5;
    s.omega[2] = s.spin;
    s.velocity[1] = s.spin * s.origin[0];
    s.drift = Some([1e-7, 2e-7, -1e-7]);
    s.refraction = true;
    s.atmosphere = Some(Atmosphere {
        hydro: [[0.0012, 1e-13], [0.0029, 1e-12], [0.062, 2e-11]],
        wet: [[0.00058, 0.], [0.00145, 0.], [0.043, 0.]],
        height: 0.1,
        dry_delay: [2.3, 1e-6],
        wet_delay: [0.07, -1e-6],
    });
    s
}
#[test]
fn central_differences_with_drift_refraction_and_weather() {
    let s = moving();
    let mut other = s;
    other.origin[1] = 120.;
    for tag in [Tag::Receive, Tag::Transmit] {
        for path in [
            Path::Downlink,
            Path::TwoWay(Scale::Half),
            Path::ThreeWay(Scale::RoundTrip, &other),
        ] {
            let at = Endpoint {
                receiver: &s,
                path,
                tag,
            };
            for kind in [Kind::AzEl, Kind::RaDec, Kind::Range, Kind::RangeRate] {
                if tag == Tag::Transmit && matches!(kind, Kind::AzEl | Kind::RaDec) {
                    continue;
                }
                let p = at.evaluate(kind, STATE).unwrap();
                for j in 0..6 {
                    let h = if j < 3 { 0.001 } else { 0.0001 };
                    let mut a = STATE;
                    let mut b = STATE;
                    a[j] += h;
                    b[j] -= h;
                    let high = at.evaluate(kind, a).unwrap();
                    let low = at.evaluate(kind, b).unwrap();
                    for (i, row) in p.start.iter().enumerate() {
                        close(
                            row[j],
                            (high.values[i] - low.values[i]) / (2. * h),
                            1e-8 + row[j].abs() * 3e-7,
                        );
                    }
                    if kind == Kind::Range {
                        let z = integrated_rate((at, STATE), (at, STATE), 2.).unwrap();
                        let fd = (high.values[0] - low.values[0]) / (4. * h);
                        close(z.start[0][j], -fd, 1e-8);
                        close(z.end.unwrap()[0][j], fd, 1e-8);
                    }
                }
            }
        }
    }
}

#[test]
fn rotating_correlated_fix_and_translation() {
    let t = Transform {
        rotation: Kinematic {
            matrix: [[0., 1., 0.], [-1., 0., 0.], [0., 0., 1.]],
            omega: [0., 0., 0.5],
        },
        offset: Some([-4., 0., 0., 0., 0., 0.]),
    };
    let mut cov = std::array::from_fn(|i| std::array::from_fn(|j| if i == j { 1. } else { 0. }));
    cov[0][3] = 0.25;
    cov[3][0] = 0.25;
    let f = t.prepare([1., 2., 3., 4., 5., 6.], cov).unwrap();
    assert_eq!(f.observed, [-2., -1., 3., 4.5, -5., 6.]);
    assert_eq!(f.covariance[3][3], 1.25);
    assert_eq!(f.covariance[1][3], 0.5);
    assert_eq!(f.covariance[3][4], 0.125);
    assert_eq!(f.inverse[3], [-0.5, 0., 0., 0., -1., 0.]); // inverse rotation with velocity coupling
    cov[0][0] = 0.;
    assert_eq!(t.prepare(STATE, cov).unwrap_err(), Error::InvalidCovariance);
}
#[test]
fn exclusions_and_order() {
    let s = site();
    let at = Endpoint {
        receiver: &s,
        path: Path::Downlink,
        tag: Tag::Receive,
    };
    let mut x = STATE;
    x[..3].copy_from_slice(&s.origin);
    let model = Model::Station {
        kind: Kind::Range,
        at,
        observed: &[10.],
    };
    let row = |enabled, indices| Observation {
        enabled,
        indices,
        model,
        biases: &[0.25],
        periods: &[Some(50.)],
    };
    let rows = [
        row(false, &[9]),
        row(true, &[0]),
        row(true, &[1]),
        row(true, &[2]),
    ];
    let result = replay(&rows[..3], &[x, STATE]).unwrap();
    assert!(matches!(
        result[..],
        [
            Outcome::Disabled,
            Outcome::Invalid(Invalid::CoincidentStation),
            Outcome::Evaluated { .. }
        ]
    ));
    assert_eq!(
        replay(&rows, &[x, STATE]).unwrap_err(),
        (3, Error::MissingState)
    );
    assert_eq!(residual(5., 0., Some(10.)), Ok(-5.));
    assert_eq!(residual(0., 5., Some(10.)), Ok(5.));
    assert_eq!(
        at.evaluate(Kind::Range, [0.; 6]).unwrap_err(),
        Error::Overflow
    );
    assert_eq!(
        at.evaluate(Kind::Range, [1e200; 6]).unwrap_err(),
        Error::Overflow
    );
}

#[test]
fn frozen_ground_arc() {
    let text =
        include_str!("../../../packages/orbital_estimation/test/fixtures/measurement_arc.txt");
    let mut items = text.lines().filter(|line| line.starts_with("gnss_pv "));
    for line in text.lines().filter(|line| line.starts_with("state ")) {
        let read = |row: &str, skip| {
            row.split_whitespace()
                .skip(skip)
                .map(|x| f64::from_bits(u64::from_str_radix(x, 16).unwrap()))
                .collect::<Vec<_>>()
        };
        let st = read(line, 2);
        let data = read(items.next().unwrap(), 5);
        let rotation = Kinematic {
            matrix: std::array::from_fn(|i| st[6 + 3 * i..9 + 3 * i].try_into().unwrap()),
            omega: st[15..].try_into().unwrap(),
        };
        let t = Transform {
            rotation,
            offset: None,
        };
        let f = t
            .prepare::<6>(
                data[..6].try_into().unwrap(),
                std::array::from_fn(|i| data[6 + 6 * i..12 + 6 * i].try_into().unwrap()),
            )
            .unwrap();
        assert_eq!(f.observed, data[42..48]);
        assert_eq!(f.covariance.as_flattened(), &data[48..84]);
        assert_eq!(f.inverse.as_flattened(), &data[84..120]);
    }
}

#[test]
fn malformed_sites_and_signed_wrap() {
    let mut s = site();
    s.min_sin = f64::NAN;
    let at = Endpoint {
        receiver: &s,
        path: Path::Downlink,
        tag: Tag::Receive,
    };
    assert_eq!(
        at.evaluate(Kind::Range, STATE).unwrap_err(),
        Error::Malformed
    );
    assert_eq!(
        residual(-0., 0., Some(10.)).unwrap().to_bits(),
        (-0.0_f64).to_bits()
    );
    assert_eq!(residual(0., 1., Some(-1.)), Err(Error::Malformed));
}
