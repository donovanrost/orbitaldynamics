//! A dated environmental arc drives sampled service and midpoint power.
#[path = "../../body_gravity_consumer/src/fixture.rs"]
mod fixture;
#[path = "../../earth_frame_consumer/src/publication.rs"]
mod publication;
mod resources;
#[path = "../../body_gravity_consumer/src/scenario.rs"]
mod scenario;
mod station;

use orbital_astro_numerical::{Cursor, History, ROW_BYTES, Settings};
use orbital_events_access::Anchor;
use orbital_trajectory::ephemeris::instant;
use std::time::Instant;

fn near(actual: f64, expected: f64, limit: f64) {
    assert!(
        (actual - expected).abs() <= limit,
        "{actual} vs {expected} (limit {limit})"
    );
}

fn numbers<const N: usize>(line: &str) -> [f64; N] {
    line.split(|c: char| c == ',' || c.is_whitespace())
        .filter(|s| !s.is_empty())
        .map(|s| s.parse().unwrap())
        .collect::<Vec<_>>()
        .try_into()
        .unwrap()
}

struct Case {
    bodies: &'static str,
    states: &'static str,
    frames: &'static str,
    events: &'static str,
    power: &'static str,
}

macro_rules! case {
    ($t:literal) => {
        Case {
            bodies: include_str!(concat!("../../body_gravity_consumer/src/", $t, ".txt")),
            states: include_str!(concat!("expected.", $t, ".csv")),
            frames: include_str!(concat!("frames.", $t)),
            events: include_str!(concat!("events.", $t)),
            power: include_str!(concat!("resources.", $t)),
        }
    };
}

fn verify(history: &History, case: &Case, events: &[f64; 15]) {
    assert_eq!(history.duration_s(), 6000.);
    assert!(history.at(6000_f64.next_up()).is_none());
    assert_eq!(case.states.lines().count(), 105);
    for line in case.states.lines() {
        let [t, x, y, z, u, v, w] = numbers(line);
        let s = history.at(t).unwrap();
        for (p, q) in s.position_km.into_iter().zip([x, y, z]) {
            near(p, q, 1e-6);
        }
        for (p, q) in s.velocity_km_s.into_iter().zip([u, v, w]) {
            near(p, q, 1e-9);
        }
    }
    // Solver breakpoints are evidence only. Neither mesh nor access is split here.
    let ends: Vec<_> = history
        .packed()
        .chunks_exact(ROW_BYTES)
        .map(|row| f64::from_le_bytes(row[8..16].try_into().unwrap()))
        .collect();
    assert_eq!(ends.len(), 107);
    let mut previous = 0.;
    for &contact in &events[8..12] {
        assert!(contact > previous);
        let matches: Vec<_> = ends
            .iter()
            .filter(|&&t| (t - contact).abs() <= 2e-6)
            .collect();
        assert_eq!(matches.len(), 1, "{contact}");
        previous = contact;
    }
    // Centred difference well inside a smooth sunlit segment.
    let [a, b, c] = [299.99, 300., 300.01].map(|t| history.at(t).unwrap());
    for j in 0..3 {
        near(
            (c.position_km[j] - a.position_km[j]) / 0.02,
            b.velocity_km_s[j],
            2e-9,
        );
    }
}

fn main() {
    publication::each(|start, earth, _| {
        let begin = Instant::now();
        let case = match start {
            0. => case!("0"),
            820497600. => case!("820497600"),
            _ => panic!("unexpected publication"),
        };
        let (sources, _) = fixture::read(case.bodies);
        let sun = &sources[0].0;
        assert_eq!(sun.metadata().lo, start);
        assert!(fixture::relative(301).geocentric().is_err());
        let plan = scenario::plan(&sources);
        let settings = Settings {
            max_step_s: 60.,
            retain_steps: 4096,
            ..Default::default()
        };
        let mut arc = Cursor::new(
            plan.bind(true).unwrap(),
            scenario::VEHICLE,
            start,
            6000.,
            settings,
            &[],
        )
        .unwrap();
        let anchors: Vec<_> = (0..=100)
            .map(|i| {
                let dt = f64::from(i) * 60.;
                let s = arc.sample(dt).unwrap();
                Anchor {
                    epoch: instant(start + dt).unwrap(),
                    position_km: s.position_km,
                    velocity_km_s: s.velocity_km_s,
                }
            })
            .collect();
        let integrated = Instant::now();
        let history = arc.history().unwrap();
        let events = numbers(case.events);
        verify(history, &case, &events);
        let stats = arc.stats();
        assert_eq!(
            (
                stats.accepted,
                stats.rejected,
                stats.initial_rhs,
                stats.stage_rhs,
                stats.dense_rhs
            ),
            (107, 0, 2, 1332, 348)
        );
        let sampled = Instant::now();
        station::frames(earth, &anchors, case.frames);
        let transformed = Instant::now();
        let service = station::search(earth, &anchors, history, &events);
        let searched = Instant::now();
        resources::run(start, history, sun, service, case.power, &events);
        println!(
            "TDB {start}, microseconds (including checks): arc {} dense {} frame {} search {} resources {} total {}",
            (integrated - begin).as_micros(),
            (sampled - integrated).as_micros(),
            (transformed - sampled).as_micros(),
            (searched - transformed).as_micros(),
            searched.elapsed().as_micros(),
            begin.elapsed().as_micros()
        );
    });
}

#[test]
fn both_publications() {
    main();
}
