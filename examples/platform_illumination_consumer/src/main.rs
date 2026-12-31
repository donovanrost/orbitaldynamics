//! Shared UTC fixture for the reflector and prescribed attitude checks.
mod bus;
mod generation;
mod screened;
use orbital_mission_analysis_hold::{
    limb::{Hold, Rule, Status},
    wheel::{self, Rotor},
};
use orbital_mission_analysis_mesh::{Mesh, Span};
use orbital_orientation::{DailyRow, Days, Grid, Pole, Policy, Records, Table};
use orbital_reflector_illumination::{
    Observation, Optics, PointError, Site,
    search::{Batch, Issue, Policy as SearchPolicy, Request, SearchError},
};
use orbital_trajectory::{OrbitSample, Reconstruction, ReportError, Samples, Source, SunSample};
use std::f64::consts::TAU;

fn main() {
    let days = [0., 86400.]
        .map(|utc_s| DailyRow::new(utc_s, 32., -32., [0.; 2], [0.; 2], Policy::default()));
    let table = || {
        let pole = Pole {
            grid: Grid {
                first_tt_s: 0.,
                step_s: 86400.,
                samples: Records::new(&[[0.; 3]; 6]),
            },
            last_tt_s: 86400.,
            bias: [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]],
        };
        Table::new(pole, None, Some(Days::new(Records::new(&days)).unwrap())).unwrap()
    };
    let sun = [0., 6000.].map(|utc_s| SunSample {
        utc_s,
        position_km: [1.5e8, 0., 0.],
    });
    let anchors: Vec<_> = (0..=100)
        .map(|i| {
            let utc_s = 60. * f64::from(i);
            let rate = TAU / 6000.;
            let (s, c) = (utc_s * rate).sin_cos();
            OrbitSample {
                utc_s,
                position_km: [7000. * c, 7000. * s, 0.],
                velocity_km_s: [-7000. * rate * s, 7000. * rate * c, 0.],
            }
        })
        .collect();
    let late_sun = [
        SunSample {
            utc_s: 120.,
            ..sun[0]
        },
        sun[1],
    ];
    let [source, partial] = [&sun, &late_sun].map(|samples| {
        Source::new(
            table(),
            Samples::new(samples).unwrap(),
            Samples::new(&anchors).unwrap(),
            60.,
            Reconstruction::cubic(),
        )
        .unwrap()
    });
    let mesh = Mesh::new(
        Span {
            start_s: 0.,
            stop_s: 6000.,
            step_s: 60.,
        },
        [1200., 1800.].into_iter(),
    )
    .unwrap();
    reflector(&source, &partial, &mesh);
    holds(&anchors, &mesh);
    generation::check(&source, &mesh);
    screened::check(&source);
    bus::check(&source);
}

fn reflector(source: &Source, partial: &Source, mesh: &Mesh) {
    // Place the site under the spacecraft at quarter orbit, where the solar
    // direction is perpendicular to the spacecraft radius.
    let up = source
        .ground_report(1500.)
        .unwrap()
        .fixed_km
        .map(|x| x / 7000.);
    let site = Site {
        optics: Optics {
            up,
            ground_km: up.map(|x| x * 6378.),
            radius_km: 6378.,
            diameter_factor: 0.005,
            flux_w_m2: 1361.,
            area_m2: 400.,
            reflectivity: 0.9,
            transmission: 0.8,
            min_elevation_deg: 5.,
            solar_half_deg: 0.25,
            bias_slope: 0.,
        },
        max_sun_deg: 90.,
        max_incidence_deg: 90.,
        max_rate_deg_s: 10.,
        dimension_m: 20.,
        target_radius_km: 0.1,
    };
    let mut dark = vec![];
    let mut visible = vec![];
    for (i, &t) in mesh.epochs().iter().enumerate() {
        let obs = Observation::from(&source.ground_report(t).unwrap());
        let point = site.evaluate(&obs, None).unwrap();
        let g = point.geometry;
        let theta = TAU * t / 6000.;
        let eclipse = theta.cos() < 0. && 7000. * theta.sin().abs() < 6378.;
        assert_eq!(g.shadow_km < 0., eclipse);
        if eclipse {
            dark.push(i)
        }
        if g.elevation_deg >= 5. {
            visible.push(i)
        }
        if i == 25 {
            assert!((g.incidence_deg - 45.).abs() < 1e-10);
            assert!((g.diameter_m - 6220.).abs() < 1e-8);
            let power = 1361. * 400. * 0.9 * 0.8 / 2f64.sqrt();
            let expected = power / (std::f64::consts::PI * 3110f64.powi(2));
            assert!((g.irradiance_w_m2 - expected).abs() < 1e-12);
            let b = std::f64::consts::FRAC_1_SQRT_2;
            for (actual, expected) in g.normal.into_iter().zip([b, -b, 0.]) {
                assert!((actual - expected).abs() < 1e-12);
            }
            let partial = Site {
                target_radius_km: 3.11,
                optics: Optics {
                    bias_slope: 0.005,
                    ..site.optics
                },
                ..site
            }
            .evaluate(&obs, None)
            .unwrap();
            // Two circles of equal radius separated by one radius.
            let fraction = 2. / 3. - 3_f64.sqrt() / TAU;
            assert!((partial.footprint_w_m2 - expected * fraction).abs() < 1e-12);
        }
    }
    let policy = SearchPolicy {
        step: 30.,
        tol: 0.01,
        lookback: 1.,
        entry: 0.5,
        exit: 0.5,
        iterations: 64,
        budget: 50000,
        blocks: false,
        near: [1e-12; 9],
    };
    let request = Request {
        start: 60.,
        stop: 5940.,
        duration: 10.,
        site: &site,
        inside: &[],
    };
    let candidates = [(60., 5940.)];
    let groups = Batch::new(source, policy.budget)
        .search(&policy, &request, &candidates)
        .unwrap();
    let windows: Vec<_> = groups
        .iter()
        .flat_map(|g| g.windows.iter().flatten())
        .map(|w| (w.left.time, w.right.time))
        .collect();
    assert_eq!(dark, (32..=68).collect::<Vec<_>>());
    assert_eq!(visible, (20..=30).collect::<Vec<_>>());
    println!("shadow ticks 32–68, visible ticks 20–30, windows {windows:?}");
    assert_eq!(windows.len(), 1);
    assert!((windows[0].0 - 1145.0637109375).abs() < 1e-9);
    assert!((windows[0].1 - 1854.9362890625).abs() < 1e-9);
    // In this synthetic equatorial case the relative angular rate is
    // constant. At elevation e, the central angle is acos(R/r cos e) - e.
    let relative_rate = TAU / 6000. - TAU * 1.00273781191135448 / 86400.;
    let crossing = |degrees: f64| {
        let e = degrees.to_radians();
        ((6378. / 7000. * e.cos()).acos() - e) / relative_rate
    };
    let gaps = &groups[0].gaps;
    assert_eq!(gaps.len(), 2);
    for (gap, sign) in gaps.iter().zip([-1., 1.]) {
        assert!(matches!(gap.issue, Issue::Strict));
        let expected = 1500. + sign * crossing(0.25);
        assert!(((gap.lo + gap.hi) / 2. - expected).abs() < policy.tol);
    }
    // Usable edges are inset by one tolerance after refinement.
    assert!((windows[0].0 - policy.tol - (1500. - crossing(5.))).abs() < policy.tol);
    assert!((windows[0].1 + policy.tol - (1500. + crossing(5.))).abs() < policy.tol);
    let mut batch = Batch::new(source, policy.budget);
    assert!(matches!(
        batch.search(&policy, &request, &[(90., 60.)]),
        Err(SearchError::InvalidInput)
    ));
    assert!(matches!(
        Batch::new(partial, policy.budget).search(&policy, &request, &candidates),
        Err(SearchError::Unavailable(ReportError::Sun(_)))
    ));
    let mut invalid_site = site;
    invalid_site.optics.radius_km = 0.;
    let invalid = Request {
        site: &invalid_site,
        ..request
    };
    assert!(matches!(
        batch.search(&policy, &invalid, &candidates),
        Err(SearchError::Point(PointError::Site))
    ));
    let mut limited = Batch::new(source, 1);
    for _ in 0..2 {
        assert!(matches!(
            limited.search(&policy, &request, &candidates),
            Err(SearchError::Retry)
        ));
    }
}
fn holds(anchors: &[OrbitSample], mesh: &Mesh) {
    let hold = Hold {
        start_s: 0.,
        step_s: 60.,
        count: anchors.len(),
        model: Reconstruction::cubic(),
        radius_km: 6378.,
        axis: [0., 0., 1.],
        low_deg: 0.,
        high_deg: 90.,
        rule: Rule::Absent,
    };
    let expected = 90. - (6378_f64 / 7000.).asin().to_degrees();
    let result = hold
        .diagnostics(anchors.iter().copied(), |d| {
            assert_eq!(d.status, Status::Supported);
            assert!((d.lower_margin_deg - expected).abs() < 1e-10);
        })
        .unwrap();
    assert_eq!(result.index, anchors.len());
    let missing = Hold {
        start_s: 6001.,
        count: 1,
        ..hold
    };
    assert_eq!(
        missing.check(anchors.iter().copied(), None).unwrap().status,
        Status::Replay
    );
    let rotor = Rotor {
        axis: [1., 0., 0.],
        allocation: [1., 0., 0.],
        initial_nms: 1.,
        limit_nms: 7.,
    };
    let summary = wheel::replay(mesh, [1., 0., 0., 0.], [0.001, 0., 0.], true, &[rotor]).unwrap();
    assert!((summary[0].final_nms - 7.).abs() < 1e-12);
    println!("limb {expected} deg, wheel {} N m s", summary[0].final_nms);
}
