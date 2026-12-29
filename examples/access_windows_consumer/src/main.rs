use orbital_events_access::{Anchor, Arc, Controls, Frame, Instant, Limits, Orientation, Site};
use orbital_j2::State;

fn main() {
    let mu = 398600.4418;
    let radius = 6378.137;
    let zonal = 1.5 * mu * 0.00108262668 * radius * radius;
    let mut state = State {
        t: 0.,
        r: [7000., 0., 0.],
        v: [0., 7.55, 0.],
    };
    let mut rows = Vec::new();
    for i in 0..=1440 {
        if i > 0 {
            assert!(state.advance(60., 10., mu, zonal));
        }
        rows.push(Anchor {
            epoch: Instant {
                sec: state.t as i64,
                fs: 0,
            },
            position_km: state.r,
            velocity_km_s: state.v,
        });
    }
    let arc = Arc::new(
        &rows,
        Frame::Eme2000,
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
    let mut grid = arc.grid(controls).unwrap();
    for (id, longitude, mask) in [("target-east", 30., 10.), ("station-west", -60., 5.)] {
        let site = Site::geodetic(0., longitude, 0., radius, 1. / 298.257223563, mask).unwrap();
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
}
