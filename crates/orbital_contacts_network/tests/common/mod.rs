use orbital_contacts_network::*;
use std::num::NonZeroUsize;

pub const INPUT: &str =
    include_str!("../../../../packages/orbital_contacts/test/fixtures/network.txt");
pub const NODES: &str = "abcdg";

pub fn records() -> impl Iterator<Item = Vec<&'static str>> {
    INPUT
        .lines()
        .filter(|s| !s.starts_with('#'))
        .map(|s| s.split_whitespace().collect())
}

pub fn graph() -> (Plan, Vec<&'static str>) {
    let mut ids = vec![];
    let mut inputs = vec![];
    let mut exact = vec![];
    for fields in records() {
        let [id, kind, a, b, r, l, v, w, weight] = fields[..] else {
            continue;
        };
        if id.len() != 2 {
            continue;
        }
        ids.push(id);
        let nodes = [0, 1].map(|i| NODES.find(id.as_bytes()[i] as char).unwrap());
        let run = |rate: &str, light: &str| {
            if rate == "0" {
                vec![]
            } else {
                vec![Segment {
                    start_s: a.parse().unwrap(),
                    end_s: b.parse().unwrap(),
                    rate_bps: rate.parse().unwrap(),
                    light_s: light.parse().unwrap(),
                }]
            }
        };
        let rows = [run(r, l), run(v, w)];
        let service = if kind == "deferred" {
            Service::Deferred {
                windows: vec![(0., 9.)],
                ceilings_bps: [4., 2.],
            }
        } else {
            Service::Known(rows.clone())
        };
        exact.push(rows);
        let rf = kind == "rf";
        inputs.push(LinkInput {
            nodes,
            pools: nodes.map(|n| 2 * n + usize::from(rf)),
            rf,
            weight: weight.parse().unwrap(),
            service,
        });
    }
    let mut s = Session::new(
        5,
        [1, 3].repeat(5),
        inputs,
        Policy {
            acquisition_s: 1.,
            ..Policy::default()
        },
    )
    .unwrap();
    loop {
        let supply = s.requests().iter().map(|r| exact[r.link].clone()).collect();
        match s.advance(supply, NonZeroUsize::MIN).unwrap() {
            Step::Pending(next) => s = next,
            Step::Complete(plan) => return (plan, ids),
        }
    }
}
