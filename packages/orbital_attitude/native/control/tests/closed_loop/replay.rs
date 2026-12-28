//! One hex word per scalar. No model time, plant state, or PRNG in replay.
use super::{policy::*, Row};
use orbital_attitude_control::*;

fn floats(values: &[f64], out: &mut Vec<u64>) {
    out.extend(values.iter().map(|v| v.to_bits()));
}
fn message<V>(m: Option<Message<V>>, out: &mut Vec<u64>, write: impl FnOnce(V, &mut Vec<u64>)) {
    out.push(m.is_some() as u64);
    if let Some(m) = m {
        out.extend([m.sample, m.arrival, m.valid as u64]);
        write(m.value, out);
    }
}
fn encode(input: Input) -> Vec<u64> {
    let mut words = vec![input.now, input.hold];
    message(input.estimate, &mut words, |e, w| {
        floats(&e.attitude, w);
        floats(&e.body_rate, w);
    });
    message(input.feedback, &mut words, |h, w| floats(&h, w));
    message(input.reference, &mut words, |r, w| {
        floats(&r.attitude, w);
        floats(&r.rate, w);
        floats(&r.acceleration, w);
    });
    words
}

struct Reader<'a>(&'a [u64]);
impl Reader<'_> {
    fn take(&mut self) -> Option<u64> {
        let (word, rest) = self.0.split_first()?;
        self.0 = rest;
        Some(*word)
    }
    fn vector<const M: usize>(&mut self) -> Option<[f64; M]> {
        let (words, rest) = self.0.split_first_chunk::<M>()?;
        self.0 = rest;
        Some(words.map(f64::from_bits))
    }
    fn read<V>(
        &mut self,
        value: impl FnOnce(&mut Self) -> Option<V>,
    ) -> Option<Option<Message<V>>> {
        if self.take()? == 0 {
            return Some(None);
        }
        Some(Some(Message {
            sample: self.take()?,
            arrival: self.take()?,
            valid: self.take()? != 0,
            value: value(self)?,
        }))
    }
    fn input(&mut self) -> Option<Input> {
        Some(Input {
            now: self.take()?,
            hold: self.take()?,
            estimate: self.read(|r| {
                Some(Estimate {
                    attitude: r.vector()?,
                    body_rate: r.vector()?,
                })
            })?,
            feedback: self.read(|r| r.vector())?,
            reference: self.read(|r| {
                Some(Reference {
                    attitude: r.vector()?,
                    rate: r.vector()?,
                    acceleration: r.vector()?,
                })
            })?,
        })
    }
}

type Fields = Vec<(&'static str, u64)>;
pub fn fields(row: &Row) -> Fields {
    let d = row.decision;
    let c = row.command;
    let mut fields = vec![
        ("mode", d.mode as u64),
        ("causes", d.causes as u64),
        ("discards", d.discarded as u64),
    ];
    let mut vector =
        |name, values: &[f64]| fields.extend(values.iter().map(|v| (name, v.to_bits())));
    vector("command", &c.body);
    vector("reaction", &c.reaction);
    vector("requested", &c.requested);
    vector("limited", &c.limited);
    for clip in c.clips {
        fields.push((
            "clips",
            clip.rating as u64 | (clip.envelope as u64) << 1 | (clip.momentum as u64) << 2,
        ));
    }
    fields.push(("observation", d.observation.is_some() as u64));
    if let Some(obs) = d.observation {
        fields.push((
            "hold",
            match obs.status {
                Status::Terminal => 0,
                Status::Commanded { hold_s } => hold_s.to_bits(),
            },
        ));
        let t = obs.tracking.unwrap();
        fields.extend([
            ("negated", t.negated as u64),
            ("half_turn", t.half_turn as u64),
            ("scalar", t.abs_scalar.to_bits()),
        ]);
        for (name, v) in [
            ("stored", obs.stored_nms),
            ("error", t.vector),
            ("rate", t.delta_rate),
        ] {
            fields.extend(v.map(|x| (name, x.to_bits())));
        }
    }
    fields
}
pub fn capture(rows: &[Row]) -> Vec<Vec<u64>> {
    rows.iter()
        .map(|row| {
            let mut words = encode(row.input);
            words.extend(fields(row).into_iter().map(|(_, value)| value));
            words
        })
        .collect()
}
pub fn replay(cfg: &Config, tape: &[Vec<u64>]) -> Result<(), String> {
    let mut caller = Caller::default();
    let mut command = Command::default();
    let mut stage = [Staged::default(); N];
    for (k, words) in tape.iter().enumerate() {
        let mut reader = Reader(words);
        let input = reader
            .input()
            .ok_or_else(|| format!("tick {k}: missing input words"))?;
        let decision = caller
            .tick(cfg, &input, &mut command, &mut stage)
            .map_err(|e| format!("tick {k}: {e:?}"))?;
        for (index, (name, actual)) in fields(&Row {
            input,
            decision,
            command,
        })
        .into_iter()
        .enumerate()
        {
            let expected = reader.take().ok_or_else(|| {
                format!("tick {k}: missing output words at {name} (word {index})")
            })?;
            if actual != expected {
                return Err(format!(
                    "tick {k} {name} (word {index}) expected {expected:016x} actual {actual:016x}"
                ));
            }
        }
        if !reader.0.is_empty() {
            return Err(format!("tick {k}: {} trailing words", reader.0.len()));
        }
    }
    Ok(())
}

#[test]
fn frozen_inbox() {
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    let mut tape: Vec<Vec<u64>> = include_str!("../data/closed_loop.txt")
        .lines()
        .map(|line| {
            line.split_whitespace()
                .map(|word| u64::from_str_radix(word, 16).unwrap())
                .collect()
        })
        .collect();
    assert_eq!(tape.len(), 81);
    replay(&cfg, &tape).unwrap();
    for size in [1, tape[7].len() - 1, tape[7].len() + 1] {
        let mut corrupt = tape.clone();
        corrupt[7].resize(size, 0);
        let error = replay(&cfg, &corrupt).unwrap_err();
        assert!(
            error.starts_with("tick 7:") && error.contains("words"),
            "{error}"
        );
    }
    // Change a rate in the first delivered estimate, leaving its timing intact.
    let mut input = Reader(&tape[1]).input().unwrap();
    input.estimate.as_mut().unwrap().value.body_rate[0] += 0.01;
    let changed = encode(input);
    tape[1][..changed.len()].copy_from_slice(&changed);
    assert!(replay(&cfg, &tape)
        .unwrap_err()
        .starts_with("tick 1 command"));
    let index = encode(Reader(&tape[0]).input().unwrap()).len();
    tape[0][index] ^= 1;
    assert!(replay(&cfg, &tape).unwrap_err().starts_with("tick 0 mode"));
}
