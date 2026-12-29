use super::Input;
use orbital_attitude_slew::V as Vec3;
use orbital_events_access::*;
use orbital_j2::State;
pub const END: f64 = 18600.;
const R: f64 = 6378.137;
pub fn anchors(p: &Input) -> Vec<Anchor> {
    let mu = 398600.4418;
    let mut s = State {
        t: 0.,
        r: p["position_km"][..].try_into().unwrap(),
        v: p["velocity_km_s"][..].try_into().unwrap(),
    };
    (0..=END as i64 / 60)
        .map(|i| {
            if i > 0 {
                assert!(s.advance(60., 10., mu, 1.5 * mu * 0.00108262668 * R * R));
            }
            Anchor {
                epoch: Instant { sec: i * 60, fs: 0 },
                position_km: s.r,
                velocity_km_s: s.v,
            }
        })
        .collect()
}
pub fn orbit(rows: &[Anchor]) -> Arc<'_> {
    Arc::new(
        rows,
        Frame::Eme2000,
        Orientation::ConstantRotation {
            rate_rad_s: 7.292115e-5,
            angle_at_zero_rad: 0.,
        },
    )
    .unwrap()
}
pub fn site(v: &[f64]) -> Site {
    Site::geodetic(v[0], v[1], 0., R, 1. / 298.257223563, v[2]).unwrap()
}
pub fn los(l: &Look) -> Vec3 {
    Vec3(l.sightline_inertial_km).scale(-1. / l.range_km)
}
pub fn windows(a: &Arc, sites: [Site; 2], step_s: f64) -> [Vec<[f64; 2]>; 2] {
    let mut grid = a
        .grid(Controls {
            step_s,
            limits: Limits {
                tolerance_s: 0.001,
                max_iterations: 64,
            },
            max_evaluations: 100000,
            value_tolerance_deg: 1e-9,
        })
        .unwrap();
    sites.map(|s| {
        let r = grid.ground_search(s).unwrap();
        assert!(r.issues.is_empty(), "{:?}", r.issues);
        r.windows
            .iter()
            .filter(|w| w.start.crossing.is_some() && w.end.crossing.is_some())
            .map(|w| [w.start.time_s, w.end.time_s])
            .collect()
    })
}
