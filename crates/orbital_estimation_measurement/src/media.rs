//! Niell mapping with prepared seasonal coefficients and delay derivatives.
use crate::{
    dual::{c, D},
    Atmosphere, Error,
};
use std::f64::consts::PI;

const HEIGHT: [[f64; 2]; 3] = [[0.0000253, 0.], [0.00549, 0.], [0.00114, 0.]];
type Pair = [D; 2];
fn pair([v, r]: [f64; 2]) -> Pair {
    [c(v), c(r)]
}
fn sum([a, b]: Pair, [x, y]: Pair) -> Pair {
    [a + x, b + y]
}
fn product([a, b]: Pair, [x, y]: Pair) -> Pair {
    [a * x, a * y + b * x]
}
fn ratio([a, b]: Pair, [x, y]: Pair) -> Pair {
    let q = a / x;
    [q, (b - q * y) / x]
}
fn fraction(x: Pair, [a, b, d]: [Pair; 3]) -> Pair {
    sum(x, ratio(a, sum(x, ratio(b, sum(x, d)))))
}
fn mapping(x: Pair, coeff: [[f64; 2]; 3]) -> Pair {
    let k = coeff.map(pair);
    ratio(fraction(pair([1., 0.]), k), fraction(x, k))
}
impl Atmosphere {
    pub(crate) fn slant(&self, s: D) -> D {
        let map = |[[a, _], [b, _], [d, _]]: [[f64; 2]; 3]| {
            // The numerator uses ordinary scalar division on this path.
            let top = 1. + a / (1. + b / (1. + d));
            c(top) / (s + c(a) / (s + c(b) / (s + c(d))))
        };
        let h = c(self.height) * (c(1.) / s - map(HEIGHT));
        c(0.001)
            * (c(self.dry_delay[0]) * (map(self.hydro) + h) + c(self.wet_delay[0]) * map(self.wet))
    }
    pub(crate) fn delay(&self, x: Pair) -> Result<Pair, Error> {
        let one = pair([1., 0.]);
        let h = product(
            pair([self.height, 0.]),
            sum(ratio(one, x), product(pair([-1., 0.]), mapping(x, HEIGHT))),
        );
        let dry = product(sum(mapping(x, self.hydro), h), pair(self.dry_delay));
        let wet = product(mapping(x, self.wet), pair(self.wet_delay));
        let [l, r] = product(sum(dry, wet), pair([0.001, 0.]));
        Ok([l.check()?, r.check()?])
    }
}

pub(crate) fn apparent(e: D, h: f64) -> D {
    let rad = c(PI / 180.);
    let d = e / rad;
    let base = c(1.728) + d * (c(0.5411) + c(0.03723) * d);
    let lin = c(0.1815) + d * (c(0.06272) + c(0.01380) * d);
    let quad = c(0.01727) + c(0.008288) * d;
    e + rad / (base + c(h) * (lin + c(h) * quad))
}
