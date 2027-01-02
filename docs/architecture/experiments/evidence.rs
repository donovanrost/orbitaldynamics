//! Fault injection at the host comparison boundary. No production changes.
mod gravity;

use gravity::{Jet, MuKm3PerS2, PositionKm, acceleration, gravity};
use orbital_resources_projection::{Initial, Projection, Step};

const R: [f64; 3] = [6000., 3000., 2000.];
const MU: f64 = 398600.4418;

#[test]
fn check_derivative_and_detect_sign_error() {
    // Compare a seeded Cartesian column with the unit radial vector formulation.
    let seed = PositionKm([Jet(R[0], 1., 0.), Jet(R[1], 0., 0.), Jet(R[2], 0., 0.)]);
    let column = gravity(seed, MuKm3PerS2(Jet(MU, 0., 0.)))
        .unwrap()
        .0
        .map(|v| v.1);
    let u = R.map(|x| x / 7000.);
    let expected = [1., 0., 0.].map(|b| b * MU / 7000_f64.powi(3));
    let matches = |v: [f64; 3]| {
        (0..3).all(|i| {
            let reference = 3. * u[0] * u[i] * MU / 7000_f64.powi(3) - expected[i];
            (v[i] - reference).abs() <= 1e-19
        })
    };
    assert!(matches(column));
    let mut bad = column;
    bad[1] = -bad[1];
    assert!(!matches(bad));
}

#[test]
fn detect_incorrect_length_scale() {
    let input_metres = R.map(|x| x * 1000.);
    let check = |km| {
        let a = acceleration(PositionKm(km), MuKm3PerS2(MU)).unwrap().0;
        let reference = R.map(|x| -(MU / 49_000_000.) * (x / 7000.));
        a.iter()
            .zip(reference)
            .all(|(actual, expected)| (actual / expected - 1.).abs() <= 1e-14)
    };
    assert!(check(input_metres.map(|x| x / 1000.)));
    assert!(!check(input_metres));
}

#[derive(Debug, PartialEq, Eq)]
struct Receipt<'a> {
    build: &'a str,
    case: &'a str,
    events: Vec<(&'a str, u64)>,
    offered_bits: u64,
    stored_bits: u64,
}

fn replay(deliveries: usize) -> Receipt<'static> {
    let mut state = Projection::new(Initial {
        storage_used_mb: Some(250.),
        storage_capacity_mb: Some(1000.),
        ..Initial::default()
    })
    .unwrap();
    let mut events = Vec::new();
    for _ in 0..deliveries {
        let row = state
            .advance(Step {
                offered_mb: 15.,
                ..Step::default()
            })
            .unwrap();
        events.push(("grant", row.delivered_mb.to_bits()));
    }
    Receipt {
        build: env!("STUDY_BUILD"),
        case: "shortened",
        events,
        offered_bits: state.downlink_used_mb().to_bits(),
        stored_bits: state.storage_used_mb().unwrap().to_bits(),
    }
}

#[test]
fn detect_duplicate_service_and_wrong_build() {
    let calendar = include_str!("../../../examples/contested_schedule_consumer/src/calendar.txt");
    assert!(calendar.lines().any(|s| s == "store 250 1000 60 15"));
    assert!(
        calendar
            .lines()
            .any(|s| s == "case shortened 180 15 235 45")
    );
    let expected = Receipt {
        build: env!("STUDY_BUILD"),
        case: "shortened",
        events: vec![("grant", 15_f64.to_bits())],
        offered_bits: 15_f64.to_bits(),
        stored_bits: 235_f64.to_bits(),
    };
    assert_eq!(replay(1), expected);
    assert_eq!(replay(1), replay(1));
    let duplicate = replay(2);
    assert_eq!(
        f64::from_bits(duplicate.stored_bits) + f64::from_bits(duplicate.offered_bits),
        250.
    );
    assert_ne!(duplicate, expected);
    let mut stale = replay(1);
    stale.build = "other";
    assert_ne!(stale, expected);
}
