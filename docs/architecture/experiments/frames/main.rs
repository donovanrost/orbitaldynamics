mod fixtures;
use fixtures::*;
use frame_study::*;
use std::f64::consts::{FRAC_PI_2, TAU};

fn distance(a: V, b: V) -> f64 {
    (a - b).0.into_iter().map(f64::abs).fold(0., f64::max)
}

fn rz(angle: f64, V([x, y, z]): V) -> V {
    let (s, c) = angle.sin_cos();
    V([c * x - s * y, s * x + c * y, z])
}

// These paths use only positions, elapsed time and explicit axis conventions.
fn station_position(t: f64) -> V {
    let turns = 0.7790572732640 + 1.002_737_811_911_354_6 * ((t - 64.184) / 86400.);
    rz(TAU * turns, V([6378., 0.001 * t, 0.]))
}

fn sensor_position(t: f64) -> V {
    V([6800., -25. + 7.5 * t, 90. + 0.2 * t]) + rz(FRAC_PI_2 + RATE * t, LEVER)
}

fn derivative(p: fn(f64) -> V) -> V {
    let centered = |h: f64| (p(h) - p(-h)).scale(0.5 / h);
    (centered(0.5).scale(4.) - centered(1.)).scale(1. / 3.)
}

fn near(State(PointKm(p), VelocityKmPerS(v)): State, State(PointKm(q), VelocityKmPerS(u)): State) {
    assert!(
        distance(p, q) < 1e-10 && distance(v, u) < 1e-11,
        "{p:?} {q:?} {v:?} {u:?}"
    );
}

fn witness<S: Key, M: Key, D: Key>(
    name: &str,
    keys: (S, M, D),
    motions: (Motion, Motion),
    reference: fn(f64) -> V,
) {
    let (from, middle, to) = keys;
    let (first, last) = motions;
    let a = edge(from, middle, first);
    let b = edge(middle, to, last);
    let joined = a.then(b).unwrap();
    let x = At {
        frame: from,
        stamp: DATE,
        value: ZERO,
    };
    let y = joined.state(x).unwrap();
    near(y.value, b.state(a.state(x).unwrap()).unwrap().value);
    near(joined.inverse().unwrap().state(y).unwrap().value, ZERO);
    let State(PointKm(p), VelocityKmPerS(v)) = y.value;
    print!("ground {name}");
    for x in p.0.into_iter().chain(v.0) {
        print!(" {x:.17e}");
    }
    println!();
    let expected = reference(0.);
    let speed = derivative(reference);
    let residual = distance(v, speed);
    let omitted = distance(
        V(orbital_orientation::rotate(
            baseline(last).matrix,
            first.origin.velocity_km_s().0,
        )) + last.origin.velocity_km_s(),
        speed,
    );
    println!(
        "{name}: position {:?}, velocity {:?}, max error {:.3e} km/s, omitted {:.3e} km/s",
        p.0, v.0, residual, omitted
    );
    assert!(distance(p, expected) < 1e-10 && residual < 1e-10);
    assert!(omitted > 1e-5);
    // A physically incorrect sign can survive a round trip with the same bad model.
    let wrong = Motion {
        rate: TargetRateRadS(last.rate.0.scale(-1.)),
        ..last
    };
    let flipped = a.then(edge(middle, to, wrong)).unwrap();
    let bad = flipped.state(x).unwrap();
    near(flipped.inverse().unwrap().state(bad).unwrap().value, ZERO);
    assert!(distance(bad.value.velocity_km_s(), speed) > 1e-5);

    let point = joined
        .point(At {
            frame: from,
            stamp: DATE,
            value: PointKm(Z),
        })
        .unwrap()
        .value;
    let delta = joined
        .displacement(At {
            frame: from,
            stamp: DATE,
            value: DisplacementKm(Z),
        })
        .unwrap()
        .value;
    let ray = joined
        .vector(At {
            frame: from,
            stamp: DATE,
            value: FreeVector(Z),
        })
        .unwrap()
        .value;
    assert!(distance(point.0 - p, delta.0) < 1e-11);
    assert_eq!(ray.0, delta.0);
    if name == "sensor" {
        assert!(distance(ray.0, X.scale(-1.)) < 1e-13);
    }

    // Nonzero local positions and velocities exercise inverse origin transport.
    let moving = At {
        value: State(
            PointKm(V([0.01, -0.03, 0.002])),
            VelocityKmPerS(V([0.4, 0.1, -0.2])),
        ),
        ..x
    };
    let result = joined.state(moving).unwrap();
    near(
        joined.inverse().unwrap().state(result).unwrap().value,
        moving.value,
    );
    let mut check = moving.value;
    for m in [first, last] {
        let (r, v) = baseline(m).apply(check.position_km().0, check.velocity_km_s().0);
        check = State(
            PointKm(V(r) + m.origin.position_km()),
            VelocityKmPerS(V(v) + m.origin.velocity_km_s()),
        );
    }
    near(result.value, check);

    // A rotating first edge tests rate composition outside the two fixed mounts.
    let changing = edge(
        from,
        middle,
        Motion {
            rate: TargetRateRadS(Y.scale(0.02)),
            ..first
        },
    );
    let composed = changing.then(b).unwrap().state(moving).unwrap();
    near(
        composed.value,
        b.state(changing.state(moving).unwrap()).unwrap().value,
    );

    let later = Stamp {
        tai_fs: DATE.tai_fs + 1,
        ..DATE
    };
    assert_eq!(
        joined.state(At { stamp: later, ..x }).err(),
        Some(Error::Epoch)
    );
    let another = Transform::new(
        Path {
            from: middle,
            to,
            stamp: later,
        },
        last,
    )
    .unwrap();
    assert_eq!(a.then(another).err(), Some(Error::Epoch));
    assert_eq!(
        joined
            .state(At {
                stamp: Stamp {
                    context: 18,
                    ..DATE
                },
                ..x
            })
            .err(),
        Some(Error::Context)
    );
}

fn controls() {
    let (a, b) = orbit();
    let station = Frame(Origin(2), Axes(1));
    let fixed = Frame(Origin(1), Axes(1));
    let inertial = Frame(Origin(1), Axes(2));
    let first = edge(station, fixed, a);
    let second = edge(fixed, inertial, b);
    let request = Path {
        from: fixed,
        to: inertial,
        stamp: DATE,
    };
    assert!(second.bind(request).is_ok());
    assert_eq!(second.then(first).err(), Some(Error::Origin));
    assert_eq!(edge(fixed, fixed, b).bind(request).err(), Some(Error::Axes));
    assert_eq!(
        edge(station, inertial, b).bind(request).err(),
        Some(Error::Origin)
    );
    let swapped = Path {
        stamp: Stamp {
            tai_fs: DATE.tai_fs + 1,
            ..DATE
        },
        ..request
    };
    assert_eq!(second.bind(swapped).err(), Some(Error::Epoch));
    let state = At {
        frame: fixed,
        stamp: DATE,
        value: ZERO,
    };
    assert_eq!(
        second.inverse().unwrap().state(state).err(),
        Some(Error::Axes)
    );
    let wrong = At {
        frame: Frame(Station(8), Itrf),
        stamp: DATE,
        value: ZERO,
    };
    assert_eq!(
        edge(Frame(Station(7), Itrf), Frame(Earth, Itrf), a)
            .state(wrong)
            .err(),
        Some(Error::Origin)
    );
    let camera = Frame(Sensor(11), Payload);
    let (mount, body) = attitude();
    assert_eq!(
        edge(camera, Frame(Vehicle(1), Body), mount)
            .then(edge(Frame(Vehicle(2), Body), Frame(Earth, Gcrf), body))
            .err(),
        Some(Error::Origin)
    );
    let reflected = Motion {
        rows: [X, Y, Z.scale(-1.)],
        ..a
    };
    assert_eq!(
        Transform::new(request, reflected).err(),
        Some(Error::Rotation)
    );
    let invalid = Motion {
        rate: TargetRateRadS(V([0., f64::NAN, 0.])),
        ..b
    };
    assert_eq!(
        Transform::new(request, invalid).err(),
        Some(Error::NonFinite)
    );

    // The header agrees, but the coefficients were transposed. Only the witness sees it.
    let mislabeled = edge(
        fixed,
        inertial,
        Motion {
            rows: transpose(b.rows),
            ..b
        },
    )
    .bind(request)
    .unwrap();
    let actual = first
        .then(mislabeled)
        .unwrap()
        .state(At {
            frame: station,
            ..state
        })
        .unwrap();
    assert!(distance(actual.value.position_km(), station_position(0.)) > 1000.);
}

fn main() {
    let dynamic = |o, a| Frame(Origin(o), Axes(a));
    witness(
        "station",
        (
            Frame(ThisStation, Itrf),
            Frame(Earth, Itrf),
            Frame(Earth, Gcrf),
        ),
        orbit(),
        station_position,
    );
    witness(
        "station",
        (dynamic(2, 1), dynamic(1, 1), dynamic(1, 2)),
        orbit(),
        station_position,
    );
    witness(
        "station",
        (
            Frame(Station(7), Itrf),
            Frame(Earth, Itrf),
            Frame(Earth, Gcrf),
        ),
        orbit(),
        station_position,
    );
    witness(
        "sensor",
        (
            Frame(ThisSensor, Payload),
            Frame(ThisVehicle, Body),
            Frame(Earth, Gcrf),
        ),
        attitude(),
        sensor_position,
    );
    witness(
        "sensor",
        (dynamic(3, 3), dynamic(4, 4), dynamic(1, 2)),
        attitude(),
        sensor_position,
    );
    witness(
        "sensor",
        (
            Frame(Sensor(11), Payload),
            Frame(Vehicle(9), Body),
            Frame(Earth, Gcrf),
        ),
        attitude(),
        sensor_position,
    );
    controls();
}
