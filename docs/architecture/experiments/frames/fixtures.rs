use frame_study::*;
use orbital_attitude_slew::{Q, Quaternion, attitude_for};
use orbital_orientation::{self as earth, Kinematic};
use orbital_trajectory::ephemeris::{Clock, Instant, Scale};

pub const X: V = V([1., 0., 0.]);
pub const Y: V = V([0., 1., 0.]);
pub const Z: V = V([0., 0., 1.]);
pub const ZERO: State = State(PointKm(V::ZERO), VelocityKmPerS(V::ZERO));
pub const DATE: Stamp = Stamp {
    tai_fs: -32_184_000_000_000_000,
    context: 17,
};
pub const SITE: State = State(
    PointKm(V([6378., 0., 0.])),
    VelocityKmPerS(V([0., 0.001, 0.])),
);
pub const BUS: State = State(
    PointKm(V([6800., -25., 90.])),
    VelocityKmPerS(V([0., 7.5, 0.2])),
);
pub const LEVER: V = V([0.002, 0.001, 0.003]);
pub const RATE: f64 = 0.03;

pub fn orbit() -> (Motion, Motion) {
    // Synthetic zero pole grid, fixed UT1=UTC and DAT=32 s at TT noon.
    let samples = [[0.; 3]; 13];
    let pole = earth::Pole {
        grid: earth::Grid {
            first_tt_s: -400.,
            step_s: 100.,
            samples: earth::Records::new(&samples),
        },
        last_tt_s: 300.,
        bias: [X.0, Y.0, Z.0],
    };
    let table = earth::Table::new(pole, None, None).unwrap();
    let leaps = earth::Leaps::new(earth::Records::new(&[])).unwrap();
    let fixed = earth::Fixed {
        eop: earth::Eop::default(),
        rates: earth::Rates::default(),
        tai_minus_utc_s: Some(32),
    };
    let clock = Clock::J2000(Scale::Tai);
    let query = clock
        .split(Instant {
            sec: -33,
            fs: 816_000_000_000_000,
        })
        .unwrap();
    let label = query.dated(clock).unwrap();
    assert_eq!(
        DATE.tai_fs,
        i128::from(label.sec) * 1_000_000_000_000_000 + i128::from(label.fs)
    );
    let time = table
        .resolve_state(
            earth::Epoch {
                label,
                scale: Scale::Tai,
            },
            Some(fixed),
            &leaps,
            earth::Predicted::Reject,
        )
        .unwrap();
    let edge = table
        .kinematic(
            time,
            earth::Axes::Gcrf,
            earth::Direction::Inverse,
            earth::Order::Prepared,
        )
        .unwrap();
    (
        Motion {
            origin: SITE,
            rows: [X, Y, Z],
            rate: TargetRateRadS(V::ZERO),
        },
        Motion {
            origin: ZERO,
            rows: edge.matrix.map(V),
            rate: TargetRateRadS(V(edge.omega)),
        },
    )
}

fn columns(q: Q) -> [V; 3] {
    transpose([X, Y, Z].map(|axis| q.rotate(axis)))
}

pub fn attitude() -> (Motion, Motion) {
    // Body to payload is active +90 degrees around x. The ray goes the other way.
    let s = std::f64::consts::FRAC_1_SQRT_2;
    let mount = Q::checked(Quaternion([s, s, 0., 0.])).unwrap();
    let body = attitude_for(X.scale(-1.), Y, mount).unwrap();
    let ray = mount.conjugate().rotate(Z);
    assert!((body.rotate(ray) + X).dot(body.rotate(ray) + X) < 1e-26);
    // Positive spatial rotation of the body gives a negative target-axis frame rate.
    (
        Motion {
            origin: State(PointKm(LEVER), VelocityKmPerS(V::ZERO)),
            rows: columns(mount.conjugate()),
            rate: TargetRateRadS(V::ZERO),
        },
        Motion {
            origin: BUS,
            rows: columns(body),
            rate: TargetRateRadS(Z.scale(-RATE)),
        },
    )
}

pub fn baseline(m: Motion) -> Kinematic {
    let TargetRateRadS(rate) = m.rate;
    Kinematic {
        matrix: m.rows.map(|v| v.0),
        omega: rate.0,
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Earth;
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Gcrf;
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Itrf;
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Body;
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Payload;
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Origin(pub u32);
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Axes(pub u32);
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Station(pub u32);
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Vehicle(pub u32);
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Sensor(pub u32);
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct ThisStation;
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct ThisVehicle;
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct ThisSensor;

pub fn edge<S: Key, D: Key>(from: S, to: D, motion: Motion) -> Transform<S, D> {
    Transform::new(
        Path {
            from,
            to,
            stamp: DATE,
        },
        motion,
    )
    .unwrap()
}
