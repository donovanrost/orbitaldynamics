use crate::Error;
use orbital_data_storage_recorder::Quantity;
use std::cmp::Ordering;

/// Integral counts and epochs stay integral until combined with a real
/// value or divided. Equality is numeric, even across representations.
#[derive(Clone, Copy, Debug)]
pub enum Number {
    /// Convert directly to nearest binary64, ties to even.
    Integer(i128),
    /// Convert the magnitude one 64-bit limb at a time. This rounding
    /// convention propagates through integral operations with either operand.
    Limb64(i128),
    Float(f64),
}
use Number::{Float, Integer, Limb64};

impl Default for Number {
    fn default() -> Self {
        Integer(0)
    }
}

impl Number {
    pub fn real(self) -> f64 {
        match self {
            Integer(x) => x as f64,
            Limb64(x) => {
                let magnitude = x.unsigned_abs();
                let high = (magnitude >> 64) as f64;
                let low = (magnitude as u64) as f64;
                let value = high * 18446744073709551616.0 + low;
                if x < 0 { -value } else { value }
            }
            Float(x) => x,
        }
    }
    pub(crate) fn checked(x: f64) -> Result<Self, Error> {
        if x.is_finite() {
            Ok(Float(x))
        } else {
            Err(Error::Arithmetic)
        }
    }
    pub(crate) fn min(self, b: Self) -> Self {
        if self <= b { self } else { b }
    }
    pub(crate) fn max(self, b: Self) -> Self {
        if self >= b { self } else { b }
    }
    pub(crate) fn key(self) -> (u8, i128) {
        match self {
            Integer(i) | Limb64(i) => (0, i),
            Float(x) => (1, x.to_bits().into()),
        }
    }
}

fn compare(i: i128, f: f64) -> Option<Ordering> {
    // At 2^127, saturating float-to-integer conversion would give a false tie.
    let lower = i128::MIN as f64;
    if f >= -lower {
        return Some(Ordering::Less);
    }
    if f < lower {
        return Some(Ordering::Greater);
    }
    match i.cmp(&(f as i128)) {
        Ordering::Equal => 0.0_f64.partial_cmp(&f.fract()),
        order if !f.is_nan() => Some(order),
        _ => None,
    }
}
impl PartialOrd for Number {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        match (*self, *other) {
            (Integer(a) | Limb64(a), Integer(b) | Limb64(b)) => Some(a.cmp(&b)),
            (Float(a), Float(b)) => a.partial_cmp(&b),
            (Integer(i) | Limb64(i), Float(f)) => compare(i, f),
            (Float(f), Integer(i) | Limb64(i)) => compare(i, f).map(Ordering::reverse),
        }
    }
}
impl PartialEq for Number {
    fn eq(&self, other: &Self) -> bool {
        self.partial_cmp(other) == Some(Ordering::Equal)
    }
}

impl Quantity for Number {
    type Failure = Error;
    const ZERO: Self = Float(0.);
    fn finite(self) -> bool {
        self.real().is_finite()
    }
    fn add(self, b: Self) -> Result<Self, Error> {
        match (self, b) {
            (Integer(x), Integer(y)) => x.checked_add(y).map(Integer).ok_or(Error::IntegerOverflow),
            (Integer(x) | Limb64(x), Integer(y) | Limb64(y)) => {
                x.checked_add(y).map(Limb64).ok_or(Error::IntegerOverflow)
            }
            _ => Self::checked(self.real() + b.real()),
        }
    }
    fn sub(self, b: Self) -> Result<Self, Error> {
        match (self, b) {
            (Integer(x), Integer(y)) => x.checked_sub(y).map(Integer).ok_or(Error::IntegerOverflow),
            (Integer(x) | Limb64(x), Integer(y) | Limb64(y)) => {
                x.checked_sub(y).map(Limb64).ok_or(Error::IntegerOverflow)
            }
            _ => Self::checked(self.real() - b.real()),
        }
    }
    fn mul(self, b: Self) -> Result<Self, Error> {
        match (self, b) {
            (Integer(x), Integer(y)) => x.checked_mul(y).map(Integer).ok_or(Error::IntegerOverflow),
            (Integer(x) | Limb64(x), Integer(y) | Limb64(y)) => {
                x.checked_mul(y).map(Limb64).ok_or(Error::IntegerOverflow)
            }
            _ => Self::checked(self.real() * b.real()),
        }
    }
    fn div(self, b: Self) -> Result<Self, Error> {
        Self::checked(self.real() / b.real())
    }
    fn neg(self) -> Result<Self, Error> {
        match self {
            Float(x) => Self::checked(-x),
            Limb64(i) => i.checked_neg().map(Limb64).ok_or(Error::IntegerOverflow),
            Integer(i) => i.checked_neg().map(Integer).ok_or(Error::IntegerOverflow),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn mixed_rounding_profiles() {
        let edge = (1_i128 << 116) + (1_i128 << 63) + 1;
        for sign in [-1, 1] {
            assert_eq!(Limb64(sign * edge).real(), (sign * (1_i128 << 116)) as f64);
            assert_ne!(Limb64(sign * edge).real(), Integer(sign * edge).real());
            assert_eq!(
                Limb64(sign * edge).mul(Integer(1)).unwrap().real(),
                Limb64(sign * edge).real()
            );
            assert_eq!(Limb64(sign * edge), Integer(sign * edge));
        }
    }

    #[test]
    fn compare_without_rounding_counts() {
        for power in [53, 63, 90, 126] {
            let i = 1_i128 << power;
            assert!(Integer(i + 1) > Float(i as f64));
            assert!(Integer(-i - 1) < Float(-(i as f64)));
            assert_eq!(Integer(i + 1).real(), i as f64);
        }
        assert!(Integer(i128::MAX) < Float(-(i128::MIN as f64)));
        assert_eq!(Integer(i128::MIN), Float(i128::MIN as f64));
        assert!(Integer(-1) > Float(-1.5));
        assert_eq!(Integer(0), Float(-0.));
        assert_ne!(Float(-0.).key(), Float(0.).key());
        assert_eq!(
            Integer(i128::MAX).add(Integer(1)),
            Err(Error::IntegerOverflow)
        );
    }
}
