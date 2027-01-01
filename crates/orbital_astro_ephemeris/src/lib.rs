//! Geometric target minus observer, in km and km/s. All times are TDB
//! seconds past J2000. The caller resolves paths, signs and axes before use.
use orbital_trajectory::ephemeris::{
    Clock, Domain, Ephemeris, Epoch, Frame, OrbitError, Position, Scale, Span,
};
pub use orbital_trajectory::V;
mod stage;
pub mod third_body;
pub use stage::{BoundSun, Stage, StagePlan};

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Tdb(pub f64);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Axes {
    Icrf,
    Eme2000,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Output {
    Position,
    State,
}

#[derive(Debug, PartialEq)]
pub enum Error {
    InvalidSource,
    InvalidGrid,
    InvalidPartition,
    InvalidBody,
    InvalidPlan,
    VelocityNotPrepared,
    Coverage { target: i64, observer: i64, at: Tdb },
    NonFinite,
    Encounter,
    ZeroRange,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidSource => f.write_str("invalid ephemeris source"),
            Self::InvalidGrid => f.write_str("invalid ephemeris grid"),
            Self::InvalidPartition => f.write_str("invalid ephemeris partition"),
            Self::InvalidBody => f.write_str("invalid ephemeris body"),
            Self::InvalidPlan => f.write_str("invalid ephemeris plan"),
            Self::VelocityNotPrepared => f.write_str("velocity not prepared"),
            Self::Coverage {
                target,
                observer,
                at,
            } => write!(
                f,
                "no coverage for target {target} relative to observer {observer} at {} s TDB",
                at.0
            ),
            Self::NonFinite => f.write_str("non-finite ephemeris value"),
            Self::Encounter => f.write_str("singular body encounter"),
            Self::ZeroRange => f.write_str("zero range"),
        }
    }
}

impl core::error::Error for Error {}

/// Each series contains xyz triples in descending Chebyshev degree.
/// Type 3 velocity is an independent series, not the derivative of position.
#[derive(Debug, Clone, PartialEq)]
pub struct Record {
    pub mid: f64,
    pub radius: f64,
    pub position: Vec<V>,
    pub velocity: Option<Vec<V>>,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Grid {
    pub init: f64,
    pub step: f64,
    /// Absolute index of the first retained record. Fits can precede zero.
    pub first: i64,
    pub records: Vec<Record>,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Piece {
    pub lo: f64,
    pub hi: f64,
    pub include_lo: bool,
    pub include_hi: bool,
    pub chain: Vec<Grid>,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Metadata {
    pub target: i64,
    pub observer: i64,
    pub axes: Axes,
    pub output: Output,
    /// Caller-supplied identity of the immutable prepared data.
    pub identity: String,
    pub lo: f64,
    pub hi: f64,
}
#[derive(Debug, PartialEq)]
pub struct Source {
    metadata: Metadata,
    pieces: Vec<Piece>,
}

fn finite(v: V) -> Result<V, Error> {
    if v.iter().all(|x| x.is_finite()) {
        Ok(v)
    } else {
        Err(Error::NonFinite)
    }
}

fn series(coefficients: &[V], x: f64) -> Result<V, Error> {
    let (constant, terms) = coefficients.split_last().expect("validated series");
    let mut u = [0.; 3];
    let mut v = u;
    let twice = 2. * x;
    for a in terms {
        let next = std::array::from_fn(|i| a[i] + twice * u[i] - v[i]);
        v = u;
        u = next;
    }
    finite(std::array::from_fn(|i| constant[i] + x * u[i] - v[i]))
}

impl Grid {
    fn index(&self, t: f64) -> f64 {
        ((t - self.init) / self.step).floor() - self.first as f64
    }

    fn validate(&self, lo: f64, hi: f64, output: Output) -> Result<(), Error> {
        let n = self.records.len();
        if n == 0
            || !self.init.is_finite()
            || !self.step.is_finite()
            || self.step <= 0.
            || self.first.unsigned_abs() + n as u64 > (1 << 52)
        {
            return Err(Error::InvalidGrid);
        }
        // The original segment may end exactly at the next index. Only
        // that upper boundary can be owned by the preceding record.
        let end = self.init + (self.first as f64 + n as f64) * self.step;
        if !end.is_finite()
            || hi > end
            || !(self.index(lo) == 0. || (n == 1 && self.index(lo) == 1.))
            || !(n as f64 - 1.0..=n as f64).contains(&self.index(hi))
        {
            return Err(Error::InvalidGrid);
        }
        for (i, r) in self.records.iter().enumerate() {
            let mid = self.init + (self.first as f64 + i as f64 + 0.5) * self.step;
            let tolerance = 4e-16 * mid.abs().max(self.step);
            if !mid.is_finite()
                || !r.mid.is_finite()
                || !r.radius.is_finite()
                || r.radius <= 0.
                || (r.mid - mid).abs() > tolerance
                || (r.radius - self.step / 2.).abs() > tolerance
                || r.velocity.is_some() != (output == Output::State)
            {
                return Err(Error::InvalidGrid);
            }
            for c in std::iter::once(&r.position).chain(&r.velocity) {
                if c.is_empty() || !c.iter().flatten().all(|x| x.is_finite()) {
                    return Err(Error::InvalidGrid);
                }
            }
        }
        Ok(())
    }

    fn evaluate(&self, t: f64, velocity: bool) -> Result<V, Error> {
        let index = (self.index(t) as usize).min(self.records.len() - 1);
        let r = &self.records[index];
        let x = (t - r.mid) / r.radius;
        if !x.is_finite() || !(2. * x).is_finite() {
            return Err(Error::NonFinite);
        }
        series(
            if velocity {
                r.velocity.as_ref().ok_or(Error::VelocityNotPrepared)?
            } else {
                &r.position
            },
            x,
        )
    }
}

impl Source {
    /// Validate a fully resolved, contiguous partition, including point pieces.
    pub fn new(metadata: Metadata, pieces: Vec<Piece>) -> Result<Self, Error> {
        let m = &metadata;
        if m.identity.trim().is_empty() || !m.lo.is_finite() || !m.hi.is_finite() || m.lo > m.hi {
            return Err(Error::InvalidSource);
        }
        let mut next = (m.lo, true);
        for p in &pieces {
            if next != (p.lo, p.include_lo)
                || !p.hi.is_finite()
                || p.lo > p.hi
                || (p.lo == p.hi && !(p.include_lo && p.include_hi))
                || p.chain.is_empty() != (m.target == m.observer)
            {
                return Err(Error::InvalidPartition);
            }
            for g in &p.chain {
                g.validate(p.lo, p.hi, m.output)?;
            }
            next = (p.hi, !p.include_hi);
        }
        if next != (m.hi, false) {
            return Err(Error::InvalidPartition);
        }
        Ok(Self { metadata, pieces })
    }

    pub fn metadata(&self) -> &Metadata {
        &self.metadata
    }

    fn select(&self, at: Tdb) -> Result<&Piece, Error> {
        let t = at.0;
        let m = &self.metadata;
        if !(m.lo..=m.hi).contains(&t) {
            return Err(Error::Coverage {
                target: m.target,
                observer: m.observer,
                at,
            });
        }
        let i = self
            .pieces
            .partition_point(|p| p.hi < t || (p.hi == t && !p.include_hi));
        Ok(&self.pieces[i])
    }

    fn sum(p: &Piece, t: f64, velocity: bool) -> Result<V, Error> {
        p.chain.iter().try_fold([0.; 3], |a, g| {
            let b = g.evaluate(t, velocity)?;
            finite(std::array::from_fn(|i| a[i] + b[i]))
        })
    }
    pub fn position(&self, at: Tdb) -> Result<V, Error> {
        Self::sum(self.select(at)?, at.0, false)
    }
    pub fn state(&self, at: Tdb) -> Result<(V, V), Error> {
        if self.metadata.output != Output::State {
            return Err(Error::VelocityNotPrepared);
        }
        let p = self.select(at)?;
        Ok((Self::sum(p, at.0, false)?, Self::sum(p, at.0, true)?))
    }
    pub fn geocentric(&self) -> Result<Geocentric<'_>, Error> {
        if self.metadata.observer != 399 || self.metadata.axes != Axes::Eme2000 {
            return Err(Error::InvalidSource);
        }
        Ok(Geocentric(self))
    }
    pub fn sun(&self) -> Result<Geocentric<'_>, Error> {
        if self.metadata.target != 10 {
            return Err(Error::InvalidSource);
        }
        self.geocentric()
    }
}

/// Only Earth-relative EME2000 positions can enter a geocentric orbit query.
#[derive(Clone, Copy, Debug)]
pub struct Geocentric<'a>(&'a Source);
const CLOCK: Clock = Clock::J2000(Scale::Tdb);
impl Ephemeris for Geocentric<'_> {
    fn domain(&self) -> Domain {
        let m = self.0.metadata();
        Domain {
            frame: Frame::Eme2000,
            clock: CLOCK,
            span: Span {
                start: Epoch::native(m.lo).expect("finite endpoint"),
                end: Epoch::native(m.hi).expect("finite endpoint"),
                include_start: true,
                include_end: true,
            },
        }
    }
    fn position_at(&self, epoch: Epoch) -> Result<Position, OrbitError> {
        let t = epoch.projected(CLOCK)?;
        let position_km = self.0.position(Tdb(t)).map_err(|e| match e {
            Error::Coverage { .. } => OrbitError::OutsideSpan(epoch),
            _ => OrbitError::NumericalRange(epoch),
        })?;
        Ok(Position { epoch, position_km })
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};
