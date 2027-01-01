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

/// Prepared signed coefficient 1.5 J₂ μ R². Checked on use by gravity or Coast.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Zonal {
    pub km5_s2: f64,
}

/// Stage parameters. `None` selects the point mass expression. A zero
/// coefficient still selects the combined expression.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Gravity {
    pub mu_km3_s2: f64,
    pub zonal: Option<Zonal>,
}

/// Physical inputs for a forward J2 coast. J₂ is dimensionless.
#[derive(Clone, Copy, Debug)]
pub struct J2 {
    pub mu_km3_s2: f64,
    pub equatorial_radius_km: f64,
    pub j2: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ParameterError {
    Mu,
    Radius,
    Coefficient,
    NumericalRange,
}

impl core::fmt::Display for ParameterError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Mu => f.write_str("invalid gravitational parameter"),
            Self::Radius => f.write_str("invalid reference radius"),
            Self::Coefficient => f.write_str("invalid zonal coefficient"),
            Self::NumericalRange => f.write_str("gravity parameters out of range"),
        }
    }
}

impl core::error::Error for ParameterError {}

impl J2 {
    pub fn prepare(self) -> Result<Coast, ParameterError> {
        let Self {
            mu_km3_s2: mu,
            equatorial_radius_km: radius,
            j2,
        } = self;
        if !valid_mu(mu) {
            return Err(ParameterError::Mu);
        }
        if !radius.is_finite() || radius <= 0. {
            return Err(ParameterError::Radius);
        }
        if !j2.is_finite() {
            return Err(ParameterError::Coefficient);
        }
        // Match Numerical.Gravity.zonal_j2, including association.
        let km5_s2 = 1.5 * j2 * mu * radius * radius;
        if !km5_s2.is_finite() {
            return Err(ParameterError::NumericalRange);
        }
        Ok(Coast {
            mu,
            zonal: Zonal { km5_s2 },
        })
    }
}

fn valid_mu(mu: f64) -> bool {
    mu.is_finite() && mu > 0.
}

/// Validated RK4 parameters. The zonal term is always evaluated.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Coast {
    mu: f64,
    zonal: Zonal,
}
impl Coast {
    /// Use a coefficient already formed by the caller, including its rounding.
    pub fn from_prepared(mu_km3_s2: f64, zonal: Zonal) -> Result<Self, ParameterError> {
        if !valid_mu(mu_km3_s2) {
            return Err(ParameterError::Mu);
        }
        if !zonal.km5_s2.is_finite() {
            return Err(ParameterError::Coefficient);
        }
        Ok(Self {
            mu: mu_km3_s2,
            zonal,
        })
    }
    pub fn gravity(self) -> Gravity {
        Gravity {
            mu_km3_s2: self.mu,
            zonal: Some(self.zonal),
        }
    }
}

/// Central gravity failures at a single Cartesian stage.
#[derive(Debug, PartialEq, Eq, Clone, Copy)]
pub enum GravityError {
    ZeroRadius,
    InvalidParameter,
    NumericalRange,
}

impl core::fmt::Display for GravityError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::ZeroRadius => f.write_str("zero gravity radius"),
            Self::InvalidParameter => f.write_str("invalid gravity parameter"),
            Self::NumericalRange => f.write_str("gravity arithmetic out of range"),
        }
    }
}

impl core::error::Error for GravityError {}

/// Acceleration in km/s². Supply position in km, μ in km³/s² and optionally
/// 1.5 J₂ μ R² in km⁵/s². Omit the zonal term for pure point mass.
pub fn gravity(r: V, model: Gravity) -> Result<V, GravityError> {
    let Gravity {
        mu_km3_s2: mu,
        zonal,
    } = model;
    let d = radius(r);
    if d == 0. {
        return Err(GravityError::ZeroRadius);
    }
    if !valid_mu(mu) || zonal.is_some_and(|z| !z.km5_s2.is_finite()) {
        return Err(GravityError::InvalidParameter);
    }
    let cube = central_cube(d);
    if !cube.is_finite() {
        return Err(GravityError::NumericalRange);
    }
    let pm = -mu / cube;
    let a = if let Some(scale) = zonal {
        let power = zonal_power(d);
        if !power.is_finite() {
            return Err(GravityError::NumericalRange);
        }
        combine(r, d, pm, scale.km5_s2 / power)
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
    let gravity = |r, mu, z: Option<f64>| {
        crate::gravity(
            r,
            Gravity {
                mu_km3_s2: mu,
                zonal: z.map(|km5_s2| Zonal { km5_s2 }),
            },
        )
    };
    assert_eq!(gravity([0.; 3], -1., None), Err(GravityError::ZeroRadius));
    assert_eq!(gravity(r, -1., None), Err(GravityError::InvalidParameter));
    assert_eq!(
        gravity(r, mu, Some(f64::NAN)),
        Err(GravityError::InvalidParameter)
    );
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
/// Supply km, km/s and finite nonnegative seconds. Check the output range.
pub fn position(r: V, v: V, h_s: f64, model: Coast) -> V {
    coast::<false>(r, v, h_s, model.mu, model.zonal.km5_s2).0
}

/// Position (km) and velocity (km/s) after one forward RK4 step.
/// As in [position], h ≤ 10⁻¹² seconds leaves the input unchanged.
/// Callers supply a finite nonnegative interval and check the output range.
pub fn state(r: V, v: V, h_s: f64, model: Coast) -> (V, V) {
    coast::<true>(r, v, h_s, model.mu, model.zonal.km5_s2)
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct State {
    pub time_s: f64,
    pub position_km: V,
    pub velocity_km_s: V,
}

#[derive(Clone, Copy, Debug)]
pub struct Controls {
    pub remaining_s: f64,
    pub max_step_s: f64,
    pub max_steps: usize,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Progress {
    pub steps: usize,
    pub completed_s: f64,
    /// Use this exact remainder to resume, independent of epoch rounding.
    pub remaining_s: f64,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum CoastError {
    InvalidControl,
    InvalidState,
    NoProgress(Progress),
    StepLimit(Progress),
    NumericalRange(Progress),
}

impl core::fmt::Display for CoastError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidControl => f.write_str("invalid coast controls"),
            Self::InvalidState => f.write_str("invalid coast state"),
            Self::NoProgress(p) => write!(
                f,
                "coast made no progress after {} steps ({} s remaining)",
                p.steps, p.remaining_s
            ),
            Self::StepLimit(p) => write!(
                f,
                "coast step limit reached after {} steps ({} s remaining)",
                p.steps, p.remaining_s
            ),
            Self::NumericalRange(p) => write!(
                f,
                "coast arithmetic out of range after {} steps ({} s remaining)",
                p.steps, p.remaining_s
            ),
        }
    }
}

impl core::error::Error for CoastError {}

impl State {
    /// Commit only complete, finite RK4 steps. A remainder at most 1 ps
    /// is left untouched. On exhaustion the caller can replenish the budget.
    pub fn advance(&mut self, model: &Coast, controls: Controls) -> Result<Progress, CoastError> {
        let Controls {
            mut remaining_s,
            max_step_s,
            max_steps,
        } = controls;
        if !remaining_s.is_finite()
            || remaining_s < 0.
            || !max_step_s.is_finite()
            || max_step_s < 0.
            || (remaining_s > 1e-12 && max_step_s == 0.)
        {
            return Err(CoastError::InvalidControl);
        }
        if !self.finite() {
            return Err(CoastError::InvalidState);
        }
        let progress = |steps, remaining_s| Progress {
            steps,
            remaining_s,
            completed_s: controls.remaining_s - remaining_s,
        };
        let mut steps = 0;
        while remaining_s > 1e-12 {
            if steps == max_steps {
                return Err(CoastError::StepLimit(progress(steps, remaining_s)));
            }
            let h = remaining_s.min(max_step_s);
            let rest = remaining_s - h;
            if rest >= remaining_s {
                return Err(CoastError::NoProgress(progress(steps, remaining_s)));
            }
            let (position_km, velocity_km_s) = step::<true>(
                self.position_km,
                self.velocity_km_s,
                h,
                model.mu,
                model.zonal.km5_s2,
            );
            let next = Self {
                time_s: self.time_s + h,
                position_km,
                velocity_km_s,
            };
            if !next.finite() {
                return Err(CoastError::NumericalRange(progress(steps, remaining_s)));
            }
            *self = next;
            steps += 1;
            remaining_s = rest;
        }
        Ok(progress(steps, remaining_s))
    }
    fn finite(&self) -> bool {
        self.time_s.is_finite()
            && self
                .position_km
                .into_iter()
                .chain(self.velocity_km_s)
                .all(f64::is_finite)
    }
}

#[test]
fn local_positions_match_full_steps() {
    let model = Coast::from_prepared(398600.4418, Zonal { km5_s2: 2.633e10 }).unwrap();
    let mut s = State {
        time_s: 0.25,
        position_km: [6700., 120., 250.],
        velocity_km_s: [-0.3, 6., 4.],
    };
    for i in 0..4096 {
        let h = (i % 31) as f64 + 0.25;
        let p = position(s.position_km, s.velocity_km_s, h, model);
        let (r, v) = state(s.position_km, s.velocity_km_s, h, model);
        s.advance(
            &model,
            Controls {
                remaining_s: h,
                max_step_s: h,
                max_steps: 1,
            },
        )
        .unwrap();
        assert_eq!(p.map(f64::to_bits), r.map(f64::to_bits));
        assert_eq!(v.map(f64::to_bits), s.velocity_km_s.map(f64::to_bits));
        assert_eq!(p.map(f64::to_bits), s.position_km.map(f64::to_bits));
    }
}

#[test]
fn equal_duration_and_limit_is_one_full_step_or_identity() {
    let r = [6700., 120., 250.];
    let v = [-0.3, 6., 4.];
    for h in [0., 1e-12, 1e-12_f64.next_up(), 30., 60.] {
        let model = Coast::from_prepared(398600.4418, Zonal { km5_s2: 2.633e10 }).unwrap();
        let mut s = State {
            time_s: 0.,
            position_km: r,
            velocity_km_s: v,
        };

        s.advance(
            &model,
            Controls {
                remaining_s: h,
                max_step_s: h,
                max_steps: 1,
            },
        )
        .unwrap();
        let (p, w) = state(r, v, h, model);
        assert_eq!(
            p.map(f64::to_bits),
            position(r, v, h, model).map(f64::to_bits)
        );
        assert_eq!(p.map(f64::to_bits), s.position_km.map(f64::to_bits));
        assert_eq!(w.map(f64::to_bits), s.velocity_km_s.map(f64::to_bits));
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<ParameterError>();
    check::<GravityError>();
    check::<CoastError>();
};
