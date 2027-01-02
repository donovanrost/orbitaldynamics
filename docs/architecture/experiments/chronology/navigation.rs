use chronology_study::{Correlation, Error, Identity, Reading, atomic::TaiFs};
use hifitime::{Duration, Epoch};
use orbital_estimation_navigation::{MINUTE, Navigator, Prior, Scratch, Sqrt, Unusable};
use orbital_foundation_estimate_tag::{Gps, Quality, Scenario, ScenarioEpoch};

struct Host;
impl Sqrt for Host {
    fn sqrt(x: f64) -> f64 {
        x.sqrt()
    }
}

fn origins() {
    let offset = 630_763_200_i128 * 1_000_000_000;
    for g in [i64::MIN, -630_763_200_000_000_001, -1, 0, 1, i64::MAX] {
        let tai = TaiFs::from(Gps(g));
        let ext = tai.split().unwrap().exact_epoch().unwrap();
        let ns = i128::from(g) + offset;
        assert_eq!(ext.to_gpst_duration().total_nanoseconds(), ns);
        assert_eq!(
            Epoch::from_gpst_duration(Duration::from_total_nanoseconds(ns)).to_tai_duration(),
            ext.to_tai_duration()
        );
        assert_eq!(tai.gps(), Ok(Gps(g)));
        println!("ground gps {g} {}", tai.0);
    }
    assert_eq!(
        TaiFs(TaiFs::from(Gps(i64::MAX)).0 + 1_000_000).gps(),
        Err(Error::Range)
    );
    assert_eq!(
        ScenarioEpoch(Gps(i64::MIN)).to_scenario(Gps(i64::MAX)),
        Some(Scenario(u64::MAX))
    );
    assert_eq!(ScenarioEpoch(Gps(0)).to_scenario(Gps(-1)), None);
}

pub fn check() {
    origins();
    let mut nav = Navigator::<Host>::gnss_minute();
    assert_eq!(nav.tag().quality, Quality::Missing);
    let start = 536_500_800_000_000_000_i64;
    let mut factor = [0.; 21];
    for i in [0, 2, 5, 9, 14, 20] {
        factor[i] = if i < 6 { 0.005 } else { 0.00005 };
    }
    nav.initialize(&Prior {
        tag: start,
        last_accepted: start,
        state: [6778., 0., 0., 0., 4., 6.],
        factor,
    })
    .unwrap();
    let expiry = start + 5 * MINUTE;
    assert_eq!(nav.tag().valid_through, Gps(expiry));
    assert!(nav.tag().covers(Gps(start + MINUTE + 1)));
    assert!(matches!(
        nav.kinematics(start + MINUTE + 1),
        Err(Unusable::Horizon)
    ));
    let mut scratch = Scratch::default();
    for i in 1..=4 {
        nav.step(start + i * MINUTE, None, &mut scratch);
    }
    let tag = nav.tag();
    assert_eq!(tag.sample, Gps(start + 4 * MINUTE));
    assert_eq!(tag.valid_through, Gps(expiry));
    let zero = ScenarioEpoch(Gps(start));
    let mapped = zero.map(tag).unwrap();
    assert_eq!(tag.age_at(Gps(tag.sample.0 - 1)), None);
    assert!(matches!(
        nav.kinematics(tag.sample.0 - 1),
        Err(Unusable::Early)
    ));
    let mut projected = [0.; 3];
    for (i, d) in [-1, 0, 1].into_iter().enumerate() {
        let now = Gps(expiry + d);
        let relative = zero.to_scenario(now).unwrap();
        assert_eq!(tag.age_at(now), Some((MINUTE + d) as u64));
        assert_eq!(mapped.age_at(relative), tag.age_at(now));
        assert_eq!(mapped.covers(relative), d <= 0);
        assert_eq!(tag.covers(now), d <= 0);
        if d <= 0 {
            nav.kinematics(now.0).unwrap();
        } else {
            assert!(matches!(nav.kinematics(now.0), Err(Unusable::Expired)));
        }
        let exact = TaiFs::from(now).split().unwrap().exact_epoch().unwrap();
        projected[i] = exact.to_gpst_seconds();
        let restored = exact.to_gpst_duration().total_nanoseconds() - 630_763_200_000_000_000;
        assert_eq!(restored, i128::from(now.0));
    }
    assert_eq!(projected, [projected[1]; 3]);
    println!(
        "expiry -1/0/+1 ns accepted/accepted/expired, same absolute GPST float {}",
        projected[1]
    );

    let rounded = Epoch::from_gpst_seconds(projected[2])
        .to_gpst_duration()
        .total_nanoseconds();
    let mistaken = Gps(i64::try_from(rounded - 630_763_200_000_000_000).unwrap());
    assert_eq!(mistaken, Gps(expiry));
    assert!(tag.covers(mistaken));

    let identity = Identity {
        clock: 7,
        generation: 2,
        revision: 1,
    };
    let correlation = Correlation {
        identity,
        first: 10,
        last: 100,
        at_first: Gps(expiry - 10),
        ns_per_tick: 1,
        uncertainty_ns: 0,
    };
    let reading = Reading { identity, tick: 20 };
    let window = correlation.resolve(reading).unwrap();
    assert_eq!(window.check(tag), Ok(()));
    assert_eq!(window.evidence(), (reading, Gps(expiry), Gps(expiry)));
    let revised = Correlation {
        identity: Identity {
            revision: 2,
            ..identity
        },
        at_first: Gps(expiry - 9),
        ..correlation
    };
    assert_eq!(revised.resolve(reading), Err(Error::Revision));
    let relabeled = Reading {
        identity: revised.identity,
        ..reading
    };
    assert_eq!(
        revised.resolve(relabeled).unwrap().check(tag),
        Err(Error::Stale)
    );
    assert_eq!(correlation.resolve(reading).unwrap(), window);
    let uncertain = Correlation {
        uncertainty_ns: 1,
        ..correlation
    };
    assert_eq!(
        uncertain.resolve(reading).unwrap().check(tag),
        Err(Error::Uncertain)
    );
    let early = Correlation {
        at_first: Gps(tag.sample.0 - 11),
        ..correlation
    };
    assert_eq!(
        early.resolve(reading).unwrap().check(tag),
        Err(Error::Future)
    );
    assert_eq!(
        Correlation {
            ns_per_tick: 0,
            ..correlation
        }
        .resolve(reading),
        Err(Error::Invalid)
    );
    assert_eq!(
        window.check(orbital_foundation_estimate_tag::TagV1 {
            quality: Quality::Invalid,
            ..tag
        }),
        Err(Error::Invalid)
    );
    let reset = Identity {
        generation: 3,
        ..identity
    };
    assert_eq!(
        correlation.resolve(Reading {
            identity: reset,
            ..reading
        }),
        Err(Error::Revision)
    );
    for tick in [9, 101] {
        assert_eq!(
            correlation.resolve(Reading { tick, ..reading }),
            Err(Error::Coverage)
        );
    }
    for extreme in [
        Correlation {
            ns_per_tick: u64::MAX,
            ..correlation
        },
        Correlation {
            at_first: Gps(i64::MAX),
            ..correlation
        },
        Correlation {
            uncertainty_ns: u64::MAX,
            ..correlation
        },
    ] {
        assert_eq!(extreme.resolve(reading), Err(Error::Range));
    }
    println!(
        "changed calibration rejected on replay, new revision stale, straddling window uncertain"
    );
}
