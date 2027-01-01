#![no_std]
//! One bounded fluid recorder. Rates are bit/s after compression or coding.
//! Read and write limits are independent. Callers order changes, reserve ports
//! and own all output storage. No allocation, clock, or source attribution.

/// One decimal megabyte contains 8,000,000 bits. A mebibyte uses a different scale.
pub const BITS_PER_DECIMAL_MEGABYTE: f64 = 8_000_000.0;

pub fn bits(mb: f64) -> f64 {
    mb * BITS_PER_DECIMAL_MEGABYTE
}
pub fn megabytes(bits: f64) -> f64 {
    bits / BITS_PER_DECIMAL_MEGABYTE
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Error {
    NonFinite,
    Negative,
    AboveCapacity,
    OutputTooShort,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::NonFinite => f.write_str("non-finite recorder value"),
            Self::Negative => f.write_str("negative recorder value"),
            Self::AboveCapacity => f.write_str("recorder capacity exceeded"),
            Self::OutputTooShort => f.write_str("recorder output buffer too short"),
        }
    }
}

impl core::error::Error for Error {}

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
pub struct Balance<T = f64> {
    pub fill: T,
    pub written: T,
    pub delivered: T,
    pub overflow: T,
    pub write_rejected: T,
    pub empty: T,
    pub margin: T,
    pub drain_rate: T,
}

// Keep the first operand on ties, including opposite signed zeros.
fn min<T: PartialOrd>(a: T, b: T) -> T {
    if a <= b { a } else { b }
}
fn max<T: PartialOrd>(a: T, b: T) -> T {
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
#[inline(always)]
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
    bounded(stored, capacity, f.generated, write, drain, dt)
}

/// Arithmetic for prevalidated flow inputs. Implementations can retain integral
/// bit counts and report checked integer overflow. ZERO is a real-valued zero.
pub trait Quantity: Copy + PartialOrd {
    type Failure: From<Error>;
    const ZERO: Self;
    fn add(self, rhs: Self) -> Result<Self, Self::Failure>;
    fn sub(self, rhs: Self) -> Result<Self, Self::Failure>;
    fn mul(self, rhs: Self) -> Result<Self, Self::Failure>;
    fn div(self, rhs: Self) -> Result<Self, Self::Failure>;
    fn neg(self) -> Result<Self, Self::Failure>;
    fn finite(self) -> bool;
}

impl Quantity for f64 {
    type Failure = Error;
    const ZERO: Self = 0.;
    fn add(self, rhs: Self) -> Result<Self, Error> {
        Ok(self + rhs)
    }
    fn sub(self, rhs: Self) -> Result<Self, Error> {
        Ok(self - rhs)
    }
    fn mul(self, rhs: Self) -> Result<Self, Error> {
        Ok(self * rhs)
    }
    fn div(self, rhs: Self) -> Result<Self, Error> {
        Ok(self / rhs)
    }
    fn neg(self) -> Result<Self, Error> {
        Ok(-self)
    }
    fn finite(self) -> bool {
        self.is_finite()
    }
}

/// Balance after bandwidth limits. Requires valid nonnegative rates and
/// duration, write <= generated, and fill within capacity. See [balance]
/// for checked binary64 inputs.
#[inline]
pub fn bounded<T: Quantity>(
    stored: T,
    capacity: T,
    generated: T,
    write: T,
    drain: T,
    dt: T,
) -> Result<Balance<T>, T::Failure> {
    let net = write.sub(drain)?.mul(dt)?;
    let raw = stored.add(net)?;
    // Subtract before adding traffic: even a sub-ULP write at full capacity is lost.
    let headroom = capacity.sub(stored)?;
    let margin = headroom.sub(max(T::ZERO, net))?;
    let incoming = write.mul(dt)?;
    let outgoing = drain.mul(dt)?;
    let room = headroom.add(outgoing)?;
    let available = stored.add(incoming)?;
    let rejected = generated.sub(write)?.mul(dt)?;
    if ![raw, room, available, rejected].into_iter().all(T::finite) {
        return Err(Error::NonFinite.into());
    }
    Ok(Balance {
        fill: min(capacity, max(T::ZERO, raw)),
        written: min(incoming, room),
        delivered: min(outgoing, available),
        overflow: max(T::ZERO, margin.neg()?),
        write_rejected: rejected,
        empty: max(T::ZERO, raw.neg()?),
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
pub struct Piece<T = f64> {
    pub duration_s: T,
    pub write: T,
    pub drain: T,
}

#[derive(Debug, Default, Clone, Copy)]
pub struct Pieces<T = f64> {
    slots: [Piece<T>; 2],
    len: usize,
}

impl<T> Pieces<T> {
    pub fn iter(&self) -> impl Iterator<Item = &Piece<T>> {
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
    split(stored, capacity, write, drain, dt)
}

/// Split prevalidated rates under the same input conditions as [bounded].
#[inline]
pub fn split<T: Quantity>(
    stored: T,
    capacity: T,
    write: T,
    drain: T,
    dt: T,
) -> Result<Pieces<T>, T::Failure> {
    let net = write.sub(drain)?;
    let until = if net > T::ZERO {
        capacity.sub(stored)?.div(net)?
    } else if net < T::ZERO {
        stored.div(net.neg()?)?
    } else {
        dt
    };
    if !until.finite() {
        return Err(Error::NonFinite.into());
    }
    let first = min(dt, until);
    let steady = min(write, drain);
    let transient = Piece {
        duration_s: first,
        write,
        drain,
    };
    let saturated = Piece {
        duration_s: dt.sub(first)?,
        write: steady,
        drain: steady,
    };
    Ok(if first == T::ZERO {
        Pieces {
            slots: [saturated, transient],
            len: usize::from(dt > T::ZERO),
        }
    } else {
        Pieces {
            slots: [transient, saturated],
            len: 1 + usize::from(saturated.duration_s > T::ZERO),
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

impl core::fmt::Display for StepError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        write!(f, "recorder step {} failed", self.index)
    }
}

impl core::error::Error for StepError {
    fn source(&self) -> Option<&(dyn core::error::Error + 'static)> {
        Some(&self.error)
    }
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

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
    check::<StepError>();
};
