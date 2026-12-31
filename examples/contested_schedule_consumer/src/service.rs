use super::{numbers, rows};
use orbital_contacts_capacity::{Group, Member, pack};
use orbital_contacts_contention::{
    Candidate, Contact, Resolution, Rule, Tie, Window, group, resolve,
};
use orbital_contacts_network::*;
use orbital_data_storage_ledger as fifo;
use std::num::NonZeroUsize;

pub fn station(start: i32, stop: i32) -> &'static str {
    let capacity = rows("capacity").next().unwrap()[0].parse().unwrap();
    let bids: Vec<_> = rows("bid").collect();
    let windows: Vec<_> = bids
        .iter()
        .map(|r| Window {
            contact: Contact {
                id: r[0].as_bytes(),
                station: b"equator_prime",
                spacecraft: r[1].as_bytes(),
                start: start.into(),
                end: stop.into(),
                ..Default::default()
            },
            station_kind: Default::default(),
        })
        .collect();
    let groups = group(&windows).unwrap();
    assert_eq!(groups.len(), 1);
    let candidates: Vec<_> = groups[0]
        .members
        .iter()
        .map(|&i| Candidate {
            contact: windows[i].contact,
            score: bids[i][2].parse().unwrap(),
            ..Default::default()
        })
        .collect();
    let choices = resolve(
        std::slice::from_ref(&candidates),
        Rule::Score,
        &[Tie::Start, Tie::Id],
    )
    .unwrap();
    let Resolution::Selected { selected, deferred } = &choices[0] else {
        panic!("ambiguous")
    };
    let id = |i: usize| candidates[i].contact.id;
    let packed = pack(
        &[Group {
            members: candidates
                .iter()
                .enumerate()
                .map(|(i, c)| Member {
                    id: c.contact.id,
                    capacity,
                    demand: Some(bids[groups[0].members[i]][3].parse().unwrap()),
                })
                .collect(),
            selected: vec![id(*selected)],
            deferred: deferred.iter().copied().map(id).collect(),
        }],
        None,
    )
    .unwrap();
    let p = &packed[0];
    assert_eq!(
        p.limited.iter().copied().map(id).collect::<Vec<_>>(),
        [b"b", b"c"]
    );
    assert_eq!((p.used, p.unused, p.promoted.len()), (capacity, 0., 0));
    let [i] = p.retained[..] else {
        panic!("one station")
    };
    bids[groups[0].members[i]][0]
}

const MB: i32 = 8_000_000;
#[derive(Debug, Clone)]
pub struct Trace {
    pub hops: Vec<Hop>,
    pub delivered: i32,
    pub remaining: i32,
}
fn admissible(initial: i32, capacity: i32, request: i32) -> bool {
    request > 0 && request <= initial && initial <= capacity
}

pub fn book(choice: Option<&str>, start: i32, stop: i32) -> Trace {
    use fifo::{Activity, Number::Integer as I, Row};
    let [initial, capacity, request, bundle] = numbers("store");
    assert!(admissible(initial, capacity, request));
    assert!(!admissible(request - 1, capacity, request));
    assert!(!admissible(initial, initial - 1, request));
    let mut hops = vec![];
    let mut bits = 0;
    if let Some(id) = choice {
        assert_eq!(id, "a");
        let segment = Segment {
            start_s: start.into(),
            end_s: stop.into(),
            rate_bps: f64::from(MB / 2),
            light_s: 0.,
        };
        let link = LinkInput {
            nodes: [0, 1],
            pools: [0, 1],
            rf: true,
            weight: 1.,
            service: Service::Known([vec![segment], vec![]]),
        };
        let session = Session::new(2, vec![1, 1], vec![link], Policy::default()).unwrap();
        let Step::Complete(plan) = session.advance(vec![], NonZeroUsize::MIN).unwrap() else {
            unreachable!()
        };
        let path = plan
            .path(
                start.into(),
                0,
                &[1],
                Options {
                    metric: Metric::Latency,
                    processing_s: 0.,
                },
            )
            .unwrap();
        assert_eq!(path.links, [0]);
        let flow = |deadline| Flow {
            source: 0,
            sinks: vec![1],
            bits: u64::try_from(request * MB).unwrap(),
            bundle_bits: u64::try_from(bundle * MB).unwrap(),
            release_s: start.into(),
            deadline_s: deadline,
        };
        let result = Bookings::new(&plan)
            .deliver(&[flow((start + 29).into()), flow(stop.into())], 0.)
            .unwrap();
        assert!(result[0].is_empty());
        for b in &result[1] {
            let [hop] = b.hops[..] else {
                panic!("direct only")
            };
            assert_eq!(
                (hop.direction, hop.link, b.arrival_s),
                (Direction::Forward, 0, hop.end_s)
            );
            assert_eq!(b.bits, u64::try_from(bundle * MB).unwrap());
            bits += i32::try_from(b.bits).unwrap();
            hops.push(hop);
        }
    }
    let rate = I(i128::from(MB / 2));
    let ledger = fifo::replay(&fifo::Asset {
        start: I(0),
        stop: I(300),
        capacity: I(i128::from(capacity) * i128::from(MB)),
        max_write: None,
        max_read: None,
        initial: vec![(I(i128::from(initial) * i128::from(MB)), None)],
        contacts: 1,
        order: None,
        rows: hops
            .iter()
            .map(|h| Row {
                start: fifo::Number::Float(h.start_s),
                end: fifo::Number::Float(h.end_s),
                amount: rate,
                activity: Activity::Offer {
                    contact: 0,
                    playback_cap: rate,
                },
            })
            .collect(),
    })
    .unwrap();
    assert_eq!(ledger.totals.delivered, I(bits.into()));
    let remaining = initial - bits / MB;
    assert_eq!(
        ledger.totals.backlog,
        I(i128::from(remaining) * i128::from(MB))
    );
    Trace {
        hops,
        delivered: bits / MB,
        remaining,
    }
}
