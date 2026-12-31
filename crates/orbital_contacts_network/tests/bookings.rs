mod common;
use orbital_contacts_network::*;
use std::collections::HashSet;

// One slot is 1/8 second. This fixture has constant rate and light within
// each direction. Try every start slot and every simple path, including waits.
type Busy = HashSet<(usize, Direction, usize)>;
fn best(
    plan: &Plan,
    busy: &Busy,
    source: usize,
    ready: usize,
    bits: u64,
    deadline: usize,
    seen: u32,
) -> Option<(usize, Vec<Hop>)> {
    if source == 4 {
        return Some((ready, vec![]));
    }
    let mut result = None;
    for (i, l) in plan.links().iter().enumerate() {
        for d in Direction::BOTH {
            let next = l.nodes[1 - d as usize];
            if l.nodes[d as usize] != source || seen & (1 << next) != 0 {
                continue;
            }
            for s in l.assigned(d) {
                let slots = bits as usize * 8 / s.rate_bps as usize;
                for start in ready..deadline {
                    let end = start + slots;
                    let arrival = end + (s.light_s * 8.) as usize;
                    if arrival > deadline
                        || (start as f64) < s.start_s * 8.
                        || end as f64 > s.end_s * 8.
                        || (start..end).any(|t| busy.contains(&(i, d, t)))
                    {
                        continue;
                    }
                    if let Some((finish, mut hops)) = best(
                        plan,
                        busy,
                        next,
                        arrival,
                        bits,
                        deadline,
                        seen | (1 << next),
                    ) {
                        if result.as_ref().is_none_or(|(t, _)| finish < *t) {
                            hops.insert(
                                0,
                                Hop {
                                    link: i,
                                    direction: d,
                                    start_s: start as f64 / 8.,
                                    end_s: end as f64 / 8.,
                                    arrival_s: arrival as f64 / 8.,
                                },
                            );
                            result = Some((finish, hops));
                        }
                    }
                }
            }
        }
    }
    result
}

#[test]
fn ordered_ledger_and_replay() {
    let (plan, ids) = common::graph();
    let mut input: Vec<_> = common::records().filter(|r| r[0] == "flow").collect();
    input.sort_by_key(|r| {
        (
            r[2].parse::<i32>().unwrap(),
            -r[3].parse::<i32>().unwrap(),
            r[1],
        )
    });
    let flows: Vec<_> = input
        .iter()
        .map(|r| Flow {
            source: 0,
            sinks: vec![4],
            release_s: r[2].parse().unwrap(),
            bits: r[4].parse().unwrap(),
            bundle_bits: r[5].parse().unwrap(),
            deadline_s: r[6].parse().unwrap(),
        })
        .collect();
    let mut ledger = Bookings::new(&plan);
    let mut bad = flows.clone();
    bad.last_mut().unwrap().bundle_bits = 0;
    assert_eq!(ledger.deliver(&bad, 0.), Err(Error::InvalidQuery));
    let actual = ledger.deliver(&flows, 0.).unwrap();
    let mut busy = Busy::new();
    for (f, bundles) in flows.iter().zip(&actual) {
        let mut expected = vec![];
        let mut left = f.bits;
        while left > 0 {
            let bits = f.bundle_bits.min(left);
            left -= bits;
            if let Some((end, hops)) = best(
                &plan,
                &busy,
                0,
                (f.release_s * 8.) as usize,
                bits,
                (f.deadline_s * 8.) as usize,
                1,
            ) {
                for h in &hops {
                    for t in (h.start_s * 8.) as usize..(h.end_s * 8.) as usize {
                        assert!(busy.insert((h.link, h.direction, t)));
                    }
                }
                expected.push(Bundle {
                    bits,
                    arrival_s: end as f64 / 8.,
                    hops,
                });
            }
        }
        assert_eq!(*bundles, expected);
    }
    for r in common::records().filter(|r| r[0] == "residual") {
        let i = ids.iter().position(|id| *id == r[1]).unwrap();
        for d in Direction::BOTH {
            let slots = ledger.intervals(i, d).unwrap();
            let mut remaining = 0.;
            for s in plan.links()[i].assigned(d) {
                for t in (s.start_s * 8.) as usize..(s.end_s * 8.) as usize {
                    let time = t as f64 / 8.;
                    let booked = slots.iter().any(|&(a, b)| a <= time && time < b);
                    assert_eq!(booked, busy.contains(&(i, d, t)));
                    if !booked {
                        remaining += s.rate_bps / 8.;
                    }
                }
            }
            assert_eq!(remaining, r[2 + d as usize].parse::<f64>().unwrap());
        }
    }
    std::thread::scope(|scope| {
        let replay = scope.spawn(|| Bookings::new(&plan).deliver(&flows, 0.).unwrap());
        for (via, release, bits, want) in [
            (1, 1., 4, Status::Delivered),
            (3, 1., 4, Status::Unassigned),
            (1, 1., 20, Status::InsufficientCapacity),
            (1, 9., 4, Status::MissingService),
        ] {
            assert_eq!(
                plan.chain(&[0, via, 4], Some(4), release, bits, 0.)
                    .unwrap()
                    .status,
                want
            );
        }
        let missing = plan.chain(&[0, 1, 4], None, 1., 4, 0.).unwrap();
        assert_eq!(missing.status, Status::MissingService);
        assert_eq!(missing.hops.len(), 1);
        assert_eq!(actual, replay.join().unwrap());
    });
}
