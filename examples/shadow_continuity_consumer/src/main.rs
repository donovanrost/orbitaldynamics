//! Replay one independent single-grant scenario per input line.
use orbital_resources_shadow_observation::{continuity::*, layout::*, *};
use std::fmt::Write;

const HISTORIES: &str = include_str!("../histories.txt");
const RECORDS: &[u8] = include_bytes!("../replay.bin");

fn frame(id: &str) -> Frame {
    let row = RECORDS
        .chunks_exact(32 + SIZE + 82)
        .find(|r| r[..32].split(|&x| x == 0).next() == Some(id.as_bytes()))
        .unwrap();
    row[32..32 + SIZE].try_into().unwrap()
}

fn image(f: Frame) -> Slot {
    let mut s = [0; 67];
    s[..2].copy_from_slice(&[f[15], f[19]]);
    s[2..].copy_from_slice(&f[SLOT..READ_STATUS]);
    s
}

// Independent high water and clock floor are never restored from the slot.
struct Simulation {
    version: u8,
    slot: Slot,
    high: u64,
    floor: u64,
    session: Option<Continuity>,
}

type Step = (&'static str, u32, Option<u64>);
const CLOSED: Step = ("closed", 32, None);
const OK: Step = ("ok", 0, None);

impl Simulation {
    fn restart(&mut self) -> Step {
        self.session = None;
        if self.version == 1 {
            self.session = Continuity::restart(
                &image(frame("nominal")),
                Read::Verified(self.slot),
                self.high,
                self.floor,
            )
            .ok();
        }
        if self.session.is_some() { OK } else { CLOSED }
    }

    fn step(&mut self, op: &str) -> Step {
        match op {
            "restart" => return self.restart(),
            "rollback" => {
                self.slot = image(frame("nominal"));
                return self.restart();
            }
            "foreign" => {
                self.slot[2] ^= 1;
                return self.restart();
            }
            "flip" | "clear" => {
                self.slot[66] ^= 1;
                return self.restart();
            }
            "reconnect" => {
                return if self.session.as_ref().is_some_and(|c| !c.is_closed()) {
                    OK
                } else {
                    CLOSED
                };
            }
            _ => {}
        }
        let Some(c) = self.session.as_mut() else {
            return CLOSED;
        };
        let mut f = match op {
            "before" | "half" | "after" | "ambiguous" | "conflict" => frame("nominal"),
            "nominal" | "duplicate" | "new-sample" | "waiting" | "expired-wait" | "lapsed"
            | "missed-contact" | "depleted" | "pointing-stale" | "wrong-version" | "torn" => {
                frame(op)
            }
            _ => panic!("unknown history operation {op}"),
        };
        if op == "conflict" {
            f[144] ^= 1;
        }
        // Assemble the caller's local evidence before submitting the complete frame.
        f[15] = self.slot[0];
        f[19] = self.slot[1];
        f[SLOT..READ_STATUS].copy_from_slice(&self.slot[2..]);
        f[HIGH_WATER..HIGH_WATER + 8].copy_from_slice(&self.high.to_le_bytes());
        let read = if op == "torn" {
            Read::Torn
        } else {
            Read::Verified(self.slot)
        };
        let result = match c.assess(&f, read, self.high) {
            Err(Withheld::ClockRegression) => return ("regressed", 0, None),
            Err(Withheld::LedgerUnknown) => return CLOSED,
            Ok(Assessment::Complete(d)) => d,
            Ok(Assessment::Pending(p)) => {
                self.floor = p.clock_floor();
                if op != "before" {
                    self.slot = p.proposal();
                }
                if !matches!(op, "before" | "half") {
                    self.high = p.high_water();
                }
                if matches!(op, "before" | "half" | "after") {
                    self.session = None;
                    return ("cut", 0, None);
                }
                let fresh = if op == "ambiguous" {
                    Read::Absent
                } else {
                    Read::Verified(self.slot)
                };
                let Ok(release) = p.verify(fresh, self.high) else {
                    return CLOSED;
                };
                release.into_decision()
            }
        };
        self.floor = c.clock_floor();
        let kind = match result.outcome {
            Outcome::Inhibit => "inhibit",
            Outcome::Defer => "defer",
            Outcome::Execute => "release",
        };
        (kind, result.reasons, result.deadline)
    }

    fn label(&self) -> &'static str {
        let prior = image(frame("nominal"));
        let next = image(frame("duplicate"));
        let mut foreign = prior;
        foreign[2] ^= 1;
        let mut flipped = prior;
        flipped[66] = 1;
        let mut cleared = next;
        cleared[66] = 0;
        [
            (prior, "prior"),
            (next, "next"),
            (foreign, "foreign"),
            (flipped, "flipped"),
            (cleared, "cleared"),
        ]
        .into_iter()
        .find(|(s, _)| *s == self.slot)
        .unwrap()
        .1
    }
}

fn replay<'a>(name: &str, ops: impl Iterator<Item = &'a str>) -> String {
    let mut sim = Simulation {
        version: 1,
        slot: image(frame("nominal")),
        high: 1,
        floor: 0,
        session: None,
    };
    assert_eq!(sim.restart(), OK);
    let mut log = name.to_owned();
    for op in ops {
        let (kind, mask, deadline) = sim.step(op);
        let time = deadline.map_or_else(|| "-".into(), |t| t.to_string());
        write!(
            log,
            " {op}={kind}:{mask}:{time}:{}:{}",
            sim.label(),
            sim.high
        )
        .unwrap();
    }
    log
}

fn catalogue() {
    for line in HISTORIES.lines() {
        let mut fields = line.split_whitespace();
        let log = replay(
            fields.next().unwrap(),
            fields.map(|s| s.split_once('=').unwrap().0),
        );
        assert_eq!(log, line);
        println!("{log}");
    }
}
fn main() {
    let input: Vec<_> = std::env::args().skip(1).collect();
    let mut args = input.iter();
    if let Some(name) = args.next() {
        println!("{}", replay(name, args.map(String::as_str)));
    } else {
        catalogue();
    }
}

#[test]
fn incompatible_checkpoint() {
    let mut sim = Simulation {
        version: 2,
        slot: image(frame("nominal")),
        high: 1,
        floor: 0,
        session: None,
    };
    assert_eq!(sim.restart(), CLOSED);
    assert_eq!(sim.step("nominal"), CLOSED);
}

#[test]
fn history_cost() {
    let scripts: Vec<_> = HISTORIES
        .lines()
        .map(|line| {
            let mut fields = line.split_whitespace();
            let name = fields.next().unwrap();
            let ops: Vec<_> = fields.map(|s| s.split_once('=').unwrap().0).collect();
            (name, ops, line)
        })
        .collect();
    let steps: usize = scripts.iter().map(|(_, ops, _)| ops.len()).sum();
    let run = || {
        for (name, ops, line) in &scripts {
            assert_eq!(replay(name, ops.iter().copied()), *line);
        }
    };
    run();
    for _ in 0..5 {
        let start = std::time::Instant::now();
        for _ in 0..100 {
            run();
        }
        eprintln!(
            "history steps/s {:.0}",
            (100 * steps) as f64 / start.elapsed().as_secs_f64()
        );
    }
}
