//! Exhaustive checks on primitive fixture rows. No planner or booking calls.
use super::{numbers, rows, service::Trace};

fn fields(line: &str) -> Vec<f64> {
    line.split([',', ' ']).map(|s| s.parse().unwrap()).collect()
}

pub fn geometry() -> f64 {
    let frames: Vec<_> = include_str!("../frames.820497600")
        .lines()
        .map(fields)
        .collect();
    let resources: Vec<_> = include_str!("../resources.820497600")
        .lines()
        .map(fields)
        .collect();
    assert_eq!((frames.len(), resources.len()), (101, 600));
    assert!((resources[119][0] - 1200.).abs() < 1e-6 && resources[119][3] > 20.);
    assert_eq!(resources.iter().position(|r| r[3] < 20.), Some(237));
    let visible = |local: i32| {
        let time = f64::from(1501 + local);
        let anchor = resources.partition_point(|r| r[0] <= time) / 6;
        let p = &frames[anchor];
        let radius = p[0].hypot(p[1]).hypot(p[2]);
        for angle in [0_f64, 0.01, -0.01] {
            let x = p[0] * angle.cos() - p[1] * angle.sin();
            assert!(x >= p[0] - 0.011 * radius);
        }
        p[0] - 0.011 * radius > 6378.137
    };
    let [start, full, _, _, _] = numbers("grant");
    assert!((start..full).all(visible));
    assert!(!visible(900));
    resources[119][3] / 100.
}

fn optimum() -> (i32, Vec<&'static str>) {
    let visits: Vec<_> = rows("visit")
        .map(|r| {
            (
                r[0],
                r[1],
                usize::from(r[2] == "blue"),
                r[3].parse::<i32>().unwrap(),
                r[4].parse::<i32>().unwrap(),
            )
        })
        .collect();
    let mut best = (0, vec![]);
    for mask in 0..1 << visits.len() {
        let mut totals = [0, 0];
        let mut ids = vec![];
        let mut valid = true;
        for (i, &(id, sat, site, a, b)) in visits.iter().enumerate() {
            if mask & (1 << i) == 0 {
                continue;
            }
            for (j, &(_, other, target, c, d)) in visits[..i].iter().enumerate() {
                let gap = if target == site { 0 } else { 10 };
                if mask & (1 << j) != 0 && sat == other && b + gap > c && d + gap > a {
                    valid = false;
                }
            }
            totals[site] += b - a;
            ids.push(id);
        }
        let score = 2 * totals[0].min(14) + totals[1].min(10);
        if valid && score > best.0 {
            ids.sort_unstable();
            best = (score, ids);
        }
    }
    best
}

fn replay(trace: &Trace, end: i32) -> bool {
    let [start, _, _, release, turn] = numbers("grant");
    let [initial, capacity, request, bundle] = numbers("store");
    if initial > capacity || request > initial || start < release + turn {
        return false;
    }
    const SECONDS_PER_MB: i32 = 2; // 4 Mbit/s, decimal MB
    let mut cursor = start;
    let mut left = initial;
    // First deadline is one second too early. Subsequent complete bundles
    // may finish exactly at the revised endpoint.
    for deadline in [start + 29, end] {
        while cursor + SECONDS_PER_MB * bundle <= deadline && initial - left + bundle <= request {
            let Some(h) = trace
                .hops
                .get(usize::try_from((initial - left) / bundle).unwrap())
            else {
                return false;
            };
            if h.start_s != f64::from(cursor)
                || h.end_s != f64::from(cursor + SECONDS_PER_MB * bundle)
            {
                return false;
            }
            cursor += SECONDS_PER_MB * bundle;
            left -= bundle;
        }
    }
    left == trace.remaining
        && initial - left == trace.delivered
        && trace.hops.len() == usize::try_from(trace.delivered / bundle).unwrap()
}

pub fn check(case: &[&str], ids: &[&str], trace: &Trace) {
    let expected = rows("expect").next().unwrap();
    assert_eq!(optimum(), (36, expected.clone()));
    assert_eq!(ids, expected);
    let capacity: f64 = rows("capacity").next().unwrap()[0].parse().unwrap();
    let bids: Vec<_> = rows("bid").collect();
    let best = (0_u32..1 << bids.len())
        .filter(|&m| {
            bids.iter()
                .enumerate()
                .filter(|(i, _)| m & (1 << i) != 0)
                .map(|(_, r)| r[3].parse::<f64>().unwrap())
                .sum::<f64>()
                <= capacity
        })
        .max_by_key(|&m| {
            bids.iter()
                .enumerate()
                .filter(|(i, _)| m & (1 << i) != 0)
                .map(|(_, r)| r[2].parse::<i32>().unwrap())
                .sum::<i32>()
        })
        .unwrap();
    assert_eq!(best.count_ones(), 1);
    assert_eq!(bids[best.trailing_zeros() as usize][0], "a");
    let n = |i: usize| case[i].parse::<i32>().unwrap();
    assert!(replay(trace, n(1)));
    assert_eq!(
        (
            trace.delivered,
            trace.remaining,
            numbers::<4>("store")[2] - trace.delivered
        ),
        (n(2), n(3), n(4))
    );
    if let Some(&hop) = trace.hops.first() {
        let mut bad = trace.clone();
        bad.hops[0].start_s += 1.;
        assert!(!replay(&bad, n(1)));
        let mut duplicate = trace.clone();
        duplicate.hops.push(hop);
        assert!(!replay(&duplicate, n(1)));
    }
}

pub fn order(
    offers: &[orbital_replanning_repair::replacement::Offer],
    rank: &orbital_replanning_repair::replacement::Ranking,
) {
    assert_eq!(offers.len(), rank.order.len());
    for (offer, projected) in offers.iter().zip(&rank.rows) {
        let penalty = if offer.station_pressure { 103.0 } else { 101.5 };
        assert_eq!(projected.score.as_f64(), offer.score.as_f64() - penalty);
    }
    for (position, &index) in rank.order.iter().enumerate() {
        let row = &offers[index];
        // Equal timing and evidence within each pair cancel in the comparison.
        let ahead = offers
            .iter()
            .filter(|o| {
                (o.semantic_match && !row.semantic_match)
                    || (o.semantic_match == row.semantic_match
                        && (o.score.as_f64() > row.score.as_f64()
                            || (o.score == row.score && o.id < row.id)))
            })
            .count();
        assert_eq!(position, ahead);
    }
}
