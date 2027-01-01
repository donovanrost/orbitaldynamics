mod station;
use orbital_events_access::{
    Access, Anchor, Anchors, Clock, Controls, Frame, Instant, Limits, Orientation, Site,
};
use orbital_j2::{Controls as CoastControls, J2, State};

fn main() {
    let mu = 398600.4418;
    let radius = 6378.137;
    let coast = J2 {
        mu_km3_s2: mu,
        equatorial_radius_km: radius,
        j2: 0.00108262668,
    }
    .prepare()
    .unwrap();
    let mut state = State {
        time_s: 0.,
        position_km: [7000., 0., 0.],
        velocity_km_s: [0., 7.55, 0.],
    };
    let mut rows = Vec::new();
    for i in 0..=1440 {
        if i > 0 {
            state
                .advance(
                    &coast,
                    CoastControls {
                        remaining_s: 60.,
                        max_step_s: 10.,
                        max_steps: 6,
                    },
                )
                .unwrap();
        }
        rows.push(Anchor {
            epoch: Instant {
                sec: state.time_s as i64,
                fs: 0,
            },
            position_km: state.position_km,
            velocity_km_s: state.velocity_km_s,
        });
    }
    let orbit = Anchors::new(&rows, Frame::Eme2000, Clock::Local).unwrap();
    let arc = Access::new(
        &orbit,
        Orientation::ConstantRotation {
            rate_rad_s: 7.292115e-5,
            angle_at_zero_rad: 0.,
        },
    )
    .unwrap();
    let controls = Controls {
        step_s: 60.,
        limits: Limits {
            tolerance_s: 0.001,
            max_iterations: 64,
        },
        max_evaluations: 100000,
        value_tolerance_deg: 1e-9,
    };
    let mut grid = arc.ground_grid(controls).unwrap();
    for (id, longitude, mask) in [("target-east", 30., 10.), ("station-west", -60., 5.)] {
        let site = Site::geodetic(0., longitude, 0., radius, 1. / 298.257223563, mask).unwrap();
        // A query before the first anchor retains the original orbit error.
        let outside = || -> Result<(), Box<dyn core::error::Error>> {
            arc.look(site, -1.)?;
            Ok(())
        };
        let error = outside().unwrap_err();
        assert_eq!(error.to_string(), "access orbit query failed");
        assert!(matches!(
            error
                .source()
                .unwrap()
                .downcast_ref::<orbital_events_access::OrbitError>(),
            Some(orbital_events_access::OrbitError::OutsideSpan(_))
        ));
        let report = grid.ground_search(site).unwrap();
        assert!(report.issues.is_empty() && report.windows.len() >= 2);
        for (i, w) in report.windows.iter().enumerate() {
            let (a, b) = (w.start.time_s, w.end.time_s);
            let look = arc.look(site, a + (b - a) / 2.).unwrap();
            assert!(look.elevation_deg >= mask);
            println!(
                "{id}-{i} {a:.6}..{b:.6} s, midpoint {:.3} km {:.6} deg",
                look.range_km, look.elevation_deg
            );
        }
    }
    station::run();
}
