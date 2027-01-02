//! Forward arithmetic for the operations in the point-mass law only.
use core::array::from_fn;

pub(super) trait Scalar: Copy {
    fn value(self) -> f64;
    fn add(self, b: Self) -> Self;
    fn mul(self, b: Self) -> Self;
    fn root(self) -> Self;
    /// Constant numerator. Avoid squaring a potentially large denominator.
    fn ratio(self, numerator: f64) -> Self;
}

impl Scalar for f64 {
    fn value(self) -> f64 {
        self
    }
    fn add(self, b: Self) -> Self {
        self + b
    }
    fn mul(self, b: Self) -> Self {
        self * b
    }
    fn root(self) -> Self {
        self.sqrt()
    }
    fn ratio(self, numerator: f64) -> Self {
        numerator / self
    }
}

/// Three simultaneous position tangents.
#[derive(Clone, Copy)]
pub(super) struct Dual(pub f64, pub [f64; 3]);

impl Scalar for Dual {
    fn value(self) -> f64 {
        self.0
    }
    fn add(self, b: Self) -> Self {
        Self(self.0 + b.0, from_fn(|i| self.1[i] + b.1[i]))
    }
    fn mul(self, b: Self) -> Self {
        Self(self.0 * b.0, from_fn(|i| self.1[i] * b.0 + self.0 * b.1[i]))
    }
    fn root(self) -> Self {
        let s = self.0.sqrt();
        Self(s, self.1.map(|v| v / (2. * s)))
    }
    fn ratio(self, numerator: f64) -> Self {
        let k = numerator / self.0;
        Self(k, self.1.map(|v| -k * (v / self.0)))
    }
}

/// Value, first and second derivatives (not Taylor coefficients).
#[derive(Clone, Copy)]
pub(super) struct Jet(pub f64, pub f64, pub f64);

impl Scalar for Jet {
    fn value(self) -> f64 {
        self.0
    }
    fn add(self, b: Self) -> Self {
        Self(self.0 + b.0, self.1 + b.1, self.2 + b.2)
    }
    fn mul(self, b: Self) -> Self {
        Self(
            self.0 * b.0,
            self.1 * b.0 + self.0 * b.1,
            self.2 * b.0 + 2. * (self.1 * b.1) + self.0 * b.2,
        )
    }
    fn root(self) -> Self {
        // Differentiate s² = q twice.
        let s = self.0.sqrt();
        let ds = self.1 / (2. * s);
        Self(s, ds, (self.2 - 2. * ds * ds) / (2. * s))
    }
    fn ratio(self, numerator: f64) -> Self {
        let k = numerator / self.0;
        let t = self.1 / self.0;
        let dk = -k * t;
        Self(k, dk, -k * (self.2 / self.0) - 2. * (dk * t))
    }
}
