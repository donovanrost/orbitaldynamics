//! Earth J2 coast shared by trajectory preparation, illumination and path checks.
//! Match Numerical.Gravity and Numerical.RK4 operation order, including libm pow.
type V = [f64; 3];

fn add(a: V, b: V, h: f64) -> V {
    std::array::from_fn(|i| a[i] + b[i] * h)
}

fn radius([x, y, z]: V) -> f64 {
    (x * x + y * y + z * z).sqrt()
}

fn central_cube(d: f64) -> f64 {
    d.powf(std::hint::black_box(3.0))
}
fn zonal_power(d: f64) -> f64 {
    d.powf(std::hint::black_box(5.0))
}

fn combine(r: V, d: f64, pm: f64, k: f64) -> V {
    let q = 5.0 * (r[2] * r[2] / (d * d));
    std::array::from_fn(|i| r[i] * pm + k * r[i] * (q - if i == 2 { 3.0 } else { 1.0 }))
}

fn acceleration(r: V, mu: f64, zonal: f64) -> V {
    let d = radius(r);
    combine(r, d, -mu / central_cube(d), zonal / zonal_power(d))
}

/// Central gravity failures at a single Cartesian stage.
#[derive(Debug, PartialEq, Eq, Clone, Copy)]
pub enum GravityError {
    ZeroRadius,
    NumericalRange,
}

/// Acceleration in km/s². Supply position in km, μ in km³/s² and optionally
/// 1.5 J₂ μ R² in km⁵/s². Omit the zonal term for pure point mass.
pub fn gravity(r: V, mu: f64, zonal: Option<f64>) -> Result<V, GravityError> {
    let d = radius(r);
    if d == 0. {
        return Err(GravityError::ZeroRadius);
    }
    let cube = central_cube(d);
    if !(mu > 0. && cube.is_finite()) {
        return Err(GravityError::NumericalRange);
    }
    let pm = -mu / cube;
    let a = if let Some(scale) = zonal {
        let power = zonal_power(d);
        if !power.is_finite() {
            return Err(GravityError::NumericalRange);
        }
        combine(r, d, pm, scale / power)
    } else {
        r.map(|x| x * pm)
    };
    if a.into_iter().all(f64::is_finite) {
        Ok(a)
    } else {
        Err(GravityError::NumericalRange)
    }
}

#[test]
fn checked_gravity() {
    let r = [7000., -0., 35.];
    let mu = 398600.4418;
    let j = 2.633e10;
    assert_eq!(gravity(r, mu, Some(j)), Ok(acceleration(r, mu, j)));
    assert_eq!(
        gravity(r, mu, None).unwrap()[1].to_bits(),
        0.0_f64.to_bits()
    );
    assert_eq!(
        gravity([1e-200; 3], mu, None),
        Err(GravityError::ZeroRadius)
    );
    for (r, z) in [(1e120, None), (1e70, Some(j)), (1e-120, None)] {
        assert_eq!(gravity([r; 3], mu, z), Err(GravityError::NumericalRange));
    }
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
