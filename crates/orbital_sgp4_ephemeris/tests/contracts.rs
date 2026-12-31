use orbital_orientation::{
    DailyRow, Days, Earth, Eop, Fixed, Grid, Leap, Leaps, OrientationError as Failure, Pole,
    Policy, Predicted, Rates, Records, Table,
};
use orbital_sgp4_ephemeris::{Gravity, MeanElements, Mode, Sgp4};
use orbital_trajectory::ephemeris::*;
use std::f64::consts::TAU;
const UTC: Clock = Clock::J2000(Scale::Utc);
fn label(sec: i64) -> Instant {
    Instant { sec, fs: 0 }
}
fn at(sec: i64) -> Epoch {
    UTC.split(label(sec)).unwrap()
}
fn near() -> MeanElements {
    MeanElements {
        bstar: 0.28098e-4,
        eccentricity: 0.1859667,
        argument_of_perigee_rad: 331.7664_f64.to_radians(),
        inclination_rad: 34.2682_f64.to_radians(),
        mean_anomaly_rad: 19.3264_f64.to_radians(),
        mean_motion_rad_per_min: 10.82419157 / (1440. / TAU),
        raan_rad: 348.7242_f64.to_radians(),
    }
}
fn orbit() -> Sgp4 {
    Sgp4::new(
        near(),
        label(0),
        Gravity::Wgs72,
        Mode::Improved,
        [label(-86400), label(172800)],
    )
    .unwrap()
}
fn daily<'a>(rows: &'a [DailyRow], leaps: &'a [Leap]) -> Earth<'a> {
    let pole = Pole {
        grid: Grid {
            first_tt_s: 0.,
            step_s: 86400.,
            samples: Records::new(&[[0.; 3]; 8]),
        },
        last_tt_s: 172800.,
        bias: [[0.; 3]; 3],
    };
    Earth {
        table: Table::new(pole, None, Some(Days::new(Records::new(rows)).unwrap())).unwrap(),
        leaps: Leaps::new(Records::new(leaps)).unwrap(),
        fixed: None,
        predicted: Predicted::Reject,
    }
}

#[test]
fn split_collisions_and_exact_limits() {
    let epoch = Instant {
        sec: 820929600,
        fs: 123_456_789_012_345,
    };
    let bound = |s| Instant {
        sec: epoch.sec + s,
        fs: epoch.fs,
    };
    let bounds = [bound(-120_000_000), bound(120_000_000)];
    let make = |span| Sgp4::new(near(), epoch, Gravity::Wgs72, Mode::Improved, span);
    let m = make(bounds).unwrap();
    for (i, dt) in [(0, -1e-9), (1, 1e-9)] {
        let mut outside = bounds;
        outside[i] = shifted(bounds[i], dt).unwrap();
        assert_eq!(bounds[i].project(), outside[i].project());
        assert!(make(outside).is_err());
        let bad = UTC.split(outside[i]).unwrap();
        assert_eq!(m.state_at(bad), Err(OrbitError::OutsideSpan(bad)));
        assert!(!matches!(
            m.state_at(UTC.split(bounds[i]).unwrap()),
            Err(OrbitError::OutsideSpan(_))
        ));
    }
    let sample = |dt| {
        let q = UTC.split(shifted(epoch, dt).unwrap()).unwrap();
        assert_eq!(q.coordinate_s(), epoch.project());
        let s = m.state_at(q).unwrap();
        assert_eq!(s.position.epoch, q);
        assert_eq!(s.position, m.position_at(q).unwrap());
        s.position.position_km
    };
    assert_ne!(sample(-0.5e-9), sample(0.5e-9));
    let wrong = Clock::J2000(Scale::Tai).split(epoch).unwrap();
    assert_eq!(m.position_at(wrong), Err(OrbitError::Mismatch));
}

#[test]
fn daily_coverage_and_missing_derivatives() {
    let m = orbit();
    let leaps = [Leap::new(0, 32).unwrap()];
    let row = |t, p| DailyRow::new(t, 32., -32., [0.; 2], [0.; 2], p);
    let rows = [
        row(
            0.,
            Policy {
                reject_interval: true,
                ..Policy::default()
            },
        ),
        row(
            86400.,
            Policy {
                reject_node: true,
                ..Policy::default()
            },
        ),
    ];
    let mut earth = daily(&rows, &leaps);
    let view = m.gcrf(&earth);
    assert!(view.position_at(at(0)).is_ok());
    assert_eq!(
        view.state_at(at(0)),
        Err(OrbitError::Frame(at(0), Failure::MissingRate(0)))
    );
    for (sec, reason) in [
        (-1, Failure::LeapCoverage),
        (1, Failure::PredictedInterval(0)),
        (86400, Failure::PredictedNode(1)),
        (86401, Failure::DayCoverage),
    ] {
        assert_eq!(
            view.position_at(at(sec)),
            Err(OrbitError::Frame(at(sec), reason))
        );
    }
    earth.predicted = Predicted::Accept;
    let view = m.gcrf(&earth);
    for q in [at(0), at(12345), at(86400)] {
        let p = view.position_at(q).unwrap();
        let s = view.state_at(q).unwrap();
        assert_eq!(
            p.position_km.map(f64::to_bits),
            s.position.position_km.map(f64::to_bits)
        );
    }
}

#[test]
fn calendar_transitions_and_pole_coverage() {
    let m = orbit();
    let rows = [
        DailyRow::new(0., 32., -32., [0.; 2], [0.; 2], Policy::default()),
        DailyRow::new(86400., 32., -32., [0.; 2], [0.; 2], Policy::default()),
    ];
    for after in [31, 33] {
        let leaps = [Leap::new(86400, after).unwrap(), Leap::new(0, 32).unwrap()];
        let mut earth = daily(&rows, &leaps);
        earth.fixed = Some(Fixed::civil(Eop::default(), Rates::default()));
        let view = m.gcrf(&earth);
        assert!(view.state_at(at(86400)).is_ok());
        if after == 31 {
            assert_eq!(
                view.state_at(at(86399)),
                Err(OrbitError::Frame(at(86399), Failure::CivilDiscontinuity))
            );
        } else {
            assert!(view.state_at(at(86399)).is_ok());
        }
        assert_eq!(
            view.position_at(at(172800)),
            Err(OrbitError::Frame(at(172800), Failure::PoleCoverage))
        );
    }
}

#[test]
fn decay_precedes_frame_failure() {
    // Vallado case 28872 at perigee, also exercised by the scalar ground API.
    let mean = MeanElements {
        bstar: 0.24476e-3,
        eccentricity: 0.0303955,
        argument_of_perigee_rad: 244.0492_f64.to_radians(),
        inclination_rad: 96.4736_f64.to_radians(),
        mean_anomaly_rad: 0.,
        mean_motion_rad_per_min: 16.46015938 / (1440. / TAU),
        raan_rad: 157.9986_f64.to_radians(),
    };
    let m = Sgp4::new(
        mean,
        label(0),
        Gravity::Wgs72,
        Mode::Improved,
        [label(-1800), label(1800)],
    )
    .unwrap();
    assert_eq!(m.epoch_status(), Some(orbital_sgp4_model::Error::Decayed));
    for t in [-1800, 1800] {
        assert!(m.state_at(at(t)).is_ok());
    }
    let rows = [
        DailyRow::new(0., 32., -32., [0.; 2], [0.; 2], Policy::default()),
        DailyRow::new(86400., 32., -32., [0.; 2], [0.; 2], Policy::default()),
    ];
    let earth = daily(&rows, &[]);
    assert_eq!(
        m.gcrf(&earth).state_at(at(0)),
        Err(OrbitError::Propagation(at(0), 6))
    );
}
