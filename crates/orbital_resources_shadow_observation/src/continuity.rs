//! Serialized, simulated single-grant replay. The caller attests fresh reads,
//! immutable grant content, clock and independent high water. It must preserve
//! the clock floor across resets and serialize the entire attempt at one instant.
//! No persistence, authentication, commands or real consumption.
use super::{Decision, Outcome, Slot, decide, layout::*, prepare, word};

/// Fresh simulated storage evidence, independent of the submitted frame.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Read {
    Verified(Slot),
    Absent,
    Torn,
    Corrupt,
}

/// A protocol refusal has no decision, proposal or deadline.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Withheld {
    LedgerUnknown,
    ClockRegression,
}

impl core::fmt::Display for Withheld {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::LedgerUnknown => f.write_str("ledger state unknown"),
            Self::ClockRegression => f.write_str("clock regression"),
        }
    }
}

impl core::error::Error for Withheld {}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Withheld>();
};

impl Withheld {
    /// Clock regression is a protocol error outside the SHDW reason list.
    pub fn reasons(self) -> u32 {
        match self {
            Self::LedgerUnknown => 1 << 5,
            Self::ClockRegression => 0,
        }
    }
}

/// A completed inhibit/defer or a proposal requiring synchronous verification.
pub enum Assessment<'a> {
    Complete(Decision),
    Pending(Pending<'a>),
}

/// Volatile session. A closed session requires a fresh trusted restart.
pub struct Continuity {
    slot: Slot,
    floor: u64,
    closed: bool,
}

/// Only the proposal is available until verification succeeds.
#[must_use = "abandoning a pending transition leaves the session closed"]
pub struct Pending<'a> {
    session: &'a mut Continuity,
    decision: Decision,
    high: u64,
}

/// One verified shadow recommendation. This confers no operational authority.
pub struct Release(Decision);

impl Release {
    pub fn into_decision(self) -> Decision {
        self.0
    }
}

fn generation(slot: &Slot) -> u64 {
    u64::from_le_bytes(slot[58..66].try_into().unwrap())
}

fn valid_field(field: &[u8], length: u8) -> bool {
    length != 0
        && field
            .get(usize::from(length)..)
            .is_some_and(|tail| tail.iter().all(|&b| b == 0))
}

impl Continuity {
    /// Compare against the separately trusted original unconsumed image.
    /// A checkpoint must be that image or its sole consumed successor.
    pub fn restart(initial: &Slot, read: Read, high: u64, floor: u64) -> Result<Self, Withheld> {
        let Read::Verified(slot) = read else {
            return Err(Withheld::LedgerUnknown);
        };
        if initial[66] != 0
            || !valid_field(&initial[2..18], initial[0])
            || !valid_field(&initial[18..50], initial[1])
            || slot[..58] != initial[..58]
            || slot[66] > 1
            || generation(initial).checked_add(u64::from(slot[66])) != Some(high)
            || generation(&slot) != high
        {
            return Err(Withheld::LedgerUnknown);
        }
        Ok(Self {
            slot,
            floor,
            closed: false,
        })
    }

    /// Preserve independently even for defers, expiry and interrupted commits.
    pub fn clock_floor(&self) -> u64 {
        self.floor
    }

    /// True while quarantined or after abandoning a proposal.
    pub fn is_closed(&self) -> bool {
        self.closed
    }

    /// Assess the original bytes. A matching unreadable ledger still reports
    /// the evaluator's ordered admission failures and closes this session.
    pub fn assess(
        &mut self,
        bytes: &[u8],
        read: Read,
        high: u64,
    ) -> Result<Assessment<'_>, Withheld> {
        if self.closed {
            return Err(Withheld::LedgerUnknown);
        }
        let prepared = prepare(bytes);
        let Some(f) = prepared.frame else {
            return Ok(Assessment::Complete(decide(&prepared)));
        };
        let matches = match read {
            Read::Verified(slot) => f[READ_STATUS] == 0 && slot == self.slot,
            Read::Absent => f[READ_STATUS] == 1,
            Read::Torn => f[READ_STATUS] == 2,
            Read::Corrupt => f[READ_STATUS] == 3,
        };
        if !matches
            || f[15] != self.slot[0]
            || f[19] != self.slot[1]
            || f[SLOT..READ_STATUS] != self.slot[2..]
            || word(f, HIGH_WATER) != high
        {
            self.closed = true;
            return Err(Withheld::LedgerUnknown);
        }
        let decision = decide(&prepared);
        if decision.reasons & (1 << 5) != 0 {
            self.closed = true;
        }
        if let Some([_, hi]) = decision.clock {
            if hi < self.floor {
                return Err(Withheld::ClockRegression);
            }
            self.floor = hi;
        }
        if decision.outcome != Outcome::Execute {
            return Ok(Assessment::Complete(decision));
        }
        // Close before lending, so even forgetting the token fails closed.
        self.closed = true;
        let high = high.checked_add(1).ok_or(Withheld::LedgerUnknown)?;
        Ok(Assessment::Pending(Pending {
            session: self,
            decision,
            high,
        }))
    }
}

impl Pending<'_> {
    /// Write this image first, then advance independent high water.
    pub fn proposal(&self) -> Slot {
        self.decision.proposal.unwrap()
    }

    pub fn high_water(&self) -> u64 {
        self.high
    }

    /// The caller must retain this floor before simulating either write.
    pub fn clock_floor(&self) -> u64 {
        self.session.floor
    }

    /// Read both back at the same simulated instant. Any ambiguity leaves
    /// the session closed, including an unchanged prior after a failed write.
    pub fn verify(self, read: Read, high: u64) -> Result<Release, Withheld> {
        let proposal = self.proposal();
        if read != Read::Verified(proposal) || high != self.high {
            return Err(Withheld::LedgerUnknown);
        }
        self.session.slot = proposal;
        self.session.closed = false;
        Ok(Release(self.decision))
    }
}
