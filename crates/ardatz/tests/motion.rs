use ardatz::*;
use denbora::Tai;
use neurri::{AngularVelocity, Displacement, Position, Velocity};
use orbital_foundation_rotation::{Quaternion, UnitQuaternion};
use std::f64::consts::FRAC_1_SQRT_2 as S;

const ZERO: [f64; 3] = [0.; 3];
const ID: [f64; 4] = [1., 0., 0., 0.];
const Z90: [f64; 4] = [S, 0., 0., S];

fn stamp() -> Stamp {
    Stamp {
        epoch: Tai::new(536_500_800, 1).unwrap(),
        context: Context(17),
    }
}
fn at<F, T>(frame: F, value: T) -> At<F, T> {
    At {
        frame,
        stamp: stamp(),
        value,
    }
}
fn state(p: [f64; 3], v: [f64; 3]) -> State {
    State {
        position: Position::from_km(p).unwrap(),
        velocity: Velocity::from_km_per_s(v).unwrap(),
    }
}
fn motion(q: [f64; 4], rate: [f64; 3], origin: State) -> Motion {
    Motion {
        attitude: UnitQuaternion::checked(Quaternion(q)).unwrap(),
        target_rate: AngularVelocity::from_rad_per_s(rate).unwrap(),
        origin,
    }
}
fn near(a: [f64; 3], b: [f64; 3], limit: f64) {
    for (x, y) in a.into_iter().zip(b) {
        assert!((x - y).abs() < limit, "{a:?} vs {b:?}");
    }
}
fn compare(a: State, b: State) {
    near(a.position.km(), b.position.km(), 1e-10);
    near(a.velocity.km_per_s(), b.velocity.km_per_s(), 1e-11);
}

#[test]
fn translated_quarter_turn() {
    let local = Frame(Station(7), Itrf);
    let space = Frame(EarthCentre, Gcrf);
    let edge = Transform::new(
        local,
        space,
        stamp(),
        motion(Z90, [0., 0., -2.], state([10., 20., 30.], [1., 2., 3.])),
    );
    let x = state([1., 0., 0.], [0., 4., 0.]);
    let y = edge.state(at(local, x)).unwrap();
    assert_eq!((y.frame, y.stamp), (space, stamp()));
    compare(y.value, state([10., 21., 30.], [-5., 2., 3.]));
    assert_eq!(
        edge.point(at(local, x.position)).unwrap().value,
        y.value.position
    );
    let d = Displacement::from_km(x.position.km()).unwrap();
    near(
        edge.displacement(at(local, d)).unwrap().value.km(),
        [0., 1., 0.],
        1e-14,
    );
    compare(edge.inverse().unwrap().state(y).unwrap().value, x);
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Instrument(u64);
impl Axes for Instrument {}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Vehicle;
impl Origin for Vehicle {}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Aperture;
impl Origin for Aperture {}

#[test]
fn spinning_bus_and_mounted_sensor() {
    let sensor = Frame(Aperture, Instrument(1));
    let body = Frame(Vehicle, Instrument(2));
    let space = Frame(EarthCentre, Gcrf);
    // Invert the +90 degree body-to-payload mount about x.
    let mount = motion([S, -S, 0., 0.], ZERO, state([0.002, 0.001, 0.003], ZERO));
    let bus = motion(
        Z90,
        [0., 0., -0.03],
        state([6800., -25., 90.], [0., 7.5, 0.2]),
    );
    let first = Transform::new(sensor, body, stamp(), mount);
    let second = Transform::new(body, space, stamp(), bus);
    let path = first.then(second).unwrap();
    let ray = Displacement::from_m([0., 0., 1.]).unwrap();
    near(
        path.displacement(at(sensor, ray)).unwrap().value.km(),
        [-0.001, 0., 0.],
        1e-16,
    );
    let y = path.state(at(sensor, state(ZERO, ZERO))).unwrap().value;
    // Independent rigid lever trajectory, with a positive spatial spin.
    let position = |t: f64| {
        let (s, c) = (0.03 * t).sin_cos();
        [
            6800. - 0.002 * s - 0.001 * c,
            -25. + 7.5 * t + 0.002 * c - 0.001 * s,
            90.003 + 0.2 * t,
        ]
    };
    near(y.position.km(), position(0.), 1e-10);
    let slope = |h: f64, i: usize| (position(h)[i] - position(-h)[i]) / (2. * h);
    near(
        y.velocity.km_per_s(),
        std::array::from_fn(|i| (4. * slope(0.5, i) - slope(1., i)) / 3.),
        1e-10,
    );

    // A moving mount gives two nonparallel rates and noncommuting rotations.
    let moving = Motion {
        target_rate: AngularVelocity::from_rad_per_s([0.1, 0., 0.]).unwrap(),
        ..mount
    };
    let first = Transform::new(sensor, body, stamp(), moving);
    let x = at(sensor, state([0.5, -1., 2.], [0.1, 0.2, -0.3]));
    let joined = first.then(second).unwrap();
    let out = joined.state(x).unwrap();
    compare(
        out.value,
        second.state(first.state(x).unwrap()).unwrap().value,
    );
    compare(joined.inverse().unwrap().state(out).unwrap().value, x.value);
}

#[test]
fn identity_at_every_boundary() {
    let frame = Frame(Station(7), Instrument(3));
    let end = Frame(EarthCentre, Gcrf);
    let x = state(ZERO, ZERO);
    let m = motion(ID, ZERO, x);
    let edge = Transform::new(frame, end, stamp(), m);
    let back = edge.inverse().unwrap();
    assert_eq!(edge.bind(frame, end, stamp()), Ok(edge));
    for (f, s, error) in [
        (Frame(Station(8), Instrument(3)), stamp(), Error::Origin),
        (Frame(Station(7), Instrument(4)), stamp(), Error::Axes),
        (
            frame,
            Stamp {
                epoch: Tai::new(536_500_800, 2).unwrap(),
                ..stamp()
            },
            Error::Epoch,
        ),
        (
            frame,
            Stamp {
                context: Context(18),
                ..stamp()
            },
            Error::Context,
        ),
    ] {
        assert_eq!(edge.bind(f, end, s), Err(error));
        assert_eq!(back.bind(end, f, s), Err(error));
        assert_eq!(
            edge.state(At {
                frame: f,
                stamp: s,
                value: x
            }),
            Err(error)
        );
        assert_eq!(
            edge.point(At {
                frame: f,
                stamp: s,
                value: x.position
            }),
            Err(error)
        );
        assert_eq!(
            edge.displacement(At {
                frame: f,
                stamp: s,
                value: Displacement::from_km(ZERO).unwrap()
            }),
            Err(error)
        );
        assert_eq!(back.then(Transform::new(f, end, s, m)), Err(error));
    }
}

#[test]
fn invalid_rotation_and_computed_components() {
    for w in [0., 2., f64::NAN, f64::INFINITY] {
        assert!(UnitQuaternion::checked(Quaternion([w, 0., 0., 0.])).is_none());
    }
    let frame = Frame(EarthCentre, Gcrf);
    let edge = |m| Transform::new(frame, frame, stamp(), m);
    let drifting = edge(motion([1. + 8e-13, 0., 0., 0.], ZERO, state(ZERO, ZERO)));
    assert_eq!(drifting.then(drifting), Err(Error::Rotation));
    let overflow = |component| Error::Quantity(neurri::Error::NonFinite { component });
    let huge = state([0., f64::MAX, 0.], ZERO);
    let translate = edge(motion(ID, ZERO, huge));
    assert_eq!(translate.point(at(frame, huge.position)), Err(overflow(1)));
    assert_eq!(translate.then(translate), Err(overflow(1)));
    let spin = edge(motion(ID, [2., 0., 0.], huge));
    assert_eq!(
        spin.state(at(frame, state([0., f64::MAX / 2. + 1e300, 0.], ZERO))),
        Err(overflow(1))
    );
    assert_eq!(
        edge(motion(ID, [2., 0., 0.], state(ZERO, ZERO))).state(at(frame, huge)),
        Err(overflow(2))
    );
    let rate = edge(motion(ID, [0., f64::MAX, 0.], state(ZERO, ZERO)));
    assert_eq!(rate.then(rate), Err(overflow(1)));
}
