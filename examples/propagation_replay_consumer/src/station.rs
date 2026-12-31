use super::{near, numbers, scenario::CLOCK};
use orbital_astro_numerical::{EarthView, History};
use orbital_events_access::{
    Access, Anchor, Anchors, Controls, Frame, Limits, Orientation, Refinement, Site,
};
use orbital_orientation::{Axes, Direction, Earth, Epoch, Order, Scale};
use orbital_trajectory::ephemeris::Ephemeris;
use std::ops::RangeInclusive;

pub fn frames(earth: &Earth<'_>, anchors: &[Anchor], reference: &str) {
    assert_eq!(anchors.len(), reference.lines().count());
    for (a, line) in anchors.iter().zip(reference.lines()) {
        let resolved = earth
            .resolve_state(Epoch {
                label: a.epoch,
                scale: Scale::Tdb,
            })
            .unwrap();
        let transform = |d| {
            earth
                .table
                .kinematic(resolved, Axes::Eme2000, d, Order::Prepared)
                .unwrap()
        };
        let (r, v) = transform(Direction::Forward).apply(a.position_km, a.velocity_km_s);
        let (p, u) = transform(Direction::Inverse).apply(r, v);
        let expected = numbers::<6>(line);
        for j in 0..3 {
            near(r[j], expected[j], 2e-8);
            near(v[j], expected[j + 3], 2e-11);
            near(p[j], a.position_km[j], 1e-9);
            near(u[j], a.velocity_km_s[j], 1e-12);
        }
    }
}

pub fn search(
    earth: &Earth<'_>,
    rows: &[Anchor],
    history: &History,
    e: &[f64; 15],
) -> RangeInclusive<usize> {
    let start = rows[0].epoch.project();
    let anchors = Anchors::new(rows, Frame::Eme2000, CLOCK).unwrap();
    let view = EarthView::eme2000(history, rows[0].epoch, Scale::Tdb).unwrap();
    let span = view.domain().span;
    let orientation = || Orientation::Eop {
        earth,
        scale: Scale::Tdb,
    };
    let access = Access::new(&anchors, orientation()).unwrap();
    let dense = Access::new(&view, orientation()).unwrap();
    let controls = Controls {
        step_s: 60.,
        limits: Limits {
            tolerance_s: 1e-6,
            max_iterations: 64,
        },
        max_evaluations: 100000,
        value_tolerance_deg: 1e-9,
    };
    let mut ground = access.ground_grid(controls).unwrap();
    let mut physical = dense.grid([span.start, span.end], controls).unwrap();
    let site = |lat| Site::geodetic(lat, 0., 0., 6378.137, 1. / 298.257223563, 0.).unwrap();
    let polar = site(80.);
    assert!(
        access
            .sample_windows(polar, Refinement::Linear)
            .unwrap()
            .runs
            .is_empty()
    );
    for empty in [
        ground.ground_search(polar).unwrap(),
        physical.ground_search(polar).unwrap(),
    ] {
        assert!(empty.windows.is_empty() && empty.events.is_empty() && empty.issues.is_empty());
    }
    let station = site(0.);
    let sampled = access.sample_windows(station, Refinement::Linear).unwrap();
    let [run] = sampled.runs.as_slice() else {
        panic!("expected one Greenwich pass")
    };
    assert_eq!([run.first as f64, run.last as f64], [e[0], e[1]]);
    let linear = [
        run.rise.unwrap().time_s - start,
        run.set.unwrap().time_s - start,
    ];
    let a = ground.ground_search(station).unwrap();
    let b = physical.ground_search(station).unwrap();
    for report in [&a, &b] {
        assert!(report.issues.is_empty());
        assert_eq!(report.windows.len(), 1);
        assert_eq!(report.events.len(), 2);
    }
    for i in 0..2 {
        let x = a.events[i];
        let y = b.events[i];
        assert_eq!(x.direction, y.direction);
        near(linear[i], e[2 + i], 1e-3);
        near(x.time_s - start, y.time_s, 1e-3);
        near(y.time_s, e[6 + i], 1e-3);
        assert!(
            y.bracket_s[0] <= e[4 + i] && e[4 + i] <= y.bracket_s[1],
            "{:?} vs {}",
            y.bracket_s,
            e[4 + i]
        );
        near(
            access.look(station, x.time_s).unwrap().elevation_deg,
            0.,
            1e-6,
        );
        near(
            dense.look(station, y.time_s).unwrap().elevation_deg,
            0.,
            1e-6,
        );
        println!(
            "edge {i}: linear {} Hermite {} DOP853 {} s",
            linear[i],
            x.time_s - start,
            y.time_s
        );
    }
    run.first..=run.last
}
