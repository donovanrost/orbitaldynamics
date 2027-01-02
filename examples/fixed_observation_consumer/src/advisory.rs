//! One simulated grant. Only a verified Release can construct an execute notice.
use super::{T, evidence::Binding, recording::word, shadow};
use shadow::{
    Frame, Slot,
    continuity::{Assessment, Continuity, Read, Release, Withheld},
    layout::*,
};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum History {
    Clean,
    Retry,
    SlotOnly,
    HighOnly,
    Written,
    Lost,
    Unchanged,
    Absent,
    Torn,
    Corrupt,
    Duplicate,
    Foreign,
    NoFloor,
    Regression,
    Maximum,
}
impl History {
    pub fn parse(value: &str) -> Self {
        match value {
            "clean" => Self::Clean,
            "retry" => Self::Retry,
            "slot" => Self::SlotOnly,
            "high" => Self::HighOnly,
            "written" => Self::Written,
            "lost" => Self::Lost,
            "unchanged" => Self::Unchanged,
            "absent" => Self::Absent,
            "torn" => Self::Torn,
            "corrupt" => Self::Corrupt,
            "duplicate" => Self::Duplicate,
            "foreign" => Self::Foreign,
            "no-floor" => Self::NoFloor,
            "regression" => Self::Regression,
            "maximum" => Self::Maximum,
            _ => panic!("unsupported history"),
        }
    }
}

pub(super) fn image(generation: u64, consumed: bool) -> Slot {
    let mut s = [0; 67];
    s[..7].copy_from_slice(b"\x05\x01grant");
    s[18] = b'A';
    s[50] = 8;
    s[58..66].copy_from_slice(&generation.to_le_bytes());
    s[66] = consumed.into();
    s
}

struct Store {
    initial: Slot,
    slot: Slot,
    high: u64,
    floor: Option<u64>,
}
impl Store {
    fn restart(&self) -> Result<Continuity, Withheld> {
        Continuity::restart(
            &self.initial,
            Read::Verified(self.slot),
            self.high,
            self.floor.ok_or(Withheld::LedgerUnknown)?,
        )
    }
    fn bind(&self, f: &mut Frame) {
        f[SLOT..READ_STATUS].copy_from_slice(&self.slot[2..]);
        f[HIGH_WATER..HIGH_WATER + 8].copy_from_slice(&self.high.to_le_bytes());
    }
}

enum Event {
    Refusal(shadow::Decision),
    Verified(Release),
    Cut,
    Withheld(Withheld),
}
#[derive(Clone, Copy, Default, Debug, PartialEq, Eq)]
struct Step {
    code: u8,
    reasons: u32,
    deadline: u64,
    floor: Option<u64>,
    slot: u64,
    high: u64,
    consumed: u8,
    read: u8,
    closed: bool,
}
pub struct Gate {
    history: History,
    store: Store,
    session: Option<Continuity>,
    steps: [Step; 4],
    len: usize,
    releases: u8,
    bindings: [[Binding; 2]; 2],
    reconnected: bool,
}
impl Gate {
    pub fn new(history: History) -> Self {
        let high = if history == History::Maximum {
            u64::MAX - 1
        } else {
            1
        };
        let initial = image(high, false);
        let store = Store {
            initial,
            slot: initial,
            high,
            floor: Some(0),
        };
        Self {
            history,
            session: Some(store.restart().unwrap()),
            store,
            steps: [Step::default(); 4],
            len: 0,
            releases: 0,
            bindings: [[Binding::Missing; 2]; 2],
            reconnected: false,
        }
    }
    pub fn reconnect(&mut self) {
        // No authority refresh and no restart. A lost session stays lost.
        if let Some(last) = self.steps[..self.len].last() {
            assert_eq!(
                last.closed,
                self.session.as_ref().is_none_or(Continuity::is_closed)
            );
            assert_eq!(last.high, self.store.high);
            assert_eq!(last.floor, self.store.floor);
            assert_eq!(self.store.slot, image(last.slot, last.consumed == 1));
        }
        self.reconnected = true;
    }
    fn record(&mut self, event: Event, read: u8) {
        let (code, reasons, deadline) = match event {
            Event::Refusal(d) => {
                assert_ne!(d.outcome, shadow::Outcome::Execute);
                (d.outcome as u8, d.reasons, d.deadline.unwrap_or_default())
            }
            Event::Verified(release) => {
                let d = release.into_decision();
                assert_eq!(d.outcome, shadow::Outcome::Execute);
                self.releases += 1;
                assert_eq!(self.releases, 1);
                (2, d.reasons, 0)
            }
            Event::Cut => (3, 0, 0),
            Event::Withheld(e) => (
                if e == Withheld::ClockRegression { 5 } else { 4 },
                e.reasons(),
                0,
            ),
        };
        self.steps[self.len] = Step {
            code,
            reasons,
            deadline,
            floor: self.store.floor,
            slot: word(&self.store.slot, 58),
            high: self.store.high,
            consumed: self.store.slot[66],
            read,
            closed: self.session.as_ref().is_none_or(Continuity::is_closed),
        };
        self.len += 1;
    }
    fn attempt(&mut self, f: &Frame, history: History) {
        use History::*;
        assert!(self.len < self.steps.len());
        let store = &mut self.store;
        let Some(session) = self.session.as_mut() else {
            self.record(Event::Withheld(Withheld::LedgerUnknown), 0);
            return;
        };
        let mut read_code = 0;
        let prior = store.slot;
        let event = match session.assess(f, Read::Verified(prior), store.high) {
            Err(e) => Event::Withheld(e),
            Ok(Assessment::Complete(d)) => {
                store.floor = Some(session.clock_floor());
                Event::Refusal(d)
            }
            Ok(Assessment::Pending(p)) => {
                store.floor = Some(p.clock_floor());
                if !matches!(history, Retry | HighOnly | NoFloor) {
                    store.slot = p.proposal();
                }
                if !matches!(history, Retry | SlotOnly | NoFloor) {
                    store.high = p.high_water();
                }
                if matches!(history, Retry | SlotOnly | HighOnly | Written | NoFloor) {
                    Event::Cut
                } else {
                    let (code, read) = match history {
                        Absent => (2, Read::Absent),
                        Torn => (3, Read::Torn),
                        Corrupt => (4, Read::Corrupt),
                        Unchanged => (5, Read::Verified(prior)),
                        _ => (1, Read::Verified(store.slot)),
                    };
                    read_code = code;
                    match p.verify(read, store.high) {
                        Err(e) => Event::Withheld(e),
                        Ok(_) if history == Lost => Event::Cut,
                        Ok(release) => Event::Verified(release),
                    }
                }
            }
        };
        if matches!(event, Event::Cut) {
            self.session = None;
        }
        self.record(event, read_code);
    }
    pub fn assess(
        &mut self,
        now: u64,
        frame: &mut Frame,
        bindings: [Binding; 2],
    ) -> Result<(), super::Error> {
        use History::*;
        let index = match (self.len, now) {
            (0, n) if n == 300 * T => 0,
            (1, n) if n == 360 * T => 1,
            _ => return Err(super::TIME),
        };
        let history = if index == 0 { Clean } else { self.history };
        let repeat = matches!(
            history,
            Retry | SlotOnly | HighOnly | Written | Lost | Duplicate | NoFloor | Regression
        );
        self.reserve(1 + usize::from(repeat))?;
        self.bindings[index] = bindings;
        self.store.bind(frame);
        if history == Foreign {
            frame[SLOT + 16] = b'B';
        }
        self.attempt(frame, history);
        if repeat {
            if history == NoFloor {
                self.store.floor = None;
            }
            if history != Duplicate {
                self.session = self.store.restart().ok();
            }
            let mut retry = *frame;
            self.store.bind(&mut retry);
            if history == Regression {
                retry[HI..HI + 8].copy_from_slice(&now.to_le_bytes());
            }
            self.attempt(&retry, Clean);
        }
        Ok(())
    }
    fn reserve(&self, n: usize) -> Result<(), super::Error> {
        if n > self.steps.len() - self.len {
            return Err(super::Error::InvalidInput("event capacity"));
        }
        Ok(())
    }
    pub fn replay(&self) -> Option<Vec<u8>> {
        let mut out = Vec::with_capacity(4 * 13);
        self.append_notices(&mut out).then_some(out)
    }
    fn append_notices(&self, out: &mut Vec<u8>) -> bool {
        if self.len < 2
            || !self.reconnected
            || self.steps[..self.len].iter().any(|s| s.code >= 4)
            || (self.steps[1].code == 3 && self.releases == 0)
        {
            return false;
        }
        for s in &self.steps[..self.len] {
            if s.code < 3 {
                out.push(s.code);
                out.extend(s.reasons.to_le_bytes());
                out.extend(s.deadline.to_le_bytes());
            }
        }
        true
    }
    pub fn audit(&self, b: &mut Vec<u8>) {
        b.extend(b"ADV\x01");
        b.extend(self.bindings.into_iter().flatten().map(|x| x as u8));
        b.extend([self.len as u8, self.releases, self.reconnected as u8]);
        for s in &self.steps[..self.len] {
            b.push(s.code);
            b.extend(s.reasons.to_le_bytes());
            for v in [s.deadline, s.floor.unwrap_or(u64::MAX), s.slot, s.high] {
                b.extend(v.to_le_bytes());
            }
            b.extend([s.consumed, s.read, s.closed as u8]);
        }
        self.append_notices(b);
    }
}

// Post-run checks. Expected events never enter the measured loop.
impl Gate {
    pub fn check(&self, id: &str, expected: &str) {
        assert_eq!(
            (
                self.steps[0].code,
                self.steps[0].reasons,
                self.steps[0].floor
            ),
            (1, 1 << 20, Some(300 * T))
        );
        assert_eq!(
            self.len - 1,
            expected.split_ascii_whitespace().count(),
            "{id}"
        );
        for (s, text) in self.steps[1..self.len]
            .iter()
            .zip(expected.split_ascii_whitespace())
        {
            let (name, mask) = text.split_once(':').unwrap();
            assert_eq!(
                [
                    "inhibit",
                    "defer",
                    "release",
                    "cut",
                    "withheld",
                    "regression"
                ][s.code as usize],
                name,
                "{id}"
            );
            assert_eq!(s.reasons, mask.parse::<u32>().unwrap(), "{id}");
            assert_eq!(s.deadline, if s.code == 1 { 380 * T } else { 0 });
        }
        let last = self.steps[self.len - 1];
        assert!(self.reconnected);
        assert_eq!(
            last.closed,
            self.session.as_ref().is_none_or(Continuity::is_closed)
        );
        assert_eq!(last.floor, self.store.floor);
        assert_eq!(self.releases, expected.contains("release") as u8);
        if self.releases == 1 {
            assert_eq!(self.store.slot, image(self.store.high, true));
            assert!(self.replay().is_some());
        }
    }
}

pub fn schedule_checks(frame: Frame, late: Frame) {
    let mut g = Gate::new(History::Clean);
    let mut f = frame;
    let inputs = [Binding::Bound; 2];
    assert!(g.assess(300 * T + 1, &mut f, inputs).is_err());
    assert_eq!(g.store.floor, Some(0));
    g.assess(300 * T, &mut f, inputs).unwrap();
    assert!(g.assess(300 * T, &mut f, inputs).is_err());
    assert!(g.reserve(4).is_err());
    assert_eq!(g.len, 1);
    assert_eq!(g.store.floor, Some(300 * T));
    assert_eq!(g.store.slot, g.store.initial);
    assert!(g.replay().is_none());

    // A refused expiry still advances the floor. A fresh restart cannot admit
    // the original instant. This protocol challenge adds no scheduled tick.
    let mut expired = late;
    for at in [LO, HI] {
        expired[at..at + 8].copy_from_slice(&(400 * T).to_le_bytes());
    }
    g.attempt(&expired, History::Clean);
    assert_ne!(g.steps[1].reasons & (1 << 10), 0);
    assert_eq!(g.store.floor, Some(400 * T));
    g.session = g.store.restart().ok();
    g.attempt(&late, History::Clean);
    assert_eq!(g.steps[2].code, 5);
    assert_eq!(g.store.slot, g.store.initial);
    assert_eq!(g.releases, 0);
}
