use orbital_events_access::*;
fn station(mask: f64) -> Site {
    Site::geodetic(0., 0., 0., 6378.137, 1. / 298.257223563, mask).unwrap()
}
fn circular(t: i64) -> Anchor {
    let (s, c) = (t as f64 * 0.0011).sin_cos();
    Anchor {
        epoch: Instant { sec: t, fs: 0 },
        position_km: [7000. * c, 7000. * s, 0.],
        velocity_km_s: [-7.7 * s, 7.7 * c, 0.],
    }
}
fn anchors(rows: &[Anchor]) -> Anchors<'_> {
    Anchors::new(rows, Frame::Eme2000, Clock::Local).unwrap()
}
fn orbit<'a>(rows: &'a Anchors<'a>) -> Access<'a, Anchors<'a>> {
    Access::new(
        rows,
        Orientation::ConstantRotation {
            rate_rad_s: 7.292115e-5,
            angle_at_zero_rad: 0.,
        },
    )
    .unwrap()
}
const LIMITS: Limits = Limits {
    tolerance_s: 1e-6,
    max_iterations: 64,
};
fn controls(step_s: f64) -> Controls {
    Controls {
        step_s,
        limits: LIMITS,
        max_evaluations: 100000,
        value_tolerance_deg: 1e-9,
    }
}
#[test]
fn circular_pass_and_exhaustive_scan() {
    let rows: Vec<_> = (-600..=600).step_by(10).map(circular).collect();
    let knots = anchors(&rows);
    let arc = orbit(&knots);
    let site = station(5.);
    let look = arc.look(site, 0.).unwrap();
    assert_eq!(look.site_fixed_km, [6378.137, 0., 0.]);
    assert_eq!(look.elevation_deg, 90.);
    assert_eq!(look.sightline_inertial_km, [7000. - 6378.137, 0., 0.]);
    let e = 5f64.to_radians();
    let half = ((6378.137 / 7000. * e.cos()).acos() - e) / (0.0011 - 7.292115e-5);
    let report = arc
        .ground_grid(controls(60.))
        .unwrap()
        .ground_search(site)
        .unwrap();
    assert!(report.issues.is_empty());
    assert_eq!(report.windows.len(), 1);
    assert_eq!(report.events.len(), 2);
    let mut inside = false;
    let mut changes = vec![];
    for i in -6000..=6000 {
        let t = i as f64 / 10.;
        let now = arc.look(site, t).unwrap().elevation_deg >= 5.;
        if now != inside {
            changes.push(t);
            inside = now
        }
    }
    assert_eq!(changes.len(), 2);
    for ((event, expected), observed) in report.events.iter().zip([-half, half]).zip(changes) {
        assert!((event.time_s - expected).abs() < 1e-6);
        assert!((observed - event.time_s).abs() < 0.1);
    }
    let runs = arc
        .sample_windows(site, Refinement::Chandrupatla(LIMITS))
        .unwrap()
        .runs;
    assert_eq!(runs.len(), 1);
    assert!((runs[0].rise.unwrap().time_s + half).abs() < 1e-6);
    assert!((runs[0].set.unwrap().time_s - half).abs() < 1e-6);
}
#[test]
fn grazing_clips_hidden_and_unresolved_passes() {
    let rows = [circular(-60), circular(0), circular(60)];
    let knots = anchors(&rows);
    let arc = orbit(&knots);
    let report = arc
        .ground_grid(controls(60.))
        .unwrap()
        .ground_search(station(90.))
        .unwrap();
    assert!(report.windows.is_empty());
    assert_eq!(report.events[0].direction, Direction::Touching);
    let run = &arc
        .sample_windows(station(90.), Refinement::Chandrupatla(LIMITS))
        .unwrap()
        .runs[0];
    assert_eq!((run.first, run.last), (1, 1));
    assert_eq!(run.rise.unwrap().evaluations, 0);
    for half in rows.windows(2) {
        let run = &orbit(&anchors(half))
            .sample_windows(station(0.), Refinement::Linear)
            .unwrap()
            .runs[0];
        assert!(run.rise.is_none() && run.set.is_none());
    }
    let pair = [rows[0], rows[2]];
    let knots = anchors(&pair);
    let arc = orbit(&knots);
    assert!(arc
        .sample_windows(station(89.), Refinement::Linear)
        .unwrap()
        .runs
        .is_empty());
    let report = arc
        .ground_grid(controls(120.))
        .unwrap()
        .ground_search(station(89.))
        .unwrap();
    assert_eq!(report.issues[0].reason, Reason::Unresolved);
    let away = Site::geodetic(0., 180., 0., 6378., 0., 0.).unwrap();
    assert!(arc
        .ground_grid(controls(60.))
        .unwrap()
        .ground_search(away)
        .unwrap()
        .windows
        .is_empty());
}
#[test]
fn invalid_and_limited() {
    let mut rows = [circular(-600), circular(0)];
    let mut c = controls(60.);
    c.max_evaluations = 22;
    assert_eq!(
        orbit(&anchors(&rows))
            .ground_grid(c)
            .unwrap()
            .ground_search(station(5.))
            .unwrap_err(),
        Error::Budget
    );
    c.max_evaluations = 100000;
    c.limits.max_iterations = 1;
    assert_eq!(
        orbit(&anchors(&rows))
            .ground_grid(c)
            .unwrap()
            .ground_search(station(5.))
            .unwrap()
            .issues[0]
            .reason,
        Reason::IterationLimit
    );
    assert!(matches!(
        orbit(&anchors(&rows)).sample_windows(station(5.), Refinement::Chandrupatla(c.limits)),
        Err(Error::IterationLimit { .. })
    ));
    assert!(Site::geodetic(91., 0., 0., 6378., 0., 0.).is_err());
    rows[1].position_km[0] = f64::NAN;
    let invalid = |r: &[Anchor]| Anchors::new(r, Frame::Gcrf, Clock::Local).is_err();
    assert!(invalid(&rows));
    assert!(invalid(&[rows[0]; 2]));
}

#[test]
fn endpoint_and_plateau_ownership() {
    let rows = [circular(0), circular(60)];
    let knots = anchors(&rows);
    let arc = orbit(&knots);
    let mut grid = arc.ground_grid(controls(60.)).unwrap();
    let report = grid.ground_search(station(90.)).unwrap();
    assert_eq!(report.events[0].direction, Direction::Boundary);
    assert_eq!(report.events[0].bracket_s, [0., 0.]);
    assert_eq!(report.evaluations, 3);
    assert!(report.windows.is_empty());

    let mut still = [circular(0); 2];
    still[1].epoch.sec = 60;
    let knots = Anchors::new(&still, Frame::Gcrf, Clock::Local).unwrap();
    let arc = Access::new(
        &knots,
        Orientation::ConstantRotation {
            rate_rad_s: 0.,
            angle_at_zero_rad: 0.,
        },
    )
    .unwrap();
    let mut grid = arc.ground_grid(controls(60.)).unwrap();
    for mask in [90., 90. - 5e-10] {
        let report = grid.ground_search(station(mask)).unwrap();
        assert_eq!(report.issues[0].reason, Reason::Nonisolated);
        assert!(report.events.is_empty());
        assert_eq!(report.evaluations, 2);
    }
    let coincident = Site::fixed([7000., 0., 0.], [1., 0., 0.], 0.).unwrap();
    let look = arc.look(coincident, 0.).unwrap();
    assert_eq!(look.range_km, 0.);
    assert_eq!(look.elevation_deg, 90.);
    assert!(arc.look(coincident, -1.).is_err());
}
