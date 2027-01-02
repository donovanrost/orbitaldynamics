#![forbid(unsafe_code)]
//! Newtonian acceleration and local position derivatives on the host.
//!
//! Supply a position **from the attracting centre** and a displacement in
//! the same axes. The caller owns origin, axes, epoch and SI input provenance.
//! Results retain the canonical inputs. These are fixed-parameter derivatives
//! at one point, with no integration, events or frame changes.
//!
//! ```
//! use grabitate::PointMass;
//! use neurri::{Position, Displacement};
//! let earth = PointMass::from_km3_per_s2(398_600.441_8)?;
//! let r = Position::from_km([6000., 3000., 2000.]).unwrap();
//! let a = earth.acceleration(r)?;
//! let j = earth.position_jacobian(r)?;
//! let d = Displacement::from_m([1., -2., 0.5]).unwrap();
//! let along = earth.directional(r, d)?;
//! assert_eq!(a, j.acceleration());
//! assert_eq!(a, along.acceleration());
//! # Ok::<(), Box<dyn std::error::Error>>(())
//! ```
//!
//! ```compile_fail
//! # let earth = grabitate::PointMass::from_km3_per_s2(1.).unwrap();
//! earth.acceleration(neurri::Displacement::from_km([1.; 3]).unwrap());
//! ```
//! ```compile_fail
//! # let earth = grabitate::PointMass::from_km3_per_s2(1.).unwrap();
//! earth.acceleration([1.; 3]);
//! ```
//!
//! # Binary64 domain
//! The origin is singular. With q = r·r, ρ = √q, c = qρ, k = μ/c,
//! q, c and k must be normal. This limits ρ to roughly 2.81e−103 through
//! 5.64e102 km, further restricted by μ. The acceleration is −kr, including
//! sign reversal of zero components. All returned components must be finite.
//! Tiny or cancelling components can round to subnormals or zero. Assess
//! absolute error relative to the vector or matrix scale.
//!
//! Specialist operations check additional intermediate scales before
//! returning a result. These conservative limits can reject representable
//! answers. No per-component relative accuracy or interval bound is implied.

mod arithmetic;
use Quantity::{DirectionalFirst, DirectionalSecond};
use arithmetic::{Dual, Jet, Scalar};
use core::{array::from_fn, fmt};
use neurri::{Displacement, Position};

/// A positive, normal gravitational parameter in km³/s².
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PointMass(f64);

/// The canonical parameter is nonpositive, subnormal or nonfinite.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct InvalidParameter;

impl fmt::Display for InvalidParameter {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("expected positive normal gravitational parameter in km³/s²")
    }
}
impl core::error::Error for InvalidParameter {}

/// Operation whose numerical domain was exceeded.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Quantity {
    Acceleration,
    Jacobian,
    DirectionalFirst,
    DirectionalSecond,
}

/// Evaluation failure. No partial result or substitute derivative is returned.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    /// All three position coordinates are zero.
    Origin,
    /// A required scale or output is outside the supported range.
    Range(Quantity),
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Origin => f.write_str("point mass is singular at the origin"),
            Self::Range(q) => {
                let name = match q {
                    Quantity::Acceleration => "acceleration",
                    Quantity::Jacobian => "position Jacobian",
                    DirectionalFirst => "first directional derivative",
                    DirectionalSecond => "second directional derivative",
                };
                write!(f, "{name} outside binary64 evaluation range")
            }
        }
    }
}
impl core::error::Error for Error {}

/// Acceleration bound to its model and position.
/// ```compile_fail
/// # fn change(mut a: grabitate::Acceleration) {
/// a.value = [0.; 3];
/// # }
/// ```
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Acceleration {
    model: PointMass,
    position: Position,
    value: [f64; 3],
}
impl Acceleration {
    /// Attracting mass parameter used for this evaluation.
    pub fn model(&self) -> PointMass {
        self.model
    }
    /// Position relative to the attracting centre.
    pub fn position(&self) -> Position {
        self.position
    }
    /// Components in the input axes.
    pub fn km_per_s2(&self) -> [f64; 3] {
        self.value
    }
}

/// Spatial derivative at the evaluated position.
/// ```compile_fail
/// # fn change(mut j: grabitate::Jacobian) {
/// j.rows = [[0.; 3]; 3];
/// # }
/// ```
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Jacobian {
    acceleration: Acceleration,
    rows: [[f64; 3]; 3],
}
impl Jacobian {
    /// Value and its canonical inputs.
    pub fn acceleration(&self) -> Acceleration {
        self.acceleration
    }
    /// ∂aᵢ/∂rⱼ in s⁻², acceleration rows and position columns.
    pub fn per_s2(&self) -> [[f64; 3]; 3] {
        self.rows
    }
}

/// Derivatives along a straight line parameterized by dimensionless u.
/// ```compile_fail
/// # fn change(mut d: grabitate::Directional) {
/// d.second = [0.; 3];
/// # }
/// ```
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Directional {
    acceleration: Acceleration,
    direction: Displacement,
    first: [f64; 3],
    second: [f64; 3],
}
impl Directional {
    /// Value and its canonical inputs.
    pub fn acceleration(&self) -> Acceleration {
        self.acceleration
    }
    /// Displacement per unit u.
    pub fn direction(&self) -> Displacement {
        self.direction
    }
    /// Jd at u = 0.
    pub fn first_km_per_s2(&self) -> [f64; 3] {
        self.first
    }
    /// d²a(r + ud)/du² at u = 0.
    pub fn second_km_per_s2(&self) -> [f64; 3] {
        self.second
    }
}

struct Evaluation<S> {
    acceleration: Acceleration,
    components: [S; 3],
    radius: f64,
    cube: f64,
    k: f64,
}

impl PointMass {
    /// Check μ in km³/s². Retains its exact bits.
    pub fn from_km3_per_s2(mu: f64) -> Result<Self, InvalidParameter> {
        if mu > 0. && mu.is_normal() {
            Ok(Self(mu))
        } else {
            Err(InvalidParameter)
        }
    }
    /// Convert m³/s² by one rounded division by 10⁹ before validation.
    pub fn from_m3_per_s2(mu: f64) -> Result<Self, InvalidParameter> {
        Self::from_km3_per_s2(mu / 1e9)
    }
    /// Canonical gravitational parameter.
    pub fn km3_per_s2(self) -> f64 {
        self.0
    }

    // Same operation order for the value and both forward evaluations.
    #[inline]
    fn law<S: Scalar>(self, position: Position, r: [S; 3]) -> Result<Evaluation<S>, Error> {
        let [x, y, z] = r;
        let q = x.mul(x).add(y.mul(y)).add(z.mul(z));
        if !q.value().is_normal() {
            return Err(if position.km() == [0.; 3] {
                Error::Origin
            } else {
                Error::Range(Quantity::Acceleration)
            });
        }
        let radius = q.root();
        let cube = q.mul(radius);
        let factor = cube.ratio(-self.0);
        let components = r.map(|v| factor.mul(v));
        let value = components.map(Scalar::value);
        if !cube.value().is_normal()
            || !factor.value().is_normal()
            || !value.into_iter().all(f64::is_finite)
        {
            return Err(Error::Range(Quantity::Acceleration));
        }
        Ok(Evaluation {
            acceleration: Acceleration {
                model: self,
                position,
                value,
            },
            components,
            radius: radius.value(),
            cube: cube.value(),
            k: -factor.value(),
        })
    }

    /// Evaluate the inverse-square law in the supplied axes.
    #[inline]
    pub fn acceleration(self, position: Position) -> Result<Acceleration, Error> {
        Ok(self.law(position, position.km())?.acceleration)
    }

    /// Compute all three columns together. Requires finite 3k and normal k/ρ.
    pub fn position_jacobian(self, position: Position) -> Result<Jacobian, Error> {
        let r = position.km();
        let e = self.law(
            position,
            from_fn(|i| Dual(r[i], from_fn(|j| f64::from(i == j)))),
        )?;
        let rows = e.components.map(|v| v.1);
        if !(3. * e.k).is_finite()
            || !(e.k / e.radius).is_normal()
            || !rows.iter().flatten().all(|x| x.is_finite())
        {
            return Err(Error::Range(Quantity::Jacobian));
        }
        Ok(Jacobian {
            acceleration: e.acceleration,
            rows,
        })
    }

    /// Differentiate a(r + ud) twice at zero. A zero direction gives exact zeros.
    /// Otherwise, with D = |d| and t = D/ρ, the first derivative requires
    /// normal D², 3kD, kt and ct. The second additionally requires normal
    /// t², 15kDt, kt², ct² and ρt². These checks protect intermediate lanes
    /// even when multiplying by r would bring the final scale back into range.
    pub fn directional(
        self,
        position: Position,
        direction: Displacement,
    ) -> Result<Directional, Error> {
        let r = position.km();
        let d = direction.km();
        if d == [0.; 3] {
            return Ok(Directional {
                acceleration: self.acceleration(position)?,
                direction,
                first: [0.; 3],
                second: [0.; 3],
            });
        }
        let e = self.law(position, from_fn(|i| Jet(r[i], d[i], 0.)))?;
        let first = e.components.map(|v| v.1);
        let second = e.components.map(|v| v.2);
        let d2 = d[0] * d[0] + d[1] * d[1] + d[2] * d[2];
        let length = d2.sqrt();
        let t = length / e.radius;
        let scale = e.k * length;
        if ![d2, 3. * scale, e.k * t, e.cube * t]
            .into_iter()
            .all(f64::is_normal)
            || !first.into_iter().all(f64::is_finite)
        {
            return Err(Error::Range(DirectionalFirst));
        }
        let t2 = t * t;
        if ![t2, 15. * (scale * t), e.k * t2, e.cube * t2, e.radius * t2]
            .into_iter()
            .all(f64::is_normal)
            || !second.into_iter().all(f64::is_finite)
        {
            return Err(Error::Range(DirectionalSecond));
        }
        Ok(Directional {
            acceleration: e.acceleration,
            direction,
            first,
            second,
        })
    }
}
