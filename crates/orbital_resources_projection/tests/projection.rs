use orbital_resources_projection::{Error, Initial, Projection, Step};

#[test]
fn recovery_and_unserved_demand_are_independent() {
    let mut p = Projection::new(Initial {
        storage_used_mb: Some(12.),
        storage_capacity_mb: Some(10.),
        downlink_capacity_mb: Some(6.),
        battery_used_wh: Some(8.),
        battery_capacity_wh: Some(10.),
    })
    .unwrap();
    assert_eq!(p.overflow_mb(), Some(2.));
    let first = p
        .advance(Step {
            produced_mb: 0.125,
            offered_mb: 0.,
            battery_delta_wh: 5.,
        })
        .unwrap();
    assert_eq!(first.available_mb, Some(12.));
    assert_eq!(first.storage_delta_mb, 0.);
    assert_eq!(p.overflow_mb(), Some(2.125));
    assert_eq!(first.overuse_wh, Some(3.));
    let row = p
        .advance(Step {
            produced_mb: 0.,
            offered_mb: 12.,
            battery_delta_wh: -2.,
        })
        .unwrap();
    assert_eq!(
        (row.delivered_mb, row.unused_mb, row.shortfall_mb),
        (10., 2., Some(6.))
    );
    assert_eq!(row.overuse_wh, Some(1.));
    assert_eq!(row.state_of_charge, Some(0.));
    let recovered = p
        .advance(Step {
            battery_delta_wh: -12.,
            ..Step::default()
        })
        .unwrap();
    assert_eq!(recovered.state_of_charge, Some(1.));
    assert_eq!(p.battery_used_wh(), Some(0.));
    assert_eq!(p.downlink_used_mb(), 12.);
}

#[test]
fn absent_and_zero_limits() {
    let change = Step {
        produced_mb: 1.25,
        offered_mb: 4.,
        battery_delta_wh: 2.,
    };
    let mut unknown = Projection::new(Initial::default()).unwrap();
    let row = unknown.advance(change).unwrap();
    assert_eq!(row.storage_used_mb, None);
    assert_eq!(row.battery_used_wh, None);
    assert_eq!(row.delivered_mb, 4.);
    let mut unbounded = Projection::new(Initial {
        storage_used_mb: Some(1.),
        battery_used_wh: Some(9.),
        ..Initial::default()
    })
    .unwrap();
    let row = unbounded.advance(change).unwrap();
    assert_eq!(row.delivered_mb, 2.25);
    assert_eq!(row.storage_used_mb, Some(0.));
    assert_eq!(row.overflow_mb, None);
    assert_eq!(row.battery_used_wh, Some(11.));
    let mut zero = Projection::new(Initial {
        storage_used_mb: Some(0.),
        storage_capacity_mb: Some(0.),
        battery_used_wh: Some(0.),
        battery_capacity_wh: Some(0.),
        downlink_capacity_mb: Some(0.),
    })
    .unwrap();
    let row = zero.advance(change).unwrap();
    assert_eq!(row.state_of_charge, None);
    assert_eq!(row.overuse_wh, Some(2.));
    assert_eq!(row.downlink_margin, None);
    assert_eq!(row.shortfall_mb, Some(4.));
    assert_eq!(row.storage_margin, None);
    assert_eq!(row.overflow_mb, Some(0.));
}

#[test]
fn sub_ulp_loss_and_atomic_error() {
    let mut p = Projection::new(Initial {
        storage_used_mb: Some(1.),
        storage_capacity_mb: Some(1.),
        battery_used_wh: Some(2.),
        ..Initial::default()
    })
    .unwrap();
    let r = p
        .advance(Step {
            produced_mb: 1e-20,
            ..Step::default()
        })
        .unwrap();
    assert_eq!(r.overflow_mb, Some(1e-20));
    let before = p;
    for (produced_mb, error) in [
        (-1., Error::Negative),
        (f64::NAN, Error::NonFinite),
        (f64::MAX, Error::NonFinite),
    ] {
        assert_eq!(
            p.advance(Step {
                produced_mb,
                offered_mb: 3.,
                battery_delta_wh: 5.
            }),
            Err(error)
        );
        assert_eq!(p, before);
    }
}

#[test]
fn planned_observation_matches_ground_service_cases() {
    let cases = include_str!("../../../packages/orbital_resources/test/fixtures/projection.txt");
    for line in cases.lines().filter(|line| !line.starts_with('#')) {
        let mut fields = line.split_whitespace();
        let status = fields.next().unwrap();
        let mut numbers = fields.map(|x| x.parse::<f64>().unwrap());
        let offer = numbers.next().unwrap();
        let mut p = Projection::new(Initial {
            storage_used_mb: Some(95.),
            storage_capacity_mb: Some(100.),
            battery_used_wh: Some(9.),
            battery_capacity_wh: Some(10.),
            ..Initial::default()
        })
        .unwrap();
        if status != "none" {
            let step = if status == "tentative" {
                Step::default()
            } else {
                Step {
                    offered_mb: offer,
                    battery_delta_wh: 2.,
                    ..Step::default()
                }
            };
            p.advance(step).unwrap();
        }
        p.advance(Step {
            produced_mb: 10.,
            battery_delta_wh: 3.,
            ..Step::default()
        })
        .unwrap();
        assert_eq!(p.storage_used_mb(), numbers.next());
        assert_eq!(p.overflow_mb(), numbers.next());
        assert_eq!(p.battery_used_wh(), numbers.next());
    }
}
