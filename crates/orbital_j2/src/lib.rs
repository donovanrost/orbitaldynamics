//! Earth J2 coast shared by trajectory preparation, illumination and path checks.
//! Match Numerical.Gravity and Numerical.RK4 operation order, including libm pow.
type V = [f64; 3];

fn add(a: V, b: V, h: f64) -> V {
    std::array::from_fn(|i| a[i] + b[i] * h)
}

fn acceleration(r: V, mu: f64, zonal: f64) -> V {
    let [x, y, z] = r;
    let d = (x * x + y * y + z * z).sqrt();
    let pm = -mu / d.powf(std::hint::black_box(3.0));
    let k = zonal / d.powf(std::hint::black_box(5.0));
    let q = 5.0 * (z * z / (d * d));
    std::array::from_fn(|i| r[i] * pm + k * r[i] * (q - if i == 2 { 3.0 } else { 1.0 }))
}

fn finish(x: V, a: V, b: V, c: V, d: V, h: f64) -> V {
    std::array::from_fn(|i| x[i] + (a[i] + b[i] * 2.0 + c[i] * 2.0 + d[i]) * (h / 6.0))
}

#[inline]
fn step<const VELOCITY: bool>(r: V, v: V, h: f64, mu: f64, zonal: f64) -> (V, V) {
    let half = h / 2.0;
    let a1 = acceleration(r, mu, zonal);
    let v2 = add(v, a1, half);
    let a2 = acceleration(add(r, v, half), mu, zonal);
    let v3 = add(v, a2, half);
    let a3 = acceleration(add(r, v2, half), mu, zonal);
    let v4 = add(v, a3, h);
    let p = finish(r, v, v2, v3, v4, h);
    if VELOCITY {
        let a4 = acceleration(add(r, v3, h), mu, zonal);
        (p, finish(v, a1, a2, a3, a4, h))
    } else {
        (p, v)
    }
}

pub fn position(r: V, v: V, h: f64, mu: f64, zonal: f64) -> V {
    if h <= 1e-12 {
        r
    } else {
        step::<false>(r, v, h, mu, zonal).0
    }
}

pub struct State {
    pub t: f64,
    pub r: V,
    pub v: V,
}

impl State {
    pub fn advance(&mut self, mut remaining: f64, max_step: f64, mu: f64, zonal: f64) -> bool {
        while remaining > 1e-12 {
            let h = remaining.min(max_step);
            if remaining - h >= remaining {
                return false;
            }
            (self.r, self.v) = step::<true>(self.r, self.v, h, mu, zonal);
            self.t += h;
            remaining -= h;
        }
        self.t.is_finite() && self.r.into_iter().chain(self.v).all(f64::is_finite)
    }
}

#[test]
fn local_positions_match_full_steps() {
    let mut s = State {
        t: 0.25,
        r: [6700., 120., 250.],
        v: [-0.3, 6., 4.],
    };
    for i in 0..4096 {
        let h = (i % 31) as f64 + 0.25;
        let p = position(s.r, s.v, h, 398600.4418, 2.633e10);
        assert!(s.advance(h, h, 398600.4418, 2.633e10));
        assert_eq!(p.map(f64::to_bits), s.r.map(f64::to_bits));
    }
}
