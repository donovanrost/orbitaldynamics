//! Deliberately narrow binary64 interval operations for the finite test domain.
//! Inputs are ordered, closed and finite. Stop on overflow rather than clipping.
use crate::gravity::Scalar;
use std::ops::{Add, Mul};

#[derive(Clone, Copy, Debug)]
pub struct Interval(pub f64, pub f64);

impl Interval {
    pub fn point(x: f64) -> Self {
        assert!(x.is_finite());
        Self(x, x)
    }
    fn widen(lo: f64, hi: f64) -> Self {
        let value = Self(lo.next_down(), hi.next_up());
        assert!(value.finite());
        value
    }
}

impl Add for Interval {
    type Output = Self;
    fn add(self, b: Self) -> Self {
        Self::widen(self.0 + b.0, self.1 + b.1)
    }
}

impl Mul for Interval {
    type Output = Self;
    fn mul(self, b: Self) -> Self {
        let products = [self.0 * b.0, self.0 * b.1, self.1 * b.0, self.1 * b.1];
        Self::widen(
            products.into_iter().reduce(f64::min).unwrap(),
            products.into_iter().reduce(f64::max).unwrap(),
        )
    }
}

impl Scalar for Interval {
    fn finite(self) -> bool {
        self.0.is_finite() && self.1.is_finite() && self.0 <= self.1
    }
    fn positive(self) -> bool {
        self.0 > 0.0
    }
    fn negative(self) -> bool {
        self.1 < 0.0
    }
    fn negative_inverse_sqrt(self) -> Self {
        assert!(self.positive());
        let roots = Self::widen(self.0.sqrt(), self.1.sqrt());
        assert!(roots.positive());
        Self::widen(-1. / roots.0, -1. / roots.1)
    }
}
