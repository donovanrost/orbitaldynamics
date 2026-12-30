use super::evaluator::*;
use control::{ReferenceRow, decode_reference};
use orbital_foundation_rotation::Reference;
type Quaternion = [f64; 4];
use tag::{Quality, Scenario, Source, TagV1};

pub const SECOND: u64 = 1_000_000_000;
pub struct Row {
    pub time: Scenario,
    pub orbit: Option<Orbit>,
    pub ground: Reference,
}

pub struct Case {
    pub elements: [f64; 7],
    pub cone: [f64; 3],
    pub header: Header,
    pub commands: Vec<Command>,
    pub ends: Vec<Reference>,
    pub joins: Vec<(f64, Reference)>,
    pub rows: Vec<Row>,
    pub stress: Option<Row>,
}

fn reference(v: &[f64]) -> Reference {
    decode_reference(ReferenceRow::try_from(v).unwrap())
}
fn row(time: Scenario, v: &[f64]) -> Row {
    let (input, output) = v.split_at(v.len() - 10);
    let orbit = (!input.is_empty()).then(|| Orbit {
        tag: TagV1 {
            sample: time,
            valid_through: time,
            quality: Quality::Valid,
            source: Source::RecordedEstimate,
        },
        r: input[..3].try_into().unwrap(),
        v: input[3..6].try_into().unwrap(),
        a: Some(input[6..9].try_into().unwrap()),
        j: Some(input[9..].try_into().unwrap()),
    });
    Row {
        time,
        orbit,
        ground: reference(output),
    }
}

pub fn cases() -> [Case; 2] {
    let mut lines = include_str!("ground.txt")
        .lines()
        .map(|line| {
            let (label, values) = line.split_once(' ').unwrap();
            (
                label,
                values
                    .split_whitespace()
                    .map(|s| s.parse::<f64>().unwrap())
                    .collect::<Vec<_>>(),
            )
        })
        .peekable();
    let elements = lines.next().unwrap().1.try_into().unwrap();
    let cone = lines.next().unwrap().1.try_into().unwrap();
    let mount = lines.next().unwrap().1.try_into().unwrap();
    let hold: Quaternion = lines.next().unwrap().1.try_into().unwrap();
    let cases = std::array::from_fn(|index| {
        let ("plan", v) = lines.next().unwrap() else {
            panic!("missing plan")
        };
        let times = std::array::from_fn(|i| v[i] as u64 * SECOND);
        let header = Header {
            version: 1,
            frame: 1,
            times,
            clearance: [times[0], times[3]],
            mount,
            hold: if index == 0 { hold } else { [1., 0., 0., 0.] },
            speed: v[4],
            accel: v[5],
        };
        let mut c = Case {
            elements,
            cone,
            header,
            commands: vec![],
            ends: vec![],
            joins: vec![],
            rows: vec![],
            stress: None,
        };
        while let Some((label, v)) = lines.next_if(|(key, _)| *key != "plan") {
            match label {
                "join" => c.joins.push((v[0], reference(&v[1..]))),
                "sample" => c.rows.push(row(Scenario(v[0] as u64), &v[1..])),
                "stress" => c.stress = Some(row(Scenario(v[0] as u64 * SECOND), &v[1..])),
                "end" => {
                    assert_eq!(v[0], c.commands.last().unwrap().end);
                    c.ends.push(reference(&v[1..]));
                }
                "hold" | "slew_accelerate" | "slew_cruise" | "slew_decelerate" | "settle"
                | "ramp_to_tracking" => c.commands.push(Command {
                    start: v[0],
                    end: v[1],
                    initial: reference(&v[2..]),
                }),
                _ => panic!("unknown record {label}"),
            }
        }
        assert_eq!(c.commands.len(), c.ends.len());
        assert_eq!(c.commands.len() + 1, c.joins.len());
        c
    });
    assert!(lines.next().is_none());
    cases
}

impl Case {
    pub fn table(&self) -> Table {
        Table::load(self.header, &self.commands).unwrap()
    }
    pub fn faults(&self) -> Vec<(Scenario, Option<Orbit>, Invalid)> {
        let [first, _, now, last] = self.header.times;
        let time = Scenario(now);
        let good = self
            .rows
            .iter()
            .find(|r| r.time == time)
            .unwrap()
            .orbit
            .unwrap();
        let mut faults = vec![
            (Scenario(first - 1), None, Invalid::Window),
            (Scenario(last + 1), None, Invalid::Window),
            (time, None, Invalid::Quality),
        ];
        let mut push = |o, reason| faults.push((time, Some(o), reason));
        for quality in [Quality::Invalid, Quality::Missing] {
            push(
                Orbit {
                    tag: TagV1 {
                        quality,
                        ..good.tag
                    },
                    ..good
                },
                Invalid::Quality,
            );
        }
        push(
            Orbit {
                tag: TagV1 {
                    source: Source::ReferenceStandIn,
                    ..good.tag
                },
                ..good
            },
            Invalid::Source,
        );
        for (sample, expiry, reason) in [
            (now - 2, now - 1, Invalid::Expired),
            (now - 1, now, Invalid::Epoch),
            (now + 1, now + 1, Invalid::Epoch),
        ] {
            push(
                Orbit {
                    tag: TagV1 {
                        sample: Scenario(sample),
                        valid_through: Scenario(expiry),
                        ..good.tag
                    },
                    ..good
                },
                reason,
            );
        }
        push(Orbit { a: None, ..good }, Invalid::Derivative);
        push(Orbit { j: None, ..good }, Invalid::Derivative);
        push(Orbit { v: good.r, ..good }, Invalid::Geometry);
        push(Orbit { r: [0.; 3], ..good }, Invalid::Geometry);
        push(
            Orbit {
                r: [f64::MAX; 3],
                ..good
            },
            Invalid::Range,
        );
        for x in [f64::NAN, f64::INFINITY] {
            let v = [x, 0., 0.];
            for o in [
                Orbit { r: v, ..good },
                Orbit { v, ..good },
                Orbit { a: Some(v), ..good },
                Orbit { j: Some(v), ..good },
            ] {
                push(o, Invalid::NonFinite);
            }
        }
        faults
    }
}
