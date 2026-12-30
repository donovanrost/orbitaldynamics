//! Monotone pieces of a cubic Hermite interpolant. Keep the arithmetic,
//! including local times and duration accumulation, in scalar replay order.
use super::{solver::Controls, *};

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

#[derive(Debug)]
pub struct Scan {
    pub temperatures: Vector,
    pub accepted: usize,
    pub rejected_j: Option<f64>,
    pub retries: usize,
    pub outside: Vec<[f64; 4]>,
    /// First new crossing, relative to the start of this interval.
    pub first: Vec<[Option<f64>; 4]>,
    pub(crate) missed: [bool; MAX],
    pub low: Vector,
    pub high: Vector,
    pub dense: [bool; MAX],
    pub any: bool,
    pub violated: bool,
}

impl Scan {
    pub(crate) fn new(
        t: Vector,
        net: &Controls,
        nodes: &[Coefficients],
        reach: f64,
        forced: &[bool; MAX],
    ) -> Self {
        let mut s = Self {
            temperatures: t,
            accepted: 0,
            rejected_j: (!net.compact).then_some(0.),
            retries: 0,
            outside: Vec::new(),
            first: if net.compact {
                Vec::new()
            } else {
                vec![[None; 4]; nodes.len()]
            },
            missed: [false; MAX],
            low: t,
            high: t,
            dense: [false; MAX],
            any: false,
            violated: false,
        };
        for (i, row) in net.bounds.iter().enumerate() {
            let (lo, hi) = (row[row.len() - 2].1, row[row.len() - 1].1);
            let band = reach / nodes[i].0;
            s.dense[i] = forced[i] || t[i] - lo <= band || hi - t[i] <= band;
            s.any |= s.dense[i];
        }
        if s.any || !net.compact {
            s.outside = net
                .bounds
                .iter()
                .map(|row| std::array::from_fn(|j| row.get(j).map_or(0., |b| b.2)))
                .collect();
        }
        s
    }

    pub(crate) fn endpoints(
        &mut self,
        mid: &Vector,
        y: &Vector,
        net: &Controls,
    ) -> Result<(), Failure> {
        for (i, row) in net.bounds.iter().enumerate() {
            let (lo, hi) = (row[row.len() - 2].1, row[row.len() - 1].1);
            self.low[i] = self.low[i].min(mid[i]).min(y[i]);
            self.high[i] = self.high[i].max(mid[i]).max(y[i]);
            if !self.dense[i] && (self.low[i] < lo || self.high[i] > hi) {
                if net.compact {
                    return Err(Failure::DenseLimit);
                }
                self.missed[i] = true;
            }
        }
        Ok(())
    }

    pub(crate) fn piece(
        &mut self,
        span: (f64, f64),
        start: (&Vector, &Vector),
        end: (&Vector, &Vector),
        net: &Controls,
    ) -> Result<(), Failure> {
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
                    if net.compact && (!seen || !l) {
                        return Err(Failure::DenseLimit);
                    }
                    let stop = if r {
                        time
                    } else {
                        f.crossing(left.0, time, sign, limit)
                    };
                    let start = if l {
                        left.0
                    } else {
                        f.crossing(left.0, time, -sign, limit)
                    };
                    if !net.compact {
                        self.first[i][j].get_or_insert(start);
                    }
                    self.outside[i][j] += stop - start;
                    self.violated = true;
                }
                left = (time, value);
            }
        }
        Ok(())
    }
}

impl Scan {
    pub(crate) fn analytic(
        &mut self,
        node: Coefficients,
        dt: f64,
        net: &Controls,
    ) -> Result<(), Failure> {
        let (c, q, k, s, _) = node;
        let x = self.temperatures[0];
        let at = |t| evolve(x, q, k, c, s, t);
        let (y, loss) = at(dt);
        if !positive(y) || !loss.is_finite() {
            return Err(Failure::Integration {
                trials: 1,
                retries: 0,
            });
        }
        self.temperatures[0] = y;
        self.accepted = 1;
        self.rejected_j = (!net.compact).then_some(loss);
        let end = self.temperatures;
        self.endpoints(&end, &end, net)?;
        for (j, &(sign, v, _, seen)) in net.bounds[0].iter().enumerate() {
            let left = sign * (x - v) < 0.;
            let right = sign * (y - v) < 0.;
            if !left && !right {
                continue;
            }
            if net.compact && (!seen || !left) {
                return Err(Failure::DenseLimit);
            }
            let mut a = 0.;
            let mut b = dt;
            if left != right {
                for _ in 0..48 {
                    let m = (a + b) / 2.;
                    let direction = if left { sign } else { -sign };
                    if direction * (at(m).0 - v) < 0. {
                        a = m;
                    } else {
                        b = m;
                    }
                }
            }
            let root = (a + b) / 2.;
            let from = if left { 0. } else { root };
            if !net.compact {
                self.first[0][j] = Some(from);
            }
            self.outside[0][j] += if right { dt } else { root } - from;
            self.violated = true;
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
