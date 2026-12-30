//! Elapsed TAI seconds from J2000. All volume and rate inputs are bits and bit/s.
use orbital_data_storage_ledger::{self as fifo, Activity, Kind, Number::Float};
use orbital_mission_analysis_timeline::{Contact, Limit, Limits, Span, State, replay};

fn main() {
    let limits = Limits {
        capacity: 20.,
        reserve: 0.,
        write: 6.,
        read: 4.,
    };
    let initial = State {
        stored: 8.,
        ..State::default()
    };
    let contacts = [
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
    let spans = [
        (0., 2.5, 4., 0.),
        (2.5, 5., 2., 0.),
        (5., 9., 2., 4.),
        (9., 11., 0., 4.),
        (11., 20., 0., 0.),
        (20., 25., 4., 0.),
    ]
    .map(|(start, end, g, d)| Span {
        start,
        end,
        generation: Some(g),
        phase_rate: 0.,
        tx_cap: Some(4.),
        required: Some(d),
    });
    let result = replay(limits, initial, &spans, &contacts).unwrap();
    let issue = result.first_violation.unwrap();
    assert_eq!(
        (issue.limit, issue.start, issue.crossing),
        (Limit::Delivery, 9., 10.25)
    );
    assert_eq!(result.rows[3].reservation.unwrap().unavailable, 3.);
    assert_eq!(result.state.stored, 20.);
    let prefix = replay(limits, initial, &spans[..3], &contacts).unwrap();
    assert_eq!(
        replay(limits, prefix.state, &spans[3..], &contacts)
            .unwrap()
            .state,
        result.state
    );

    // Only the owner of the read port offers FIFO service.
    let mut rows = Vec::new();
    for row in &result.rows {
        let interval = |amount, activity| fifo::Row {
            start: Float(row.start),
            end: Float(row.end),
            amount: Float(amount),
            activity,
        };
        if row.generated > 0. {
            rows.push(interval(
                row.generated / (row.end - row.start),
                Activity::Generate {
                    source: row.span,
                    kind: if row.span == 0 {
                        Kind::Product
                    } else {
                        Kind::Continuous
                    },
                },
            ));
        }
        let span = spans[row.span];
        let service = if row.reservation.is_some() {
            let required = span.required.unwrap();
            Some((2, required, required))
        } else {
            row.contact.map(|i| (i, row.offer, span.tx_cap.unwrap()))
        };
        if let Some((contact, offer, cap)) = service {
            rows.push(interval(
                offer,
                Activity::Offer {
                    contact,
                    playback_cap: Float(cap),
                },
            ));
        }
    }
    let report = fifo::replay(&fifo::Asset {
        start: Float(0.),
        stop: Float(25.),
        capacity: Float(limits.capacity),
        max_write: Some(Float(limits.write)),
        max_read: Some(Float(limits.read)),
        initial: vec![(Float(initial.stored), None)],
        contacts: 3,
        rows,
        order: None,
    })
    .unwrap();
    assert_eq!(report.totals.backlog, Float(result.state.stored));
    assert_eq!(
        report.contacts[&2].delivered,
        Float(result.state.delivery.unwrap().delivered)
    );
    assert_eq!(
        report.contacts[&0].delivered,
        Float(result.state.downlinked)
    );
    assert_eq!(report.totals.delivered, Float(31.));
    println!(
        "20 bit stored, 10 bit allocated playback, 21 bit required playback, shortfall at 10.25 s"
    );
}
