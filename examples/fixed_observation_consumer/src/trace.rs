//! OUT v4 projection. Omit the ten monitor mask bytes per tick.
use super::*;
use observer::{Assessment, Minute};
use policy::{Command, Mode};
pub struct Trace {
    pub bytes: Vec<u8>,
    pub estimates: Vec<Message<control::Estimate>>,
    pub offsets: Vec<usize>,
    pub assessments: Vec<Assessment>,
}
impl Trace {
    pub fn new() -> Self {
        Self {
            bytes: Vec::with_capacity(58000),
            estimates: Vec::with_capacity(372),
            offsets: Vec::with_capacity(372),
            assessments: Vec::with_capacity(2),
        }
    }
    pub fn push(
        &mut self,
        t: sim::Tick,
        mode: Mode,
        c: Command,
        remaining: u8,
        minute: Option<Minute>,
        assessment: Option<Assessment>,
    ) {
        self.estimates.push(t.estimate);
        let b = &mut self.bytes;
        self.offsets.push(b.len());
        b.push(mode as u8);
        for x in c
            .body
            .0
            .into_iter()
            .chain(c.reaction.0)
            .chain(c.requested)
            .chain(c.limited)
        {
            b.extend(x.to_le_bytes())
        }
        for x in c.clips {
            b.push(x.rating as u8 | (x.envelope as u8) << 1 | (x.momentum as u8) << 2)
        }
        use sim::Feedback::*;
        let cause = match t.gate.wheels {
            Fresh => 0,
            Missing => 1,
            Stale => 2,
            Invalid => 4,
            BadClock => 8,
        };
        b.extend([cause, t.gate.discarded as u8, remaining, 0]);
        b.extend(t.wheels.map_or(u64::MAX, |m| m.sample).to_le_bytes());
        b.extend(t.wheel_age_ns.unwrap_or(u64::MAX).to_le_bytes());
        if let Some((report, e, tag)) = minute {
            for r in [report, e.outcome] {
                b.extend([r.status as u8, r.nis.is_some() as u8]);
                b.extend(r.nis.unwrap_or_default().to_le_bytes())
            }
            b.extend([
                e.version,
                e.valid as u8,
                tag.quality as u8,
                tag.source as u8,
            ]);
            for n in [e.accepted, e.rejected, e.missing] {
                b.extend(n.to_le_bytes())
            }
            for n in [
                tag.sample.0,
                tag.valid_through.0,
                e.orbit.tag as u64,
                e.orbit.last_accepted as u64,
            ] {
                b.extend(n.to_le_bytes())
            }
            for x in e.orbit.state.into_iter().chain(e.orbit.factor) {
                b.extend(x.to_le_bytes())
            }
        }
        if let Some(a) = assessment {
            b.push(a.coverage);
            shadow::encode(&a.decision, |slice| b.extend_from_slice(slice));
            self.assessments.push(a);
        }
    }
    pub fn row(&self, k: usize) -> &[u8] {
        &self.bytes[self.offsets[k]..self.offsets.get(k + 1).copied().unwrap_or(self.bytes.len())]
    }
    pub fn compare(&self, name: Case, simulated: bool) {
        let b = include_bytes!("../output.bin");
        assert_eq!(&b[..4], b"OUT\x04");
        let mut at = 4;
        let mut first = None;
        let mut max = 0f64;
        for k in 0..371 {
            let row = self.row(k);
            let n =
                137 + 284 * usize::from(k % 60 == 0) + 419 * usize::from(matches!(k, 300 | 360));
            assert_eq!(row.len(), n);
            for (j, &x) in row.iter().enumerate() {
                if x != b[at + j + 10 * usize::from(j >= 137)] {
                    first.get_or_insert((k, j));
                    if simulated {
                        assert!((1..113).contains(&j), "discrete mismatch at {k}:{j}");
                        let i = 1 + (j - 1) / 8 * 8;
                        let delta = (recording::floats::<1>(row, i)[0]
                            - recording::floats::<1>(b, at + i)[0])
                            .abs();
                        assert!(delta <= 1e-15, "command {k}:{i} delta {delta}");
                        max = max.max(delta);
                    }
                }
            }
            at += n + 10;
        }
        assert_eq!(at, b.len());
        eprintln!(
            "{name:?}: first differing (tick, projected byte) {first:?}, peak simulated command delta {max:e}"
        );
        if !simulated {
            match name {
                Case::Nominal => assert_eq!(first, None),
                Case::Stale => assert_eq!(first, Some((360, 0))),
                Case::Rate => assert!(matches!(first, Some((17, 17..=24)))),
                Case::Fix => assert!(matches!(first, Some((60, 137..=420)))),
                Case::Expired => assert!(matches!(first, Some((60, 137..=420)))),
                Case::Exact | Case::Lapse => assert!(matches!(first, Some((120, 137..=420)))),
                _ => unreachable!(),
            }
        }
    }
}
