use orbital_contacts_network::*;
use std::cmp::Reverse;
use std::num::NonZeroUsize;

const INPUT: &str = include_str!("../network.txt");

fn records(key: &str) -> impl Iterator<Item = Vec<&'static str>> + '_ {
    INPUT
        .lines()
        .filter(|line| !line.starts_with('#'))
        .map(|line| line.split_whitespace().collect::<Vec<_>>())
        .filter(move |r| {
            if key == "link" {
                r[0].len() == 2
            } else {
                r[0] == key
            }
        })
}

fn assign(lazy: bool) -> Result<(Plan, Vec<&'static str>), Error> {
    let mut links: Vec<_> = records("link").collect();
    links.sort_by_key(|r| r[0]);
    let mut ids = vec![];
    let mut inputs = vec![];
    let mut service = vec![];
    for r in links {
        let id = r[0];
        ids.push(id);
        let nodes = [0, 1].map(|i| "abcdg".find(id.as_bytes()[i] as char).unwrap());
        let rf = r[1] == "rf";
        let number = |i: usize| r[i].parse::<f64>().unwrap();
        let run = |i| {
            if number(i) > 0. {
                vec![Segment {
                    start_s: number(2),
                    end_s: number(3),
                    rate_bps: number(i),
                    light_s: number(i + 1),
                }]
            } else {
                vec![]
            }
        };
        let rows = [run(4), run(6)];
        let input = if lazy && r[1] == "deferred" {
            Service::Deferred {
                windows: vec![(number(2), number(3))],
                ceilings_bps: [number(4), number(6)],
            }
        } else {
            Service::Known(rows.clone())
        };
        service.push(rows);
        inputs.push(LinkInput {
            nodes,
            pools: nodes.map(|n| n * 2 + usize::from(rf)),
            rf,
            weight: number(8),
            service: input,
        });
    }
    let policy = Policy {
        acquisition_s: 1.,
        ..Policy::default()
    };
    let mut session = Session::new(5, [1, 3].repeat(5), inputs, policy)?;
    loop {
        let supply = session
            .requests()
            .iter()
            .map(|r| {
                assert_eq!((ids[r.link], r.windows.as_slice()), ("ab", &[(0., 9.)][..]));
                service[r.link].clone()
            })
            .collect();
        match session.advance(supply, NonZeroUsize::MIN)? {
            Step::Pending(next) => session = next,
            Step::Complete(plan) => return Ok((plan, ids)),
        }
    }
}

fn main() -> Result<(), Error> {
    let (plan, ids) = assign(true)?;
    let (eager, _) = assign(false)?;
    assert_eq!(plan.events(), eager.events());
    for (a, b) in plan.links().iter().zip(eager.links()) {
        for d in Direction::BOTH {
            assert_eq!(a.assigned(d), b.assigned(d));
        }
    }
    for (time, short, wide) in [
        (1., vec!["ab", "bg"], vec!["ab", "bg"]),
        (2., vec!["ag"], vec!["ab", "bg"]),
        (4., vec![], vec![]),
        (5., vec!["ac", "cg"], vec!["ac", "cg"]),
        (9., vec![], vec![]),
    ] {
        for (metric, want) in [(Metric::Latency, short), (Metric::Widest, wide)] {
            let options = Options {
                metric,
                processing_s: 0.,
            };
            let path = plan.path(time, 0, &[4], options)?;
            assert_eq!(path.snapshot.route.is_none(), want.is_empty());
            if path.snapshot.route.is_some() {
                assert_eq!(path.links.iter().map(|&i| ids[i]).collect::<Vec<_>>(), want);
            }
        }
    }
    let mut jobs: Vec<_> = records("flow").collect();
    jobs.sort_by_key(|r| {
        (
            r[2].parse::<u32>().unwrap(),
            Reverse(r[3].parse::<i32>().unwrap()),
            r[1],
        )
    });
    let flows: Vec<_> = jobs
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
    let mut book = Bookings::new(&plan);
    let results = book.deliver(&flows, 0.)?;
    assert_eq!(results, Bookings::new(&plan).deliver(&flows, 0.)?);
    let mut expected = records("bundle");
    for ((r, f), bundles) in jobs.iter().zip(&flows).zip(results) {
        let bits: u64 = bundles.iter().map(|b| b.bits).sum();
        let first = bundles.iter().map(|b| b.arrival_s).reduce(f64::min);
        let last = bundles.iter().map(|b| b.arrival_s).reduce(f64::max);
        let completion = last.filter(|_| bits == f.bits).map(|t| t - f.release_s);
        let mean = (bits > 0).then(|| {
            bundles
                .iter()
                .map(|b| b.bits as f64 * (b.arrival_s - f.release_s))
                .sum::<f64>()
                / bits as f64
        });
        assert_eq!(bits, r[7].parse::<u64>().unwrap());
        assert_eq!(last.unwrap_or(-1.), r[8].parse::<f64>().unwrap());
        match r[1] {
            "x" => assert_eq!((first, mean, completion), (Some(2.5), Some(1.75), Some(2.))),
            "a" => assert_eq!((first, mean, completion), (Some(8.5), Some(3.5), Some(3.5))),
            "b" => assert_eq!((first, mean, completion), (Some(9.), Some(4.), None)),
            _ => assert_eq!((first, mean, completion), (None, None, None)),
        }
        for b in bundles {
            let e = expected.next().unwrap();
            assert_eq!((r[1], b.bits), (e[1], e[2].parse().unwrap()));
            assert_eq!(b.hops.len(), 2);
            for (h, fields) in b.hops.iter().zip(e[3..].chunks_exact(3)) {
                assert_eq!(
                    (ids[h.link], h.direction, h.start_s, h.end_s),
                    (
                        fields[0],
                        Direction::Forward,
                        fields[1].parse().unwrap(),
                        fields[2].parse().unwrap()
                    )
                );
                assert_eq!(h.arrival_s, h.end_s + 0.25);
            }
        }
        println!(
            "{} delivered {bits} bits, mean latency {mean:?} seconds",
            r[1]
        );
    }
    assert!(expected.next().is_none());
    for r in records("residual") {
        let i = ids.iter().position(|id| *id == r[1]).unwrap();
        for d in Direction::BOTH {
            let used = book.intervals(i, d)?;
            let residual: f64 = plan.links()[i]
                .assigned(d)
                .iter()
                .map(|s| {
                    let booked: f64 = used
                        .iter()
                        .map(|&(a, b)| (b.min(s.end_s) - a.max(s.start_s)).max(0.))
                        .sum();
                    (s.end_s - s.start_s - booked) * s.rate_bps
                })
                .sum();
            assert_eq!(residual, r[2 + d as usize].parse::<f64>().unwrap());
        }
    }
    for (via, t, bits, status) in [
        (1, 1., 4, Status::Delivered),
        (3, 1., 4, Status::Unassigned),
        (1, 1., 20, Status::InsufficientCapacity),
        (1, 9., 4, Status::MissingService),
    ] {
        assert_eq!(
            plan.chain(&[0, via, 4], Some(4), t, bits, 0.)?.status,
            status
        );
    }
    Ok(())
}
