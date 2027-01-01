use orbital_estimation_navigation::*;
use std::collections::BTreeMap;

#[derive(Clone, Copy)]
pub struct Host;
impl Sqrt for Host {
    fn sqrt(x: f64) -> f64 {
        x.sqrt()
    }
}
pub type Nav = Navigator<Host>;

pub enum Event {
    Initialize(Prior),
    Restart(i64),
    Tick(i64, Option<Fix>),
}

// Read the recorded expiry schedule only. Never derive an observation from truth.
pub fn inputs() -> Vec<Event> {
    let fixes: BTreeMap<i64, State> = include_str!("../fixes.txt")
        .lines()
        .map(|line| {
            let mut fields = line.split_whitespace();
            let t = fields.next().unwrap().parse().unwrap();
            (
                t,
                std::array::from_fn(|_| fields.next().unwrap().parse().unwrap()),
            )
        })
        .collect();
    let mut factor = [0.; 21];
    let mut covariance = [[0.; 6]; 6];
    for (i, j) in [0, 2, 5, 9, 14, 20].into_iter().enumerate() {
        let sd = if i < 3 { 0.005 } else { 0.00005 };
        factor[j] = sd;
        covariance[i][i] = sd * sd;
    }
    let block = include_str!("../arcs.txt")
        .split("\n\n")
        .find(|b| b.starts_with("expiry\n"))
        .unwrap();
    block
        .lines()
        .skip(1)
        .map(|line| {
            let mut fields = line.split_whitespace();
            let action = fields.next().unwrap();
            let tag = fields.next().unwrap().parse().unwrap();
            match action {
                "prior" => Event::Initialize(Prior {
                    tag,
                    last_accepted: fields.next().unwrap().parse().unwrap(),
                    state: fixes[&tag],
                    factor,
                }),
                "restart" => Event::Restart(tag),
                "missing" => Event::Tick(tag, None),
                "asymmetric" | "indefinite" | "fix" => {
                    let mut fix = Fix {
                        tag,
                        value: fixes[&tag],
                        covariance,
                    };
                    match action {
                        "asymmetric" => fix.covariance[0][1] = 1e-6,
                        "indefinite" => fix.covariance[1][1] = -1.,
                        _ => (),
                    }
                    Event::Tick(tag, Some(fix))
                }
                _ => panic!("unexpected expiry event"),
            }
        })
        .collect()
}

pub fn apply(nav: &mut Nav, event: &Event, scratch: &mut Scratch) -> Report {
    let p = match event {
        Event::Initialize(p) => *p,
        Event::Restart(t) => {
            let p = nav.estimate().unwrap().orbit;
            assert_eq!(p.tag, *t);
            p
        }
        Event::Tick(t, fix) => return nav.step(*t, fix.as_ref(), scratch),
    };
    nav.initialize(&p)
        .err()
        .unwrap_or(Status::Initialized)
        .into()
}

pub fn replay(events: &[Event]) -> Nav {
    let mut nav = Nav::gnss_minute();
    let mut scratch = Scratch::default();
    for event in events {
        apply(&mut nav, event, &mut scratch);
    }
    nav
}
