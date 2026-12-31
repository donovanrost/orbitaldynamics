mod common;
use orbital_contacts_network::*;

struct Edge {
    link: usize,
    from: usize,
    to: usize,
    rate: f64,
    light: f64,
}

fn enumerate(edges: &[Edge], source: usize, seen: &mut Vec<usize>) -> Vec<(Vec<usize>, f64, f64)> {
    if source == 4 {
        return vec![(vec![], 0., f64::INFINITY)];
    }
    seen.push(source);
    let mut paths = vec![];
    for edge in edges {
        if edge.from != source || seen.contains(&edge.to) {
            continue;
        }
        for (mut links, latency, width) in enumerate(edges, edge.to, seen) {
            links.insert(0, edge.link);
            paths.push((links, latency + edge.light + 0.25, width.min(edge.rate)));
        }
    }
    seen.pop();
    paths
}

#[test]
fn simple_paths_at_every_change() {
    let (plan, _) = common::graph();
    let epochs = [0., 1., 2., 2., 3., 4., 5., 8.75, 9., 10.];
    let sources = [4, 1, 2, 3, 0];
    for metric in [Metric::Latency, Metric::Widest] {
        let options = Options {
            metric,
            processing_s: 0.25,
        };
        let mut batch = vec![None; epochs.len() * sources.len()];
        plan.snapshots(&epochs, &[4], &sources, options, |i, r| {
            assert!(batch[i].replace(r).is_none())
        })
        .unwrap();
        for (k, &t) in epochs.iter().enumerate() {
            let mut edges = vec![];
            for (i, l) in plan.links().iter().enumerate() {
                for d in Direction::BOTH {
                    for s in l.assigned(d) {
                        if s.start_s <= t && t < s.end_s {
                            edges.push(Edge {
                                link: i,
                                from: l.nodes[d as usize],
                                to: l.nodes[1 - d as usize],
                                rate: s.rate_bps,
                                light: s.light_s,
                            });
                        }
                    }
                }
            }
            for (j, &source) in sources.iter().enumerate() {
                let mut paths = enumerate(&edges, source, &mut vec![]);
                paths.sort_by(|a, b| {
                    if metric == Metric::Widest {
                        b.2.total_cmp(&a.2).then(a.1.total_cmp(&b.1))
                    } else {
                        a.1.total_cmp(&b.1)
                    }
                });
                let path = plan.path(t, source, &[4], options).unwrap();
                assert_eq!(batch[k * sources.len() + j].unwrap(), path.snapshot);
                if let Some((links, latency, width)) = paths.first() {
                    let route = path.snapshot.route.unwrap();
                    assert_eq!(path.links, *links);
                    assert_eq!(route.latency_s, *latency);
                    assert_eq!(
                        path.snapshot.bottleneck_bps,
                        (metric == Metric::Widest && !links.is_empty()).then_some(*width)
                    );
                } else {
                    assert!(path.snapshot.route.is_none())
                }
            }
        }
        assert_eq!(
            plan.snapshots(&[1., 0.], &[4], &sources, options, |_, _| panic!()),
            Err(Error::InvalidQuery)
        );
    }
}

#[test]
fn widest_floor_survives_unrepresentable_latency() {
    let (plan, _) = common::graph();
    let path = plan
        .path(
            1.,
            0,
            &[4],
            Options {
                metric: Metric::Widest,
                processing_s: f64::MAX,
            },
        )
        .unwrap();
    assert_eq!(
        path.snapshot,
        Snapshot {
            bottleneck_bps: Some(4.),
            route: None
        }
    );
    assert!(path.links.is_empty());
}
