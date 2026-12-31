//! One small advisory calendar. All time coordinates below are local SI seconds.
mod oracle;
mod repair;
mod service;
use orbital_mission_analysis_scheduling::{self as scheduling, Number::Integer as N, Window};
use orbital_optimization_ranking::{Candidate, Direction, Score, rank};
use orbital_optimization_search::neighborhood::{Axis, Number::Integer, Outcome, generate};
use std::time::Instant;

fn rows(key: &str) -> impl Iterator<Item = Vec<&'static str>> + '_ {
    include_str!("calendar.txt")
        .lines()
        .map(|l| l.split_whitespace().collect::<Vec<_>>())
        .filter(move |r| r.first() == Some(&key))
        .map(|r| r[1..].to_vec())
}
fn numbers<const K: usize>(key: &str) -> [i32; K] {
    rows(key)
        .next()
        .unwrap()
        .iter()
        .map(|s| s.parse().unwrap())
        .collect::<Vec<_>>()
        .try_into()
        .unwrap()
}

fn search(limit: i32) -> (i32, i32) {
    let axis = |name, value, upper| Axis {
        name,
        value: Integer(value),
        step: Integer(1),
        bounds: Some((Integer(1), Integer(upper))),
    };
    let mut axes = [axis(b"slots" as &[u8], 2, 3), axis(b"priority", 1, 2)];
    let poll = generate(&mut axes, 4).unwrap();
    let mut plans = vec![(0, [1, 2])];
    for a in poll.attempts {
        if a.outcome == Outcome::Offered {
            let mut p = [1, 2];
            let Integer(to) = a.to else { unreachable!() };
            p[a.axis] = i32::try_from(to).unwrap();
            plans.push((a.generation, p));
        } else {
            assert_eq!((a.generation, a.outcome), (1, Outcome::BelowMinimum));
        }
    }
    assert_eq!(plans, [(0, [1, 2]), (2, [2, 2]), (3, [1, 1]), (4, [1, 3])]);
    let choices: Vec<_> = plans
        .iter()
        .zip(["seed", "raise", "short", "long"])
        .map(|(&(generation, [p, s]), id)| Candidate {
            generation,
            id: id.as_bytes(),
            score: Score::Integer((10 * p + 15 * s).into()),
            eligible: s * 15 <= limit,
        })
        .collect();
    let index = rank(&choices, Direction::Maximize, 0)
        .unwrap()
        .ranking
        .selected
        .unwrap();
    assert_eq!(
        (
            choices[index].generation,
            choices[index].score,
            choices[3].score,
            choices[3].eligible
        ),
        (2, Score::Integer(50), Score::Integer(55), false)
    );
    let [priority, slots] = plans[index].1;
    (priority, slots * 15)
}

fn visits(windows: &[Window], priority: i32) -> Vec<&str> {
    let sites = [(14, priority), (10, 1)].map(|(d, p)| scheduling::Site {
        demand_s: N(d),
        priority: N(p.into()),
    });
    let proposal = scheduling::plan(
        windows,
        &sites,
        scheduling::Policy {
            site_change_s: N(10),
            ..Default::default()
        },
        None,
    )
    .unwrap();
    let mut ids: Vec<_> = proposal
        .bookings
        .iter()
        .map(|b| windows[b.index].id.as_str())
        .collect();
    ids.sort_unstable();
    assert_eq!(
        proposal
            .remaining
            .iter()
            .map(|s| s.demand_s)
            .collect::<Vec<_>>(),
        [N(0), N(2)]
    );
    ids
}

fn run(report: bool, soc: f64) -> [u128; 10] {
    let total = Instant::now();
    let mut t = Instant::now();
    let mut elapsed = || {
        let ns = t.elapsed().as_nanos();
        t = Instant::now();
        ns
    };
    let [start, full, cut, release, turn] = numbers("grant");
    let (priority, duration) = search(cut - start);
    assert_eq!(start + duration, cut);
    let search_ns = elapsed();
    let windows: Vec<_> = rows("visit")
        .map(|r| Window {
            id: r[0].into(),
            asset: r[1].into(),
            site: usize::from(r[2] == "blue"),
            start_s: N(r[3].parse().unwrap()),
            end_s: N(r[4].parse().unwrap()),
            credit: None,
            costs: Default::default(),
        })
        .collect();
    let selected = visits(&windows, priority);
    let plan_ns = elapsed();
    let mut times = [search_ns, plan_ns, 0, 0, 0, 0, 0, 0, 0, 0];
    for r in rows("case") {
        let stop = match r[0] {
            "original" => full,
            "shortened" => start + duration,
            "withdrawn" => start,
            _ => unreachable!(),
        };
        let active = stop > start;
        let winner = if active {
            assert!(release + turn <= start);
            Some(service::station(start, stop))
        } else {
            None
        };
        times[2] += elapsed();
        let (choice, stages) = repair::choose(&selected, winner, start, stop, soc);
        for (i, ns) in stages.into_iter().enumerate() {
            times[3 + i] += ns
        }
        elapsed();
        let trace = service::book(choice, start, stop);
        times[7] += elapsed();
        oracle::check(&r, &selected, &trace);
        times[8] += elapsed();
        if report {
            println!("{} {selected:?} {trace:?}", r[0]);
        }
    }
    times[9] = total.elapsed().as_nanos();
    times
}
fn main() {
    let soc = oracle::geometry();
    run(true, soc);
    if std::env::args().nth(1).as_deref() == Some("--measure") {
        let samples: Vec<_> = (0..101)
            .map(|_| std::hint::black_box(run(false, soc)))
            .collect();
        for (i, label) in [
            "search", "visits", "station", "filter", "rank", "terms", "strategy", "delivery",
            "oracle", "total",
        ]
        .iter()
        .enumerate()
        {
            let mut ns: Vec<u128> = samples.iter().map(|s| s[i]).collect();
            ns.sort_unstable();
            println!("{label} min/median/max ns {} {} {}", ns[0], ns[50], ns[100]);
        }
    }
}
