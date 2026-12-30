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

#[inline]
fn coast<const VELOCITY: bool>(r: V, v: V, h: f64, mu: f64, zonal: f64) -> (V, V) {
    if h <= 1e-12 {
        (r, v)
    } else {
        step::<VELOCITY>(r, v, h, mu, zonal)
    }
}

/// Position after one forward RK4 step, omitting the fourth acceleration.
pub fn position(r: V, v: V, h: f64, mu: f64, zonal: f64) -> V {
    coast::<false>(r, v, h, mu, zonal).0
}

/// Position (km) and velocity (km/s) after one forward RK4 step.
/// As in [position], h ≤ 10⁻¹² seconds leaves the input unchanged.
/// Callers supply a finite nonnegative interval and check the output range.
pub fn state(r: V, v: V, h: f64, mu: f64, zonal: f64) -> (V, V) {
    coast::<true>(r, v, h, mu, zonal)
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
        let (r, v) = state(s.r, s.v, h, 398600.4418, 2.633e10);
        assert!(s.advance(h, h, 398600.4418, 2.633e10));
        assert_eq!(p.map(f64::to_bits), r.map(f64::to_bits));
        assert_eq!(v.map(f64::to_bits), s.v.map(f64::to_bits));
        assert_eq!(p.map(f64::to_bits), s.r.map(f64::to_bits));
    }
}

#[test]
fn equal_duration_and_limit_is_one_full_step_or_identity() {
    let r = [6700., 120., 250.];
    let v = [-0.3, 6., 4.];
    for h in [0., 1e-12, 1e-12_f64.next_up(), 30., 60.] {
        let mut s = State { t: 0., r, v };
        let (mu, j) = (398600.4418, 2.633e10);
        assert!(s.advance(h, h, mu, j));
        let (p, w) = state(r, v, h, mu, j);
        assert_eq!(
            p.map(f64::to_bits),
            position(r, v, h, mu, j).map(f64::to_bits)
        );
        assert_eq!(p.map(f64::to_bits), s.r.map(f64::to_bits));
        assert_eq!(w.map(f64::to_bits), s.v.map(f64::to_bits));
    }
}
