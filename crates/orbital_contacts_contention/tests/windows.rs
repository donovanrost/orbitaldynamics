use orbital_contacts_contention::*;

fn window(id: &'static [u8], station: &'static [u8], start: f64, end: f64) -> Window<'static> {
    Window {
        contact: Contact {
            id,
            station,
            spacecraft: b"sat",
            start,
            end,
            ..Default::default()
        },
        station_kind: StationKind::Text,
    }
}

#[test]
fn nested_chain_and_filtered_ordinals() {
    let rows = [
        window(b"a", b"s", 0., 4.),
        window(b"b", b"s", 1., 2.),
        window(b"c", b"s", 3., 6.),
        window(b"d", b"s", 4., 7.),
        window(b"e", b"s", 7., 8.),
        window(b"f", b"s", 9., 12.),
        window(b"g", b"t", 10., 11.),
        window(b"h", b"s", 10., 10.),
        window(b"i", b"s", 11., 8.),
    ];
    let groups = group(&rows).unwrap();
    assert_eq!(groups.len(), 3);
    assert_eq!(groups[0].members, [0, 1, 2, 3]);
    assert_eq!(
        groups[0].metrics,
        Metrics {
            window: 7.,
            total: 11.,
            overlap: 4.,
            peak: 2,
            pairs: 3
        }
    );
    assert_eq!(groups[1].ordinal, 2);
    assert_eq!(groups[1].members, [5, 7, 8]);
    assert_eq!(
        groups[1].metrics,
        Metrics {
            window: 3.,
            total: 3.,
            overlap: 0.,
            peak: 1,
            pairs: 0
        }
    );
    assert_eq!(groups[2].scope, Scope::Spacecraft);
    assert_eq!(groups[2].ordinal, 1);
    assert_eq!(groups[2].members, [5, 7, 6, 8]);
}

#[test]
fn tied_duplicates_reverse_only_in_grouping() {
    let w = window(b"same", b"s", 0., 1.);
    let g = group(&[w, w]).unwrap();
    assert_eq!(g[0].members, [1, 0]);
    let a = Candidate {
        contact: w.contact,
        ..Default::default()
    };
    assert_eq!(
        resolve(&[vec![a, a]], Rule::Score, &[]).unwrap(),
        [Resolution::Ambiguous {
            order: vec![0, 1],
            duplicates: vec![0]
        }]
    );
}

#[test]
fn policy_and_stable_fallback() {
    let a = Candidate {
        contact: window(b"a", b"s", 1., 4.).contact,
        score: 2.,
        command: 1.,
        ..Default::default()
    };
    let b = Candidate {
        contact: window(b"b", b"s", 0., 3.).contact,
        score: 1.,
        priority: 1.,
        reservation: 1.,
        ..Default::default()
    };
    for (rule, first) in [
        (Rule::Score, 0),
        (Rule::StartScore, 1),
        (Rule::PriorityScore, 1),
        (Rule::PriorityStartScore, 1),
    ] {
        assert_eq!(
            resolve(&[vec![a, b]], rule, &[]).unwrap(),
            [Resolution::Selected {
                selected: first,
                deferred: vec![1 - first]
            }]
        );
    }
    for (tie, first) in [
        (Tie::Command, 0),
        (Tie::Reservation, 1),
        (Tie::Id, 0),
        (Tie::Start, 1),
    ] {
        assert_eq!(
            resolve(
                &[vec![a, Candidate { score: 2., ..b }]],
                Rule::Score,
                &[tie]
            )
            .unwrap(),
            [Resolution::Selected {
                selected: first,
                deferred: vec![1 - first]
            }]
        );
    }
}

#[test]
fn errors_reject_the_batch() {
    let w = window(b"x", b"s", 0., f64::MAX);
    assert_eq!(group(&[w, w]), Err(Error::Overflow));
    assert_eq!(
        group(&[w, window(b"y", b"t", f64::NAN, 1.)]),
        Err(Error::NonFinite)
    );
    assert_eq!(
        resolve(
            &[
                vec![],
                vec![Candidate {
                    contact: w.contact,
                    priority: f64::INFINITY,
                    ..Default::default()
                }]
            ],
            Rule::Score,
            &[]
        ),
        Err(Error::NonFinite)
    );
}
