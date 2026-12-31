use super::Input;
use orbital_attitude_slew::V as Vec3;
use orbital_events_access::*;
use orbital_j2::{Controls as CoastControls, J2, State};

pub fn anchors(p: &Input) -> Vec<Anchor> {
    let mu = p["mu_km3_s2"][0];
    let radius = p["radius_km"][0];
    let coast = J2 {
        mu_km3_s2: mu,
        equatorial_radius_km: radius,
        j2: p["j2"][0],
    }
    .prepare()
    .unwrap();
    let step = p["anchor_s"][0];
    let end = p["horizon_s"][0];
    assert!(step > 0. && step.fract() == 0. && end % step == 0.);
    let mut s = State {
        time_s: 0.,
        position_km: p["position_km"][..].try_into().unwrap(),
        velocity_km_s: p["velocity_km_s"][..].try_into().unwrap(),
    };
    (0..=(end / step) as i64)
        .map(|i| {
            if i > 0 {
                s.advance(
                    &coast,
                    CoastControls {
                        remaining_s: step,
                        max_step_s: p["rk4_s"][0],
                        max_steps: 86400,
                    },
                )
                .unwrap();
            }
            Anchor {
                epoch: Instant {
                    sec: i * step as i64,
                    fs: 0,
                },
                position_km: s.position_km,
                velocity_km_s: s.velocity_km_s,
            }
        })
        .collect()
}
pub type Orbit<'a> = Access<'a, Anchors<'a>>;
pub fn source(rows: &[Anchor]) -> Anchors<'_> {
    Anchors::new(rows, Frame::Eme2000, Clock::Local).unwrap()
}
pub fn orbit<'a>(p: &Input, rows: &'a Anchors<'a>) -> Orbit<'a> {
    Access::new(
        rows,
        Orientation::ConstantRotation {
            rate_rad_s: p["spin_rad_s"][0],
            angle_at_zero_rad: 0.,
        },
    )
    .unwrap()
}
pub fn site(p: &Input, v: &[f64]) -> Site {
    Site::geodetic(
        v[0],
        v[1],
        0.,
        p["radius_km"][0],
        1. / p["inverse_flattening"][0],
        v[2],
    )
    .unwrap()
}
pub fn los(l: &Look) -> Vec3 {
    Vec3(l.sightline_inertial_km).scale(-1. / l.range_km)
}
pub fn windows(p: &Input, a: &Orbit, sites: [Site; 2], step_s: f64) -> [Vec<[f64; 2]>; 2] {
    let mut grid = a
        .ground_grid(Controls {
            step_s,
            limits: Limits {
                tolerance_s: p["root_s"][0],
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
            .map(|w| {
                for boundary in [w.start, w.end] {
                    let [lo, hi] = boundary.crossing.unwrap().bracket_s;
                    assert!((hi - lo) / 2. <= p["guard_s"][0], "crossing exceeds guard");
                }
                [w.start.time_s, w.end.time_s]
            })
            .collect()
    })
}
