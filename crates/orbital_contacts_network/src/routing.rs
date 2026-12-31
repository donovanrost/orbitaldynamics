use super::*;
use std::cmp::Reverse;
use std::collections::{BTreeMap, BTreeSet, BinaryHeap};

type Graph = Vec<BTreeMap<(usize, usize), (usize, f64, f64)>>;
#[derive(Clone, Copy)]
struct Label {
    cost: f64,
    via: usize,
    hops: usize,
    sink: usize,
    link: usize,
}

// Run backwards from all sinks. Negating width makes both objectives
// label-setting minimizations. A settled node never changes its parent.
fn search(graph: &Graph, sinks: &[usize], width: bool, floor: f64, processing: f64) -> Vec<Label> {
    let mut labels = vec![
        Label {
            cost: f64::INFINITY,
            via: 0,
            hops: 0,
            sink: 0,
            link: 0
        };
        graph.len()
    ];
    let mut queue = BinaryHeap::new();
    for &i in sinks {
        let cost = if width { -f64::INFINITY } else { 0. };
        labels[i] = Label {
            cost,
            via: i,
            hops: 0,
            sink: i,
            link: 0,
        };
        queue.push(Reverse((Key(cost), i)));
    }
    while let Some(Reverse((Key(cost), v))) = queue.pop() {
        if cost != labels[v].cost {
            continue;
        }
        for (&(link, _), &(u, rate, light)) in &graph[v] {
            if rate < floor {
                continue;
            }
            let next = if width {
                cost.max(-rate)
            } else {
                cost + light + processing
            };
            if next < labels[u].cost {
                labels[u] = Label {
                    cost: next,
                    via: v,
                    hops: labels[v].hops + 1,
                    sink: labels[v].sink,
                    link,
                };
                queue.push(Reverse((Key(next), u)));
            }
        }
    }
    labels
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Metric {
    Latency,
    Widest,
}

#[derive(Debug, Clone, Copy)]
pub struct Options {
    pub metric: Metric,
    pub processing_s: f64,
}
/// The first hop and link are absent at a sink.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Route {
    pub latency_s: f64,
    pub next_hop: Option<usize>,
    pub hops: usize,
    pub sink: usize,
    pub link: Option<usize>,
}
#[derive(Debug, PartialEq)]
pub struct Path {
    pub snapshot: Snapshot,
    pub links: Vec<usize>,
}

/// A rate floor may exist even when the latency sum overflows and no
/// representable route exists. Latency searches and sinks have no floor.
#[derive(Debug, Default, Clone, Copy, PartialEq)]
pub struct Snapshot {
    pub bottleneck_bps: Option<f64>,
    pub route: Option<Route>,
}

impl Plan {
    /// Emit one result for every epoch and source, indexed in epoch-major
    /// order. Emission order depends on the rate floors. A missing route means unreachable.
    pub fn snapshots(
        &self,
        epochs: &[f64],
        sinks: &[usize],
        sources: &[usize],
        options: Options,
        emit: impl FnMut(usize, Snapshot),
    ) -> Result<(), Error> {
        self.route(epochs, sinks, sources, options, emit, None)
    }
    /// Reconstruct at this source's own floor, including the entire suffix.
    pub fn path(
        &self,
        time_s: f64,
        source: usize,
        sinks: &[usize],
        options: Options,
    ) -> Result<Path, Error> {
        let mut result = Snapshot::default();
        let mut links = vec![];
        self.route(
            &[time_s],
            sinks,
            &[source],
            options,
            |_, r| result = r,
            Some(&mut links),
        )?;
        Ok(Path {
            snapshot: result,
            links,
        })
    }
    fn route(
        &self,
        epochs: &[f64],
        sinks: &[usize],
        sources: &[usize],
        options: Options,
        mut emit: impl FnMut(usize, Snapshot),
        mut path: Option<&mut Vec<usize>>,
    ) -> Result<(), Error> {
        let processing = options.processing_s;
        let widest = options.metric == Metric::Widest;
        let n = self.node_count();
        if epochs.is_empty()
            || epochs.len().checked_mul(sources.len()).is_none()
            || epochs.iter().any(|t| !t.is_finite())
            || epochs.windows(2).any(|p| p[0] > p[1])
            || sinks.is_empty()
            || sources.is_empty()
            || sources.iter().chain(sinks).any(|&i| i >= n)
            || processing < 0.
            || !processing.is_finite()
        {
            return Err(Error::InvalidQuery);
        }
        let mut graph: Graph = vec![BTreeMap::new(); n];
        let mut changes = BinaryHeap::new();
        for (i, l) in self.links.iter().enumerate() {
            for (d, rows) in l.assigned.iter().enumerate() {
                let j = rows.partition_point(|s| s.end_s <= epochs[0]);
                if let Some(s) = rows.get(j) {
                    changes.push(Reverse((Key(s.start_s), i, d, j, true)))
                }
            }
        }

        for (k, &t) in epochs.iter().enumerate() {
            while let Some(&Reverse((Key(at), i, d, j, open))) = changes.peek() {
                if at > t {
                    break;
                }
                changes.pop();
                let link = &self.links[i];
                let edges = &mut graph[link.nodes[1 - d]];
                let rows = &link.assigned[d];
                if open {
                    let s = rows[j];
                    edges.insert((i, d), (link.nodes[d], s.rate_bps, s.light_s));
                    changes.push(Reverse((Key(s.end_s), i, d, j, false)));
                } else {
                    edges.remove(&(i, d));
                    if let Some(next) = rows.get(j + 1) {
                        changes.push(Reverse((Key(next.start_s), i, d, j + 1, true)))
                    }
                }
            }
            let widths = widest.then(|| search(&graph, sinks, true, 0., processing));
            let threshold = |u: usize| {
                widths.as_ref().map_or(0., |w| {
                    if w[u].cost.is_finite() {
                        -w[u].cost
                    } else {
                        0.
                    }
                })
            };
            let levels: BTreeSet<_> = sources.iter().map(|&u| Key(threshold(u))).collect();
            for Key(floor) in levels {
                let labels = search(&graph, sinks, false, floor, processing);
                for (j, &u) in sources.iter().enumerate() {
                    if threshold(u) != floor {
                        continue;
                    }
                    let label = labels[u];

                    let route = label.cost.is_finite().then_some(Route {
                        latency_s: label.cost,
                        next_hop: (label.hops > 0).then_some(label.via),
                        hops: label.hops,
                        sink: label.sink,
                        link: (label.hops > 0).then_some(label.link),
                    });
                    emit(
                        k * sources.len() + j,
                        Snapshot {
                            route,
                            bottleneck_bps: (floor > 0.).then_some(floor),
                        },
                    );
                    if let Some(route) = path.as_deref_mut() {
                        let mut node = u;
                        for _ in 0..label.hops {
                            route.push(labels[node].link);
                            node = labels[node].via;
                        }
                    }
                }
            }
        }

        Ok(())
    }
}
