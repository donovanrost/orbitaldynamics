use super::Error;
use std::cmp::Ordering;

/// Rounding when a large integral score participates in floating arithmetic.
#[derive(Clone, Copy, Debug, Default)]
pub enum Conversion {
    #[default]
    Nearest,
    /// Accumulate rounded unsigned words, most significant first.
    Limbs64,
}

/// Numeric comparisons use value. Frontier key equality uses representation.
#[derive(Clone, Copy, Debug)]
pub enum Number {
    Integer(i128),
    Float(f64),
}
use Number::*;

impl PartialEq for Number {
    fn eq(&self, other: &Self) -> bool {
        match (*self, *other) {
            (Integer(a), Integer(b)) => a == b,
            (Float(a), Float(b)) => a.to_bits() == b.to_bits(),
            _ => false,
        }
    }
}
impl Eq for Number {}
impl std::hash::Hash for Number {
    fn hash<H: std::hash::Hasher>(&self, state: &mut H) {
        std::mem::discriminant(self).hash(state);
        match self {
            Integer(i) => i.hash(state),
            Float(f) => f.to_bits().hash(state),
        }
    }
}
fn mixed(i: i128, f: f64) -> Ordering {
    if f >= -(i128::MIN as f64) {
        Ordering::Less
    } else if f < i128::MIN as f64 {
        Ordering::Greater
    } else {
        i.cmp(&(f as i128))
            .then_with(|| 0.0_f64.partial_cmp(&f.fract()).unwrap())
    }
}

impl Number {
    pub(crate) fn compare(self, b: Self) -> Ordering {
        match (self, b) {
            (Integer(i), Integer(j)) => i.cmp(&j),
            (Float(x), Float(y)) => x.partial_cmp(&y).unwrap(),
            (Integer(i), Float(y)) => mixed(i, y),
            (Float(x), Integer(j)) => mixed(j, x).reverse(),
        }
    }
    pub(crate) fn valid(self, lo: i128, hi: i128) -> bool {
        !matches!(self,Float(x) if !x.is_finite())
            && !self.compare(Integer(lo)).is_lt()
            && !self.compare(Integer(hi)).is_gt()
    }
    pub(crate) fn positive(self) -> bool {
        self.compare(Integer(0)).is_gt()
    }
    pub(crate) fn min(self, b: Self) -> Self {
        if self.compare(b).is_gt() {
            b
        } else {
            self
        }
    }
    pub(crate) fn max(self, b: Self) -> Self {
        if self.compare(b).is_lt() {
            b
        } else {
            self
        }
    }
    pub(crate) fn float(self, c: Conversion) -> f64 {
        match self {
            Float(f) => f,
            Integer(i) if matches!(c, Conversion::Limbs64) => {
                let m = i.unsigned_abs();
                let v = (m >> 64) as f64 * 18446744073709551616.0 + (m as u64) as f64;
                if i < 0 {
                    -v
                } else {
                    v
                }
            }
            Integer(i) => i as f64,
        }
    }
    // Time, credit, usage and single products are bounded by the validated inputs.
    pub(crate) fn sub(self, b: Self) -> Self {
        match (self, b) {
            (Integer(i), Integer(j)) => Integer(i - j),
            _ => Float(self.float(Conversion::Nearest) - b.float(Conversion::Nearest)),
        }
    }
    pub(crate) fn mul(self, b: Self) -> Self {
        match (self, b) {
            (Integer(i), Integer(j)) => Integer(i * j),
            _ => Float(self.float(Conversion::Nearest) * b.float(Conversion::Nearest)),
        }
    }
    pub(crate) fn add(self, b: Self, c: Conversion) -> Result<Self, Error> {
        match (self, b) {
            (Integer(i), Integer(j)) => i.checked_add(j).map(Integer).ok_or(Error::Overflow),
            _ => {
                let v = self.float(c) + b.float(c);
                if v.is_finite() {
                    Ok(Float(v))
                } else {
                    Err(Error::Overflow)
                }
            }
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn representation_and_mixed_scores() {
        assert_ne!(Integer(2), Float(2.0));
        assert_ne!(Float(0.0), Float(-0.0));
        assert!(Integer(2).compare(Float(2.0)).is_eq());
        assert!(Integer((1 << 53) + 1)
            .compare(Float((1u64 << 53) as f64))
            .is_gt());
        let i = Integer((1 << 65) - 2049);
        for (c, bits) in [
            (Conversion::Nearest, 0x43ffffffffffffff),
            (Conversion::Limbs64, 0x4400000000000000),
        ] {
            assert_eq!(i.add(Float(0.0), c).unwrap(), Float(f64::from_bits(bits)));
        }
        assert_eq!(
            Integer(i128::MAX).add(Integer(1), Conversion::Nearest),
            Err(Error::Overflow)
        );
    }
}
