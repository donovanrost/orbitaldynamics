#![no_std]
//! One bounded fluid recorder. Rates are bit/s after compression or coding.
//! Read and write limits are independent. Callers order changes, reserve ports
//! and own all output storage. No allocation, clock, or source attribution.

/// Decimal MB, not MiB.
pub const BITS_PER_MEGABYTE: f64 = 8_000_000.0;

pub fn bits(mb: f64) -> f64 {
    mb * BITS_PER_MEGABYTE
}
pub fn megabytes(bits: f64) -> f64 {
    bits / BITS_PER_MEGABYTE
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Error {
    NonFinite,
    Negative,
    AboveCapacity,
    OutputTooShort,
}

#[derive(Debug, Clone, Copy)]
pub struct Flow {
    pub generated: f64,
    pub write_limit: f64,
    pub offer: f64,
    pub tx_cap: f64,
    pub read_limit: f64,
}

#[derive(Debug, Clone, Copy)]
pub struct Interval {
    pub flow: Flow,
    pub duration_s: f64,
}

/// Volumes in bits. Margin is minimum headroom before clamping and may
/// be negative. Drain rate (bit/s) is the bandwidth-limited demand.
#[derive(Debug, Default, Clone, Copy, PartialEq)]
pub struct Balance {
    pub fill: f64,
    pub written: f64,
    pub delivered: f64,
    pub overflow: f64,
    pub write_rejected: f64,
    pub empty: f64,
    pub margin: f64,
    pub drain_rate: f64,
}

// Keep the first operand on ties, including opposite signed zeros.
fn min(a: f64, b: f64) -> f64 {
    if a <= b { a } else { b }
}
fn max(a: f64, b: f64) -> f64 {
    if a >= b { a } else { b }
}

fn check(values: &[f64]) -> Result<(), Error> {
    for &x in values {
        if !x.is_finite() {
            return Err(Error::NonFinite);
        }
        if x < 0.0 {
            return Err(Error::Negative);
        }
    }
    Ok(())
}

fn state(stored: f64, capacity: f64) -> Result<(), Error> {
    check(&[stored, capacity])?;
    if stored > capacity {
        return Err(Error::AboveCapacity);
    }
    Ok(())
}

/// Apply a constant simultaneous flow. A zero duration moves no data.
pub fn balance(stored: f64, capacity: f64, interval: Interval) -> Result<Balance, Error> {
    state(stored, capacity)?;
    let Interval {
        flow: f,
        duration_s: dt,
    } = interval;
    check(&[
        f.generated,
        f.write_limit,
        f.offer,
        f.tx_cap,
        f.read_limit,
        dt,
    ])?;
    let write = min(f.write_limit, f.generated);
    let drain = min(min(f.offer, f.tx_cap), f.read_limit);
    let net = (write - drain) * dt;
    let raw = stored + net;
    // Subtract before adding traffic: even a sub-ULP write at full capacity is lost.
    let headroom = capacity - stored;
    let margin = headroom - max(0.0, net);
    let incoming = write * dt;
    let outgoing = drain * dt;
    let room = headroom + outgoing;
    let available = stored + incoming;
    let rejected = (f.generated - write) * dt;
    if ![raw, room, available, rejected]
        .iter()
        .all(|x| x.is_finite())
    {
        return Err(Error::NonFinite);
    }
    Ok(Balance {
        fill: min(capacity, max(0.0, raw)),
        written: min(incoming, room),
        delivered: min(outgoing, available),
        overflow: max(0.0, -margin),
        write_rejected: rejected,
        empty: max(0.0, -raw),
        margin,
        drain_rate: drain,
    })
}

/// Simultaneous volumes in bits, without continuous bandwidth limits.
/// The drain_rate field is the offered volume over a nominal one second.
pub fn instant(stored: f64, capacity: f64, produced: f64, offered: f64) -> Result<Balance, Error> {
    balance(
        stored,
        capacity,
        Interval {
            duration_s: 1.0,
            flow: Flow {
                generated: produced,
                write_limit: produced,
                offer: offered,
                tx_cap: offered,
                read_limit: offered,
            },
        },
    )
}

#[derive(Debug, Default, Clone, Copy, PartialEq)]
pub struct Piece {
    pub duration_s: f64,
    pub write: f64,
    pub drain: f64,
}

#[derive(Debug, Default, Clone, Copy)]
pub struct Pieces {
    slots: [Piece; 2],
    len: usize,
}

impl Pieces {
    pub fn iter(&self) -> impl Iterator<Item = &Piece> {
        self.slots.iter().take(self.len)
    }
}

/// Split already bandwidth-limited rates at the first full or empty epoch.
/// After saturation only the smaller simultaneous rate can be sustained.
pub fn pieces(
    stored: f64,
    capacity: f64,
    write: f64,
    drain: f64,
    dt: f64,
) -> Result<Pieces, Error> {
    state(stored, capacity)?;
    check(&[write, drain, dt])?;
    let net = write - drain;
    let until = if net > 0.0 {
        (capacity - stored) / net
    } else if net < 0.0 {
        stored / -net
    } else {
        dt
    };
    if !until.is_finite() {
        return Err(Error::NonFinite);
    }
    let first = min(dt, until);
    let steady = min(write, drain);
    let transient = Piece {
        duration_s: first,
        write,
        drain,
    };
    let saturated = Piece {
        duration_s: dt - first,
        write: steady,
        drain: steady,
    };
    Ok(if first == 0.0 {
        Pieces {
            slots: [saturated, Piece::default()],
            len: usize::from(dt > 0.0),
        }
    } else {
        Pieces {
            slots: [transient, saturated],
            len: 1 + usize::from(saturated.duration_s > 0.0),
        }
    })
}

/// Batch failure. Exactly `out[..index]` contains successful steps.
/// Initial state and output length errors have index zero.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct StepError {
    pub index: usize,
    pub error: Error,
}

/// Process in slice order. Return the final fill or the first failed index.
pub fn intervals(
    stored: f64,
    capacity: f64,
    steps: &[Interval],
    out: &mut [Balance],
) -> Result<f64, StepError> {
    state(stored, capacity).map_err(|error| StepError { index: 0, error })?;
    if out.len() < steps.len() {
        return Err(StepError {
            index: 0,
            error: Error::OutputTooShort,
        });
    }
    let mut fill = stored;
    for (index, (&step, slot)) in steps.iter().zip(out).enumerate() {
        *slot = balance(fill, capacity, step).map_err(|error| StepError { index, error })?;
        fill = slot.fill;
    }
    Ok(fill)
}

/// Simultaneous activity volumes prepared in bits. Keeping volumes in
/// bits also accepts sources that convert integral megabytes exactly.
#[derive(Debug, Clone, Copy)]
pub struct Change {
    pub produced_bit: f64,
    pub offered_bit: f64,
}

#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct OutcomeMb {
    pub fill: f64,
    pub delivered: f64,
    pub overflow: f64,
    pub empty: f64,
}

/// Recorder state at the decimal-MB interface. Each change round-trips
/// the previous fill through MB, including changes with zero traffic.
pub struct RecorderMb {
    fill: f64,
    capacity_bit: f64,
}

impl RecorderMb {
    pub fn new(stored_mb: f64, capacity_mb: f64) -> Result<Self, Error> {
        state(stored_mb, capacity_mb)?;
        let capacity_bit = bits(capacity_mb);
        check(&[capacity_bit])?;
        Ok(Self {
            fill: stored_mb,
            capacity_bit,
        })
    }
    /// A failed change leaves the last successful fill intact.
    pub fn advance(&mut self, change: Change) -> Result<OutcomeMb, Error> {
        let b = instant(
            bits(self.fill),
            self.capacity_bit,
            change.produced_bit,
            change.offered_bit,
        )?;
        self.fill = megabytes(b.fill);
        Ok(OutcomeMb {
            fill: self.fill,
            delivered: megabytes(b.delivered),
            overflow: megabytes(b.overflow),
            empty: megabytes(b.empty),
        })
    }
}

/// Apply one atomic change with all inputs and outputs in decimal MB.
pub fn instant_mb(
    stored: f64,
    capacity: f64,
    produced: f64,
    offered: f64,
) -> Result<OutcomeMb, Error> {
    RecorderMb::new(stored, capacity)?.advance(Change {
        produced_bit: bits(produced),
        offered_bit: bits(offered),
    })
}
