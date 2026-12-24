//! Monotone pieces of a cubic Hermite interpolant. Keep the arithmetic,
//! including local times and duration accumulation, in scalar replay order.
use super::{Halt, Network, Vector, MAX};

struct Cubic {
    a: f64,
    h: f64,
    x: f64,
    b: f64,
    c: f64,
    d: f64,
}

impl Cubic {
    fn value(&self, time: f64) -> f64 {
        let u = (time - self.a) / self.h;
        self.x + u * (self.b + u * (self.c + u * self.d))
    }

    fn roots(&self) -> [f64; 2] {
        let (b, c, d) = (self.b, self.c, self.d);
        let disc = c * c - 3. * d * b;
        if d == 0. && c != 0. {
            [-b / (2. * c), 0.]
        } else if d == 0. || disc <= 0. {
            [0., 0.]
        } else {
            let z = if c >= 0. {
                -c - disc.sqrt()
            } else {
                -c + disc.sqrt()
            };
            let (u, v) = (z / (3. * d), b / z);
            [u.min(v), u.max(v)]
        }
    }

    fn crossing(&self, mut a: f64, mut b: f64, sign: f64, limit: f64) -> f64 {
        for _ in 0..48 {
            let mid = (a + b) / 2.;
            if sign * (self.value(mid) - limit) < 0. {
                a = mid;
            } else {
                b = mid;
            }
        }
        (a + b) / 2.
    }
}

pub(super) struct Scan {
    pub low: Vector,
    pub high: Vector,
    pub dense: [bool; MAX],
    pub any: bool,
    pub violated: bool,
}

impl Scan {
    pub fn new(t: Vector, net: &Network, reach: f64) -> Self {
        let mut s = Self {
            low: t,
            high: t,
            dense: [false; MAX],
            any: false,
            violated: false,
        };
        for (i, &(lo, hi)) in net.limits.iter().enumerate() {
            let band = reach / net.nodes[i].0;
            s.dense[i] = t[i] - lo <= band || hi - t[i] <= band;
            s.any |= s.dense[i];
        }
        s
    }

    pub fn endpoints(&mut self, mid: &Vector, y: &Vector, net: &Network) -> Result<(), Halt> {
        for (i, &(lo, hi)) in net.limits.iter().enumerate() {
            self.low[i] = self.low[i].min(mid[i]).min(y[i]);
            self.high[i] = self.high[i].max(mid[i]).max(y[i]);
            if !self.dense[i] && (self.low[i] < lo || self.high[i] > hi) {
                return Err(Halt::DenseLimit);
            }
        }
        Ok(())
    }

    pub fn piece(
        &mut self,
        span: (f64, f64),
        start: (&Vector, &Vector),
        end: (&Vector, &Vector),
        net: &Network,
        outside: &mut [[f64; 4]],
    ) -> Result<(), Halt> {
        let (a, h) = span;
        for (i, bounds) in net.bounds.iter().enumerate() {
            if !self.dense[i] {
                continue;
            }
            let x = start.0[i];
            let y = end.0[i];
            let b = h * start.1[i];
            let e = h * end.1[i];
            let f = Cubic {
                a,
                h,
                x,
                b,
                c: 3. * (y - x) - 2. * b - e,
                d: b + e - 2. * (y - x),
            };
            let mut left = (a, x);
            for u in f
                .roots()
                .into_iter()
                .filter(|&u| u > 0. && u < 1.)
                .chain([1.])
            {
                let time = a + h * u;
                let value = if u == 1. { y } else { f.value(time) };
                self.low[i] = self.low[i].min(value);
                self.high[i] = self.high[i].max(value);
                for (j, &(sign, limit, _, seen)) in bounds.iter().enumerate() {
                    let l = sign * (left.1 - limit) < 0.;
                    let r = sign * (value - limit) < 0.;
                    if !l && !r {
                        continue;
                    }
                    // Return the first violating edge for complete scalar
                    // evidence. Subsequent durations start at the saved sum.
                    if !seen || !l {
                        return Err(Halt::DenseLimit);
                    }
                    let stop = if r {
                        time
                    } else {
                        f.crossing(left.0, time, sign, limit)
                    };
                    outside[i][j] += stop - left.0;
                    self.violated = true;
                }
                left = (time, value);
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn boundary_roots_and_linear_derivative() {
        let mut f = Cubic {
            a: 0.,
            h: 1.,
            x: 300.,
            b: 0.,
            c: -1.5,
            d: 1.,
        };
        assert_eq!(f.roots(), [0., 1.]);
        f.d = 0.;
        f.b = 1.5;
        assert_eq!(f.roots(), [0.5, 0.]);
        f.b = 1.;
        f.c = 0.;
        assert_eq!(f.roots(), [0., 0.]);
        assert!((f.crossing(0., 1., 1., 301.) - 1.).abs() < 1e-12);
        assert!(f.crossing(0., 1., 1., 300.).abs() < 1e-12);
    }
}
