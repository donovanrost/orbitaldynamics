mod dense;
use orbital_estimation_navigation::*;
use std::{collections::BTreeMap, fmt::Write};

#[derive(Clone, Copy)]
struct Host;
impl Sqrt for Host {
    fn sqrt(x: f64) -> f64 {
        x.sqrt()
    }
}
type Nav = Navigator<Host>;

enum Event {
    Init(Prior),
    Restart(i64),
    Tick(i64, Option<Fix>),
}

fn events<'a>(block: &'a str, records: &BTreeMap<i64, State>) -> (&'a str, Vec<Event>) {
    let mut rows = block.lines();
    let name = rows.next().unwrap();
    let mut factor = [0.; 21];
    let mut covariance = [[0.; 6]; 6];
    for (i, j) in [0, 2, 5, 9, 14, 20].into_iter().enumerate() {
        let sd: f64 = if i < 3 { 0.005 } else { 0.00005 };
        factor[j] = sd;
        covariance[i][i] = sd * sd;
    }
    let mut events = vec![];
    for row in rows {
        let mut fields = row.split_whitespace();
        let op = fields.next().unwrap();
        let tag = fields.next().unwrap().parse().unwrap();
        let event = match op {
            "prior" | "bad-pivot" | "nonfinite" | "singular" => {
                let mut p = Prior {
                    tag,
                    last_accepted: fields.next().unwrap().parse().unwrap(),
                    state: if name == "clip" {
                        *records.first_key_value().unwrap().1
                    } else {
                        records[&tag]
                    },
                    factor,
                };
                match op {
                    "bad-pivot" => p.factor[2] = 0.,
                    "nonfinite" => p.state[0] = f64::NAN,
                    "singular" => p.state = [0.; 6],
                    _ => (),
                }
                Event::Init(p)
            }
            "restart" => Event::Restart(tag),
            "missing" => Event::Tick(tag, None),
            _ => {
                let mut f = Fix {
                    tag,
                    value: records[&tag],
                    covariance,
                };
                match op {
                    "fix" => (),
                    "late" | "future" | "nan" => {
                        f.tag = fields.next().unwrap().parse().unwrap();
                        if op == "nan" {
                            f.value[0] = f64::NAN;
                        }
                    }
                    "asymmetric" => f.covariance[0][1] = 1e-6,
                    "indefinite" => f.covariance[1][1] = -1.,
                    "correlated" => {
                        for (i, j, c) in [(0, 1, 5e-6), (1, 4, -5e-8)] {
                            f.covariance[i][j] = c;
                            f.covariance[j][i] = c;
                        }
                    }
                    "overflow" => f.value = [f64::MAX; 6],
                    "tiny" => {
                        for i in 0..6 {
                            f.covariance[i][i] = 1e-40;
                        }
                    }
                    "five" | "hundred" | "below" | "above" => {
                        f.value = std::array::from_fn(|_| fields.next().unwrap().parse().unwrap())
                    }
                    _ => panic!("unknown edit {op}"),
                }
                Event::Tick(tag, Some(f))
            }
        };
        assert!(fields.next().is_none());
        events.push(event);
    }
    (name, events)
}

fn apply(nav: &mut Nav, event: &Event, s: &mut Scratch) -> Report {
    let prior = match event {
        Event::Tick(t, f) => return nav.step(*t, f.as_ref(), s),
        Event::Init(p) => *p,
        Event::Restart(tag) => {
            let p = nav.estimate().unwrap().orbit;
            assert_eq!(p.tag, *tag);
            p
        }
    };
    nav.initialize(&prior)
        .err()
        .unwrap_or(Status::Initialized)
        .into()
}

fn nis(r: Report) -> String {
    r.nis.map_or_else(|| "-".into(), |v| format!("{v:?}"))
}

fn evidence(nav: &Nav, r: Report) -> String {
    let tag = nav.tag();
    let mut row = format!(
        "{:?} {} {:?} {:?} {} {}",
        r.status,
        nis(r),
        tag.source,
        tag.quality,
        tag.sample.0,
        tag.valid_through.0
    );
    if let Some(e) = nav.estimate() {
        let p = e.orbit;
        write!(
            row,
            " {} {} {:?} {} {} {} {} {} {}",
            e.version,
            e.valid,
            e.outcome.status,
            nis(e.outcome),
            p.tag,
            p.last_accepted,
            e.accepted,
            e.rejected,
            e.missing
        )
        .unwrap();
        for x in p.state.into_iter().chain(p.factor) {
            write!(row, " {x:?}").unwrap();
        }
    }
    row
}

fn replay(name: &str, events: &[Event]) -> Vec<String> {
    let mut nav = Nav::gnss_minute();
    let mut scratch = Scratch::default();
    let mut rows = vec![];
    for (index, event) in events.iter().enumerate() {
        let before = nav;
        let report = apply(&mut nav, event, &mut scratch);
        let row = evidence(&nav, report);
        // An in-memory copy preserves the full history, even on a refused call.
        let mut copy = before;
        let repeated = apply(&mut copy, event, &mut Scratch::default());
        assert_eq!(row, evidence(&copy, repeated));
        if matches!(event, Event::Restart(_)) && report.status == Status::Initialized {
            let mut continued = before;
            let mut restarted = nav;
            let e = restarted.estimate().unwrap();
            assert_eq!((e.accepted, e.rejected, e.missing), (0, 0, 0));
            for next in &events[index + 1..] {
                apply(&mut continued, next, &mut scratch);
                apply(&mut restarted, next, &mut scratch);
                assert_eq!(
                    bits(continued.estimate().unwrap()),
                    bits(restarted.estimate().unwrap())
                );
            }
        }
        if let Event::Tick(t, Some(f)) = event {
            let mut coast = before;
            coast.step(*t, None, &mut scratch);
            if name == "nominal" && index == 1 {
                dense::verify(&coast.estimate().unwrap().orbit, f, nav.estimate().unwrap());
            }
            if let (Some(e), Some(c)) = (nav.estimate(), coast.estimate()) {
                if report.status != Status::Accepted {
                    assert_eq!(bits(e), bits(c));
                }
            }
        }
        rows.push(format!("{name} {index} {row}"));
    }
    rows
}

fn bits(e: &Estimate) -> Vec<u64> {
    e.orbit
        .state
        .into_iter()
        .chain(e.orbit.factor)
        .map(f64::to_bits)
        .collect()
}

fn main() {
    let records = include_str!("fixes.txt")
        .lines()
        .map(|line| {
            let mut fields = line.split_whitespace();
            let tag = fields.next().unwrap().parse().unwrap();
            let state = std::array::from_fn(|_| fields.next().unwrap().parse().unwrap());
            assert!(fields.next().is_none());
            (tag, state)
        })
        .collect();
    let arcs: Vec<_> = include_str!("arcs.txt")
        .trim()
        .split("\n\n")
        .map(|b| events(b, &records))
        .collect();
    let rows: Vec<_> = arcs
        .iter()
        .flat_map(|(name, events)| replay(name, events))
        .collect();
    if std::env::args().nth(1).as_deref() == Some("--emit") {
        println!("{}", rows.join("\n"));
        return;
    }
    let mut expected = include_str!("expected.txt").lines();
    for row in &rows {
        assert_eq!(Some(row.as_str()), expected.next());
    }
    assert_eq!(expected.next(), None);
    println!(
        "{} arcs, {} exact navigation records",
        arcs.len(),
        rows.len()
    );
    if std::env::var_os("NAV_TIME").is_some() {
        time(&arcs, rows.len());
    }
}

fn time(arcs: &[(&str, Vec<Event>)], count: usize) {
    use std::{hint::black_box, time::Instant};
    let mut scratch = Scratch::default();
    let mut samples = [0.; 11];
    for sample in &mut samples {
        let start = Instant::now();
        for _ in 0..200 {
            for (_, events) in black_box(arcs) {
                let mut nav = Nav::gnss_minute();
                for event in events {
                    black_box(apply(&mut nav, event, &mut scratch));
                }
                black_box(nav);
            }
        }
        *sample = start.elapsed().as_nanos() as f64 / (200 * count) as f64;
    }
    samples.sort_by(f64::total_cmp);
    println!(
        "prepared ns/event min median max {} {} {}",
        samples[0], samples[5], samples[10]
    );
}
