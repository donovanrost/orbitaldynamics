//! Replay supplied DOP853 stages without a propagator, clock or file provider.
mod fixture;
use orbital_astro_ephemeris::{
    Error, StagePlan, Tdb,
    third_body::{Body, Kernel, ThirdBody},
};
use orbital_trajectory::ephemeris::{Clock, Ephemeris, Epoch, Frame, Scale};

fn replay(input: &str) {
    let (sources, rows) = fixture::read(input);
    let [(sun, sun_gm), (moon, moon_gm)] = &sources;
    let body = |i: usize| Body {
        source: &sources[i].0,
        gm: sources[i].1,
        gm_source: "gm_de440.tpc",
    };
    let gravity = ThirdBody::new(vec![body(0), body(1)]).unwrap();
    let query = sun.sun().unwrap();
    query
        .domain()
        .bind(Frame::Eme2000, Clock::J2000(Scale::Tdb))
        .unwrap();
    let lo = sun.metadata().lo;
    let batch = [lo, lo - 1., lo + 0.25, lo].map(|t| sun.position(Tdb(t)));
    assert_eq!(batch[0], batch[3]);
    assert!(matches!(batch[1], Err(Error::Coverage { .. })));
    assert!(batch[2].is_ok());
    assert_eq!(sun.state(Tdb(lo)), Err(Error::VelocityNotPrepared));
    assert!(ThirdBody::new(vec![body(0), body(0)]).is_err());
    assert!(moon.sun().is_err());
    let wrong = fixture::relative(301);
    assert!(wrong.geocentric().is_err());
    assert_eq!(
        Kernel::new(*moon_gm).unwrap().evaluate([1.; 3], [1.; 3]),
        Err(Error::Encounter)
    );
    assert_eq!(gravity.acceleration(Tdb(lo - 1.), [1.; 3]), batch[1]);

    // A second force requests the same Sun. Prepare all positions before
    // invoking any force and reuse the exact same Sun sample.
    let plan = StagePlan::new([sun, moon, sun]).unwrap();
    let shared_sun = plan.bind_sun(sun).unwrap();
    let bound = gravity.bind(&plan).unwrap();
    let mut scratch = vec![[0.; 3]; plan.slots()];
    assert!(!rows.is_empty());
    for &(t, r, expected) in &rows {
        let stage = plan.evaluate(t, &mut scratch).unwrap();
        let solar = shared_sun.position(&stage).unwrap();
        assert_eq!(
            query
                .position_at(Epoch::native(t.0).unwrap())
                .unwrap()
                .position_km,
            solar
        );
        let a = gravity.acceleration(t, r).unwrap();
        let shared = bound.acceleration(&stage, r).unwrap();
        assert_eq!(
            a.map(f64::to_bits),
            expected.map(f64::to_bits),
            "direct {t:?}"
        );
        assert_eq!(
            shared.map(f64::to_bits),
            expected.map(f64::to_bits),
            "shared {t:?}"
        );
    }
    println!(
        "TDB {lo}: {} stages, Sun GM {sun_gm}, Moon GM {moon_gm}",
        rows.len()
    );
}

fn main() {
    replay(include_str!("0.txt"));
    replay(include_str!("820497600.txt"));
}

#[test]
fn scalar_dop853_stages() {
    main();
}
