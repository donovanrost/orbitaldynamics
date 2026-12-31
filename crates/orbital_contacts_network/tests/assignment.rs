use orbital_contacts_network::*;
use std::num::NonZeroUsize;

fn row(a: f64, b: f64, r: f64) -> Segment {
    Segment {
        start_s: a,
        end_s: b,
        rate_bps: r,
        light_s: 0.25,
    }
}
fn link(nodes: [usize; 2], service: Service) -> LinkInput {
    LinkInput {
        nodes,
        pools: nodes,
        rf: false,
        weight: 1.,
        service,
    }
}
fn deferred() -> LinkInput {
    link(
        [0, 1],
        Service::Deferred {
            windows: vec![(0., 0.), (0., 1.), (1., 2.), (3., 4.)],
            ceilings_bps: [10., 0.],
        },
    )
}
fn pending() -> Session {
    let s = Session::new(2, vec![1, 1], vec![deferred()], Policy::default()).unwrap();
    let Step::Pending(s) = s.advance(vec![], NonZeroUsize::MIN).unwrap() else {
        panic!()
    };
    assert_eq!(
        s.requests(),
        &[Request {
            link: 0,
            windows: vec![(0., 1.), (1., 2.)]
        }]
    );
    s
}
#[test]
fn checked_grid_and_streaming_brackets() {
    let rows = [(0.2, 0.4, 1.), (0.4, 1., 2.), (1., 2., 1.), (2., 2.5, 3.)];
    let times = [0., 1., 2., 3.];
    let lights = [5., 1., 2., 8.];
    let checked = light_bounds(&rows, &times, &lights).unwrap();
    let mut out = vec![];
    merge_ordered(&rows, 4, |i| times[i], |i| lights[i], |s| out.push(s)).unwrap();
    assert_eq!(checked, out);
    assert_eq!(
        out.iter().map(|s| s.light_s).collect::<Vec<_>>(),
        [5., 5., 2., 8.]
    );
    for t in [
        [0., 1., 1., 3.],
        [0., 2., 1., 3.],
        [0., 1., f64::NAN, 3.],
        [0., 1., 2., 2.25],
    ] {
        assert_eq!(light_bounds(&rows, &t, &lights), Err(Error::InvalidGrid));
    }
    assert_eq!(
        light_bounds(&rows, &times, &[-1.; 4]),
        Err(Error::InvalidGrid)
    );
    assert_eq!(
        light_bounds(&[(1., 2., 1.), (1., 3., 1.)], &times, &lights),
        Err(Error::InvalidSegment)
    );
}
#[test]
fn reject_malformed_input_and_stale_supply() {
    assert!(matches!(
        Session::new(
            2,
            vec![1, 1],
            vec![deferred()],
            Policy {
                bonus_ratio: -1.,
                ..Policy::default()
            }
        ),
        Err(Error::InvalidPolicy)
    ));
    let mut rf = deferred();
    rf.rf = true;
    assert!(matches!(
        Session::new(2, vec![1, 1], vec![rf], Policy::default()),
        Err(Error::InvalidLink)
    ));
    assert!(matches!(
        pending().advance(vec![], NonZeroUsize::MIN),
        Err(Error::InvalidSupply)
    ));
    for rows in [
        vec![row(0., 1., f64::NAN)],
        vec![row(0., 1., 2.), row(0.5, 2., 3.)],
    ] {
        assert!(matches!(
            pending().advance(vec![[rows, vec![]]], NonZeroUsize::MIN),
            Err(Error::InvalidSegment)
        ));
    }
    let supply = vec![[vec![row(0., 2., 1.)], vec![]]];
    let Step::Pending(s) = pending()
        .advance(supply.clone(), NonZeroUsize::MIN)
        .unwrap()
    else {
        panic!()
    };
    assert_eq!(s.requests()[0].windows, [(3., 4.)]);
    assert!(matches!(
        s.advance(supply, NonZeroUsize::MIN),
        Err(Error::InvalidSupply)
    ));
}

// Recompute every candidate and every holder from scratch each second.
// Unit pools and continuous positive runs let us compare the active matching
// directly without modeling the heap or the sweep's reconsideration logic.
#[test]
fn eager_and_staged_match_exhaustive_reconsideration() {
    let pairs = [[0, 1], [0, 2], [0, 3], [1, 2], [1, 3], [2, 3]];
    let mut seed = 19_u32;
    let mut random = || {
        seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
        seed >> 16
    };
    for _ in 0..64 {
        let rates: Vec<Vec<u32>> = pairs
            .iter()
            .map(|_| (0..8).map(|_| 1 + random() % 8).collect())
            .collect();
        let rows = |i: usize| {
            [
                rates[i]
                    .iter()
                    .enumerate()
                    .map(|(t, &r)| row(t as f64, t as f64 + 1., r as f64))
                    .collect(),
                vec![],
            ]
        };
        let mut expected = vec![];
        let mut held = Vec::<usize>::new();
        for (t, _) in rates[0].iter().enumerate() {
            let score = |i: usize| rates[i][t];
            let shares = |i: usize, j: usize| pairs[i].iter().any(|v| pairs[j].contains(v));
            loop {
                let best = (0..pairs.len())
                    .filter(|&i| {
                        held.iter()
                            .all(|&j| !shares(i, j) || score(i) > score(j) + 1)
                    })
                    .max_by_key(|&i| (score(i), std::cmp::Reverse(i)));
                let Some(i) = best else { break };
                held.retain(|&j| !shares(i, j));
                held.push(i);
            }
            expected.push(held.clone());
        }
        let mut events = None;
        for lazy in [false, true] {
            let inputs = pairs
                .iter()
                .enumerate()
                .map(|(i, &nodes)| {
                    link(
                        nodes,
                        if lazy {
                            Service::Deferred {
                                windows: vec![(0., 8.)],
                                ceilings_bps: [8., 0.],
                            }
                        } else {
                            Service::Known(rows(i))
                        },
                    )
                })
                .collect();
            let mut session = Session::new(
                4,
                vec![1; 4],
                inputs,
                Policy {
                    switch_penalty_bps: 1.,
                    ..Policy::default()
                },
            )
            .unwrap();
            let plan = loop {
                let supply = session.requests().iter().map(|r| rows(r.link)).collect();
                match session
                    .advance(
                        supply,
                        NonZeroUsize::new(1 + random() as usize % 4).unwrap(),
                    )
                    .unwrap()
                {
                    Step::Pending(s) => session = s,
                    Step::Complete(p) => break p,
                }
            };
            if let Some(ref e) = events {
                assert_eq!(plan.events(), e)
            } else {
                events = Some(plan.events().to_vec())
            }
            for (t, want) in expected.iter().enumerate() {
                for (i, l) in plan.links().iter().enumerate() {
                    assert_eq!(
                        l.assigned(Direction::Forward)
                            .iter()
                            .any(|r| r.start_s == t as f64),
                        want.contains(&i)
                    );
                }
            }
        }
    }
}
