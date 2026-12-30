use orbital_mission_analysis_timeline::*;

const LIMITS: Limits = Limits {
    capacity: 20.,
    reserve: 0.,
    write: 6.,
    read: 4.,
};
const CONTACTS: [Contact; 2] = [
    Contact {
        start: 2.5,
        end: 5.,
        offer: 8.,
    },
    Contact {
        start: 5.,
        end: 20.,
        offer: 8.,
    },
];
fn span(start: f64, end: f64, g: f64, d: f64) -> Span {
    Span {
        start,
        end,
        generation: Some(g),
        phase_rate: 0.,
        tx_cap: Some(4.),
        required: Some(d),
    }
}
fn initial(stored: f64) -> State {
    State {
        stored,
        ..State::default()
    }
}

#[test]
fn hand_rows() {
    for line in
        include_str!("../../../packages/orbital_mission_analysis/test/fixtures/timeline.txt")
            .lines()
            .filter(|s| !s.starts_with('#'))
    {
        let x: Vec<f64> = line
            .split_whitespace()
            .map(|s| s.parse().unwrap())
            .collect();
        let l = Limits {
            capacity: x[0],
            write: x[2],
            read: x[3],
            ..LIMITS
        };
        let s = Span {
            tx_cap: Some(x[7]),
            ..span(x[4], x[5], x[6], x[8])
        };
        let r = replay(l, initial(x[1]), &[s], &CONTACTS).unwrap();
        assert_eq!(r.rows.len(), 1);
        let a = r.rows[0];
        assert_eq!(
            [
                a.state.stored,
                a.written,
                a.downlinked,
                a.state.delivery.unwrap_or_default().delivered,
                a.state.lost,
                a.unused,
                a.capacity_margin
            ],
            x[9..]
        );
        assert_eq!(a.violated, r.first_violation.is_some());
    }
}

#[test]
fn chronological_split_restart_and_unknown() {
    let spans = [
        span(0., 0., 4., 0.),
        span(0., 5., 4., 0.),
        span(5., 15., 2., 4.),
        span(15., 86400., 0., 0.),
    ];
    let full = replay(LIMITS, initial(8.), &spans, &CONTACTS).unwrap();
    assert_eq!(
        full.rows.iter().map(|r| r.contact).collect::<Vec<_>>(),
        [None, None, Some(0), Some(1), Some(1), None]
    );
    let issue = full.first_violation.unwrap();
    assert_eq!(
        (issue.limit, issue.start, issue.crossing),
        (Limit::Delivery, 5., 14.)
    );
    assert_eq!(full.rows[3].reservation.unwrap().unavailable, 2.);
    let prefix = replay(LIMITS, initial(8.), &spans[..2], &CONTACTS).unwrap();
    let tail = replay(LIMITS, prefix.state, &spans[2..], &CONTACTS).unwrap();
    assert_eq!(tail.state, full.state);
    for (a, b) in tail.rows.iter().zip(&full.rows[3..]) {
        assert_eq!(a.state, b.state);
    }
    let st = full.state;
    assert_eq!(st.generated, st.written + st.lost);
    assert_eq!(
        8. + st.written,
        st.stored + st.downlinked + st.delivery.unwrap().delivered
    );
    for field in 0..3 {
        let mut unknown = spans;
        let s = &mut unknown[2];
        match field {
            0 => s.generation = None,
            1 => s.tx_cap = None,
            _ => s.required = None,
        }
        let r = replay(LIMITS, initial(8.), &unknown, &CONTACTS).unwrap();
        assert_eq!(r.unknown, Some((2, 5.)));
        assert_eq!(r.state, prefix.state);
        assert_eq!(r.first_violation, None);
    }
}

#[test]
fn bounds_and_transactional_errors() {
    let s = span(0., 10., 4., 0.);
    let l = Limits {
        reserve: 4.,
        ..LIMITS
    };
    let r = replay(l, initial(8.), &[s], &[]).unwrap();
    let v = r.first_violation.unwrap();
    assert_eq!((v.limit, v.crossing), (Limit::Reserve, 2.));
    assert_eq!(
        replay(l, initial(19.), &[s], &[])
            .unwrap()
            .first_violation
            .unwrap()
            .crossing,
        0.
    );
    assert_eq!(
        replay(LIMITS, initial(8.), &[s], &[])
            .unwrap()
            .first_violation
            .unwrap()
            .crossing,
        3.
    );
    let r = replay(
        Limits { read: 0., ..l },
        initial(0.),
        &[span(0., 2., 0., 4.)],
        &[],
    )
    .unwrap();
    assert_eq!(r.first_violation.unwrap().limit, Limit::Read);
    assert_eq!(r.rows[0].reservation.unwrap().unavailable, 8.);
    assert_eq!(replay(l, initial(8.), &[s, s], &[]), Err(Error::Span(1)));
    assert_eq!(
        replay(l, initial(8.), &[s], &[CONTACTS[0]; 2]),
        Err(Error::Contact(1))
    );
    for x in [f64::INFINITY, f64::NAN, -1., 1e16] {
        assert_eq!(
            replay(l, initial(8.), &[s, span(10., 12., x, 0.)], &[]),
            Err(Error::Span(1))
        );
    }
    let a = replay(l, initial(0.), &[span(0., 10., 0.3, 0.)], &[]).unwrap();
    let b = replay(
        l,
        initial(0.),
        &[span(0., 3., 0.3, 0.), span(3., 10., 0.3, 0.)],
        &[],
    )
    .unwrap();
    assert!((a.state.stored - b.state.stored).abs() < 1e-12);
}
