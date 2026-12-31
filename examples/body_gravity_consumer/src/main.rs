//! Replay supplied DOP853 stages and integrate two prepared environmental arcs.
mod dynamics;
mod environment;
mod fixture;
mod scenario;
use dynamics::ArcForces;
use orbital_astro_ephemeris::{
    Error, StagePlan, Tdb,
    third_body::{Body, Kernel, ThirdBody},
};
use orbital_astro_numerical::{Cartesian, Dynamics, Stage};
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
    assert!(ArcForces::bind(Clock::J2000(Scale::Tt), &gravity, None).is_err());
    let clock = Clock::J2000(Scale::Tdb);
    let direct = ArcForces::bind(clock, &gravity, None).unwrap();
    let combined = ArcForces::bind(clock, &gravity, Some(&plan)).unwrap();
    // With two simultaneous failures the direct path reaches point gravity
    // first. Shared setup discovers the missing Sun before invoking gravity.
    let bad = Stage {
        model_seconds: lo - 1.,
        state: Cartesian {
            position_km: [0.; 3],
            velocity_km_s: rows[0].2,
        },
    };
    assert_eq!(
        direct.acceleration(bad),
        Err(orbital_astro_numerical::Error::Force(
            dynamics::Failure::Earth(orbital_astro_numerical::GravityError::ZeroRadius)
        ))
    );
    assert!(matches!(
        combined.acceleration(bad),
        Err(orbital_astro_numerical::Error::Force(
            dynamics::Failure::Bodies(Error::Coverage { target: 10, .. })
        ))
    ));
    for &(t, r, v, expected, direct_sum, shared_sum) in rows.iter().chain(rows.first()) {
        let input = Stage {
            model_seconds: t.0,
            state: Cartesian {
                position_km: r,
                velocity_km_s: v,
            },
        };
        assert_eq!(
            direct.acceleration(input).unwrap().map(f64::to_bits),
            direct_sum.map(f64::to_bits)
        );
        assert_eq!(
            combined.acceleration(input).unwrap().map(f64::to_bits),
            shared_sum.map(f64::to_bits)
        );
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
    environment::run(include_str!("0.txt"), &[]);
    environment::run(include_str!("820497600.txt"), &[]);
    replay(include_str!("0.txt"));
    replay(include_str!("820497600.txt"));
}

#[test]
fn scalar_dop853_stages() {
    main();
}
