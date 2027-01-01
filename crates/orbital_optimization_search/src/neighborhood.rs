//! One deterministic axis poll. A bound rejection never consumes an offer.
use std::cmp::Ordering;

pub const MAX_AXES: usize = 32;
pub const DEFAULT_ALTERNATIVES: usize = 17;
pub const MAX_ALTERNATIVES: usize = 1 + 2 * MAX_AXES;

/// Integer coordinates widen on addition. Mixed arithmetic uses binary64.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Number<I = i64> {
    Integer(I),
    Float(f64),
}
use Number::{Float, Integer};

#[derive(Clone, Copy, Debug)]
pub struct Axis<'a> {
    pub name: &'a [u8],
    pub value: Number,
    pub step: Number,
    pub bounds: Option<(Number, Number)>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Direction {
    Decrease,
    Increase,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Outcome {
    Offered,
    BelowMinimum,
    AboveMaximum,
    AlternativeLimit,
}

#[derive(Debug, PartialEq)]
pub struct Attempt {
    pub generation: usize,
    /// Zero-based index into the sorted seed axes.
    pub axis: usize,
    pub direction: Direction,
    pub delta: Number,
    pub to: Number<i128>,
    pub outcome: Outcome,
}

#[derive(Debug)]
pub struct Neighborhood<'a> {
    /// The seed is always offered at generation zero.
    pub seed: &'a [Axis<'a>],
    pub attempts: Vec<Attempt>,
    /// Includes the seed.
    pub alternatives: usize,
    pub truncated: usize,
}

#[derive(Debug, PartialEq, Eq)]
pub enum Error {
    AxisCount,
    DuplicateName,
    InvalidStep,
    NonFinite,
    InvertedBounds,
    SeedOutsideBounds,
    InvalidLimit,
    Overflow,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::AxisCount => f.write_str("invalid axis count"),
            Self::DuplicateName => f.write_str("duplicate axis name"),
            Self::InvalidStep => f.write_str("invalid search step"),
            Self::NonFinite => f.write_str("non-finite search value"),
            Self::InvertedBounds => f.write_str("inverted search bounds"),
            Self::SeedOutsideBounds => f.write_str("seed outside search bounds"),
            Self::InvalidLimit => f.write_str("invalid neighborhood limit"),
            Self::Overflow => f.write_str("neighborhood arithmetic overflow"),
        }
    }
}

impl core::error::Error for Error {}

impl Number {
    fn checked(self) -> Result<Self, Error> {
        match self {
            Float(v) if !v.is_finite() => Err(Error::NonFinite),
            _ => Ok(self),
        }
    }
    fn wide(self) -> Number<i128> {
        match self {
            Integer(i) => Integer(i.into()),
            Float(f) => Float(f),
        }
    }
    fn float(self) -> f64 {
        match self {
            Integer(i) => i as f64,
            Float(f) => f,
        }
    }
    fn add(self, delta: Self) -> Result<Number<i128>, Error> {
        if let (Integer(a), Integer(b)) = (self, delta) {
            return Ok(Integer(i128::from(a) + i128::from(b)));
        }
        let sum = self.float() + delta.float();
        if sum.is_finite() {
            Ok(Float(sum))
        } else {
            Err(Error::Overflow)
        }
    }
}

// Compare the integral part exactly, including moves past the i64 range.
// Casting the integer to binary64 could erase a one-unit violation.
fn mixed(i: i128, f: f64) -> Ordering {
    if f >= -(i128::MIN as f64) {
        Ordering::Less
    } else if f < i128::MIN as f64 {
        Ordering::Greater
    } else {
        i.cmp(&(f as i128))
            .then_with(|| 0.0_f64.partial_cmp(&f.fract()).expect("finite"))
    }
}
fn compare(a: Number<i128>, b: Number) -> Ordering {
    match (a, b) {
        (Integer(i), Integer(j)) => i.cmp(&i128::from(j)),
        (Integer(i), Float(f)) => mixed(i, f),
        (Float(f), Integer(i)) => mixed(i.into(), f).reverse(),
        (Float(f), Float(g)) => f.partial_cmp(&g).expect("finite"),
    }
}

impl Axis<'_> {
    fn validate(self) -> Result<(), Error> {
        self.value.checked()?;
        if self.step.checked()?.float() <= 0.0 {
            return Err(Error::InvalidStep);
        }
        if let Some((lo, hi)) = self.bounds {
            if compare(lo.checked()?.wide(), hi.checked()?).is_gt() {
                return Err(Error::InvertedBounds);
            }
            if self.rejection(self.value.wide()).is_some() {
                return Err(Error::SeedOutsideBounds);
            }
        }
        Ok(())
    }

    fn rejection(self, value: Number<i128>) -> Option<Outcome> {
        let (lo, hi) = self.bounds?;
        if compare(value, lo).is_lt() {
            Some(Outcome::BelowMinimum)
        } else if compare(value, hi).is_gt() {
            Some(Outcome::AboveMaximum)
        } else {
            None
        }
    }
}

/// Sort the caller's axes by opaque byte name in place. Return every trial,
/// including moves beyond the offer limit, in generation order.
pub fn generate<'a>(axes: &'a mut [Axis<'_>], limit: usize) -> Result<Neighborhood<'a>, Error> {
    if !(1..=MAX_AXES).contains(&axes.len()) {
        return Err(Error::AxisCount);
    }
    if !(1..=MAX_ALTERNATIVES).contains(&limit) {
        return Err(Error::InvalidLimit);
    }
    axes.sort_unstable_by_key(|a| a.name);
    if axes.windows(2).any(|pair| pair[0].name == pair[1].name) {
        return Err(Error::DuplicateName);
    }
    let mut attempts = Vec::with_capacity(2 * axes.len());
    let mut alternatives = 1;
    let mut truncated = 0;
    for (axis, &input) in axes.iter().enumerate() {
        input.validate()?;
        let negative = match input.step {
            Integer(i) => Integer(-i),
            Float(f) => Float(-f),
        };
        for (direction, delta) in [
            (Direction::Decrease, negative),
            (Direction::Increase, input.step),
        ] {
            let to = input.value.add(delta)?;
            let outcome = if let Some(reason) = input.rejection(to) {
                reason
            } else if alternatives == limit {
                truncated += 1;
                Outcome::AlternativeLimit
            } else {
                alternatives += 1;
                Outcome::Offered
            };
            attempts.push(Attempt {
                generation: attempts.len() + 1,
                axis,
                direction,
                delta,
                to,
                outcome,
            });
        }
    }
    Ok(Neighborhood {
        seed: axes,
        attempts,
        alternatives,
        truncated,
    })
}
