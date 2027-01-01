//! Six Cartesian derivatives. A constant does not participate in the product
//! rule. This distinction preserves signed zeros in the ground arithmetic.
use crate::{finite, Error, State};
use std::{
    array::from_fn,
    ops::{Add, Div, Mul, Sub},
};

#[derive(Clone, Copy, Debug)]
pub(crate) struct D(pub f64, pub Option<State>);
pub(crate) fn c(x: f64) -> D {
    D(x, None)
}
impl D {
    pub fn check(self) -> Result<Self, Error> {
        finite(self.0)?;
        if let Some(g) = self.1 {
            for x in g {
                finite(x)?;
            }
        }
        Ok(self)
    }
    pub fn grad(self) -> State {
        self.1.unwrap_or([0.; 6])
    }
    fn chain(self, x: f64, k: f64) -> D {
        D(x, self.1.map(|g| g.map(|a| a * k)))
    }
    pub fn sqrt(self) -> D {
        let x = self.0.sqrt();
        self.chain(x, 0.5 / x)
    }
    pub fn sin(self) -> D {
        self.chain(std::hint::black_box(self.0).sin(), self.0.cos())
    }
    pub fn atan2(self, x: D) -> D {
        let (a, b) = (self.0, x.0);
        c(a.atan2(b)) + ((self - c(a)) * c(b) - (x - c(b)) * c(a)) / c(a * a + b * b)
    }
}
impl Add for D {
    type Output = D;
    fn add(self, b: D) -> D {
        D(
            self.0 + b.0,
            match (self.1, b.1) {
                (Some(g), Some(h)) => Some(from_fn(|i| g[i] + h[i])),
                (g, h) => g.or(h),
            },
        )
    }
}
impl Sub for D {
    type Output = D;
    fn sub(self, b: D) -> D {
        D(
            self.0 - b.0,
            match (self.1, b.1) {
                (Some(g), Some(h)) => Some(from_fn(|i| g[i] - h[i])),
                (None, Some(h)) => Some(h.map(|x| -x)),
                (g, None) => g,
            },
        )
    }
}
impl Mul for D {
    type Output = D;
    #[allow(clippy::suspicious_arithmetic_impl)] // Cartesian product rule
    fn mul(self, b: D) -> D {
        D(
            self.0 * b.0,
            match (self.1, b.1) {
                (Some(g), Some(h)) => Some(from_fn(|i| g[i] * b.0 + h[i] * self.0)),
                (Some(g), None) => Some(g.map(|x| x * b.0)),
                (None, Some(h)) => Some(h.map(|x| x * self.0)),
                _ => None,
            },
        )
    }
}
impl Div for D {
    type Output = D;
    #[allow(clippy::suspicious_arithmetic_impl)] // Ground divides by multiplying by the reciprocal.
    fn div(self, b: D) -> D {
        let q = b.0 * b.0;
        if !b.0.is_finite() || (b.1.is_some() && !q.is_finite()) {
            return c(f64::NAN);
        }
        self * b.chain(1. / b.0, -1. / q)
    }
}

pub type V = [D; 3];
pub fn vars(s: State, start: usize) -> V {
    from_fn(|i| {
        let mut g = [0.; 6];
        g[i + start] = 1.;
        D(s[i + start], Some(g))
    })
}
pub fn plain(v: V) -> V {
    v.map(|x| c(x.0))
}
pub fn check(v: V) -> Result<(), Error> {
    for x in v {
        x.check()?;
    }
    Ok(())
}
pub fn add(a: V, b: V) -> V {
    from_fn(|i| a[i] + b[i])
}
pub fn sub(a: V, b: V) -> V {
    from_fn(|i| a[i] - b[i])
}
pub fn scale(a: V, b: D) -> V {
    a.map(|x| x * b)
}
pub fn dot([a, b, c]: V, [x, y, z]: V) -> D {
    a * x + b * y + c * z
}
pub fn norm(a: V) -> D {
    dot(a, a).sqrt()
}
pub fn cross([a, b, c]: V, [x, y, z]: V) -> V {
    [b * z - c * y, c * x - a * z, a * y - b * x]
}
