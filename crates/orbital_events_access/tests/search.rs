use orbital_events_access::*;
use orbital_trajectory::ephemeris::{instant, Domain, Ephemeris, Position, Span};
use std::cell::RefCell;

struct Track {
    domain: Domain,
    calls: RefCell<Vec<Epoch>>,
    gap: Option<f64>,
}
impl Ephemeris for Track {
    fn domain(&self) -> Domain {
        self.domain
    }
    fn position_at(&self, at: Epoch) -> Result<Position, OrbitError> {
        self.calls.borrow_mut().push(at);
        let t = at.coordinate_s();
        if self.gap == Some(t) {
            return Err(OrbitError::Gap(at));
        }
        Ok(Position {
            epoch: at,
            position_km: [(t * std::f64::consts::PI).cos(), 1., 0.],
        })
    }
}
fn at(t: f64) -> Epoch {
    Epoch::native(t).unwrap()
}
fn track() -> Track {
    Track {
        domain: Domain {
            frame: Frame::Gcrf,
            clock: Clock::Local,
            span: Span {
                start: at(0.),
                end: at(2.),
                include_start: true,
                include_end: true,
            },
        },
        calls: RefCell::default(),
        gap: None,
    }
}
fn synthetic() -> Orientation<'static> {
    Orientation::ConstantRotation {
        rate_rad_s: 0.,
        angle_at_zero_rad: 0.,
    }
}
fn controls() -> Controls {
    Controls {
        step_s: 1.,
        limits: Limits {
            tolerance_s: 1e-5,
            max_iterations: 64,
        },
        value_tolerance_deg: 1e-9,
        max_evaluations: 200,
    }
}
fn site() -> Site {
    Site::fixed([0.; 3], [1., 0., 0.], 0.).unwrap()
}

#[test]
fn clipped_contacts_and_failed_refinement() {
    let mut source = track();
    let access = Access::new(&source, synthetic()).unwrap();
    let report = access
        .grid([at(0.), at(2.)], controls())
        .unwrap()
        .ground_search(site())
        .unwrap();
    assert!(report.issues.is_empty());
    assert_eq!(report.windows.len(), 2);
    assert_eq!(report.windows[0].start.time_s, 0.);
    assert!(report.windows[0].start.crossing.is_none());
    assert_eq!(report.windows[1].end.time_s, 2.);
    assert!(report.windows[1].end.crossing.is_none());
    for (event, t) in report.events.iter().zip([0.5, 1.5]) {
        assert!(event.bracket_s[0] <= t && t <= event.bracket_s[1]);
    }
    source.gap = Some(0.5);
    let access = Access::new(&source, synthetic()).unwrap();
    let mut grid = access.grid([at(0.), at(2.)], controls()).unwrap();
    assert_eq!(
        grid.ground_search(site()).unwrap_err(),
        Error::Orbit(OrbitError::Gap(at(0.5)))
    );
}
#[test]
fn closed_bounds_and_clock_binding() {
    let mut source = track();
    source.domain.span.include_end = false;
    let access = Access::new(&source, synthetic()).unwrap();
    assert!(matches!(
        access.grid([at(0.), at(2.)], controls()),
        Err(Error::Orbit(OrbitError::OutsideSpan(_)))
    ));
    assert!(matches!(
        access.grid([at(1.), at(1.)], controls()),
        Err(Error::Resolution)
    ));
    assert!(source.calls.borrow().is_empty());
    source.domain.frame = Frame::Teme;
    assert!(matches!(
        Access::new(&source, synthetic()),
        Err(Error::Orbit(OrbitError::Mismatch))
    ));
    source.domain.frame = Frame::Gcrf;
    source.domain.clock = Clock::J2000(Scale::Utc);
    assert!(matches!(
        Access::new(&source, synthetic()),
        Err(Error::Orbit(OrbitError::Mismatch))
    ));
}

#[test]
fn preserve_split_bounds_and_native_interior() {
    let mut source = track();
    let split = |sec| Clock::Local.split(Instant { sec, fs: 1 }).unwrap();
    let endpoints = [split(800000000), split(800000002)];
    source.domain.span.start = endpoints[0];
    source.domain.span.end = endpoints[1];
    let access = Access::new(&source, synthetic()).unwrap();
    access.grid(endpoints, controls()).unwrap();
    assert_eq!(
        *source.calls.borrow(),
        [endpoints[0], at(800000001.), endpoints[1]]
    );
    let earlier = Clock::Local.split(instant(800000000.).unwrap()).unwrap();
    assert!(matches!(
        access.grid([earlier, endpoints[1]], controls()),
        Err(Error::Orbit(OrbitError::OutsideSpan(_)))
    ));
    let tiny = at(1e-17);
    let source = track();
    Access::new(&source, synthetic())
        .unwrap()
        .grid([tiny, at(1.)], controls())
        .unwrap();
    assert_eq!(source.calls.borrow()[0], tiny);
}

#[test]
fn relative_clock_dates_rotation_at_its_origin() {
    use orbital_orientation::{Eop, Grid, Leap, OrientationError, Pole, Records};
    let zero = instant(86400.).unwrap();
    let mut source = track();
    source.domain.clock = Clock::Relative {
        zero,
        scale: Scale::Utc,
    };
    let leaps = [Leap::new(zero.sec, 32).unwrap()];
    let earth = Earth {
        table: Table::new(
            Pole {
                grid: Grid {
                    first_tt_s: 86464.,
                    step_s: 100.,
                    samples: Records::new(&[[0.; 3]; 6]),
                },
                last_tt_s: 86465.,
                bias: [[0.; 3]; 3],
            },
            None,
            None,
        )
        .unwrap(),
        leaps: Leaps::new(Records::new(&leaps)).unwrap(),
        fixed: Some(Fixed::civil(Eop::default(), Rates::default())),
        predicted: Predicted::Reject,
    };
    let orientation = |scale| Orientation::Eop {
        earth: &earth,
        scale,
    };
    assert!(matches!(
        Access::new(&source, orientation(Scale::Tai)),
        Err(Error::Orbit(OrbitError::Mismatch))
    ));
    let access = Access::new(&source, orientation(Scale::Utc)).unwrap();
    assert_eq!(access.look(site(), 0.).unwrap().time_s, 0.);
    assert_eq!(
        access.look(site(), 1.).unwrap_err(),
        Error::Orientation {
            time_s: 86401.,
            error: OrientationError::PoleCoverage
        }
    );
}
