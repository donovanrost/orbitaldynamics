//! Ordered integer and binary64 arithmetic for weighted planning objectives.
//! Integer overflow is reported before any loss of precision.
use crate::Error;
use std::cmp::Ordering;

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Number {
    Integer(i64),
    Float(f64),
}

use Number::{Float, Integer};

impl Number {
    pub fn finite(self) -> Result<Self, Error> {
        if matches!(self, Float(x) if !x.is_finite()) {
            Err(Error::NonFinite)
        } else {
            Ok(self)
        }
    }

    pub fn as_f64(self) -> f64 {
        match self {
            Integer(i) => i as f64,
            Float(f) => f,
        }
    }

    pub fn plus(self, other: Self) -> Result<Self, Error> {
        match (self, other) {
            (Integer(a), Integer(b)) => a.checked_add(b).map(Integer).ok_or(Error::Overflow),
            _ => Float(self.as_f64() + other.as_f64()).finite(),
        }
    }

    pub fn minus(self, other: Self) -> Result<Self, Error> {
        match (self, other) {
            (Integer(a), Integer(b)) => a.checked_sub(b).map(Integer).ok_or(Error::Overflow),
            _ => Float(self.as_f64() - other.as_f64()).finite(),
        }
    }

    pub fn times(self, other: Self) -> Result<Self, Error> {
        match (self, other) {
            (Integer(a), Integer(b)) => a.checked_mul(b).map(Integer).ok_or(Error::Overflow),
            _ => Float(self.as_f64() * other.as_f64()).finite(),
        }
    }

    pub fn negative(self) -> Result<Self, Error> {
        match self {
            Integer(i) => i.checked_neg().map(Integer).ok_or(Error::Overflow),
            Float(x) => Float(-x).finite(),
        }
    }

    /// Left fold from integer zero, including the first addition.
    pub fn sum(values: impl IntoIterator<Item = Self>) -> Result<Self, Error> {
        values.into_iter().try_fold(Integer(0), Self::plus)
    }

    pub fn compare(self, other: Self) -> Result<Ordering, Error> {
        // Casting to i128 saturates outside its range, still strictly beyond i64.
        fn mixed(i: i64, f: f64) -> Ordering {
            i128::from(i)
                .cmp(&(f as i128))
                .then_with(|| 0.0_f64.partial_cmp(&f.fract()).unwrap())
        }
        Ok(match (self.finite()?, other.finite()?) {
            (Integer(a), Integer(b)) => a.cmp(&b),
            (Float(a), Float(b)) => a.partial_cmp(&b).unwrap(),
            (Integer(i), Float(f)) => mixed(i, f),
            (Float(f), Integer(i)) => mixed(i, f).reverse(),
        })
    }
}
