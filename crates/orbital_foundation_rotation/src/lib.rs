#![no_std]
#![forbid(unsafe_code)]
//! Cartesian vectors and active, scalar-first Hamilton rotations.
//! The caller supplies consistent frames, units and a square root.
//! No operation implicitly normalizes or chooses a quaternion sign.

//!
//! # Type boundaries
//! ```
//! # use orbital_foundation_rotation::{Quaternion, UnitQuaternion, Vector3};
//! # let raw = Quaternion([1.,0.,0.,0.]);
//! # let wheels = [0.;4];
//! # fn take_quaternion(_: Quaternion) {}
//! take_quaternion(raw);
//! ```
//! ```compile_fail
//! # use orbital_foundation_rotation::{Quaternion, UnitQuaternion, Vector3};
//! # let raw = Quaternion([1.,0.,0.,0.]);
//! # let wheels = [0.;4];
//! # fn take_quaternion(_: Quaternion) {}
//! take_quaternion(wheels);
//! ```
//! ```
//! # use orbital_foundation_rotation::{Quaternion, UnitQuaternion, Vector3};
//! # let raw = Quaternion([1.,0.,0.,0.]);
//! # let unit = UnitQuaternion::checked(raw).unwrap();
//! # fn take_rotation(_: UnitQuaternion) {}
//! take_rotation(unit);
//! ```
//! ```compile_fail
//! # use orbital_foundation_rotation::{Quaternion, UnitQuaternion, Vector3};
//! # let raw = Quaternion([1.,0.,0.,0.]);
//! # let unit = UnitQuaternion::checked(raw).unwrap();
//! # fn take_rotation(_: UnitQuaternion) {}
//! take_rotation(raw);
//! ```
//! ```
//! # use orbital_foundation_rotation::{Quaternion, UnitQuaternion, Vector3};
//! # let raw = Quaternion([1.,0.,0.,0.]);
//! # let unit = UnitQuaternion::checked(raw).unwrap();
//! let _ = raw.0;
//! ```
//! ```compile_fail
//! # use orbital_foundation_rotation::{Quaternion, UnitQuaternion, Vector3};
//! # let raw = Quaternion([1.,0.,0.,0.]);
//! # let unit = UnitQuaternion::checked(raw).unwrap();
//! let _ = unit.0;
//! ```
//! ```
//! # use orbital_foundation_rotation::{Quaternion, UnitQuaternion, Vector3};
//! # let raw = Quaternion([1.,0.,0.,0.]);
//! # let unit = UnitQuaternion::checked(raw).unwrap();
//! # let v = Vector3::ZERO;
//! unit.rotate(v);
//! ```
//! ```compile_fail
//! # use orbital_foundation_rotation::{Quaternion, UnitQuaternion, Vector3};
//! # let raw = Quaternion([1.,0.,0.,0.]);
//! # let unit = UnitQuaternion::checked(raw).unwrap();
//! # let v = Vector3::ZERO;
//! raw.rotate(v);
//! ```
//! ```
//! # use orbital_foundation_rotation::{Quaternion, UnitQuaternion, Vector3};
//! # let mut raw = Quaternion([1.,0.,0.,0.]);
//! # let mut unit = UnitQuaternion::checked(raw).unwrap();
//! raw.0[0] = 0.;
//! ```
//! ```compile_fail
//! # use orbital_foundation_rotation::{Quaternion, UnitQuaternion, Vector3};
//! # let mut raw = Quaternion([1.,0.,0.,0.]);
//! # let mut unit = UnitQuaternion::checked(raw).unwrap();
//! unit.0[0] = 0.;
//! ```

/// Spatial angular velocity in inertial axes (rad/s).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
#[repr(transparent)]
pub struct RadPerSec(Vector3);

impl RadPerSec {
    pub const ZERO: Self = Self(Vector3::ZERO);

    pub const fn new(value: Vector3) -> Self {
        Self(value)
    }

    pub const fn vector(self) -> Vector3 {
        self.0
    }
}

/// Spatial angular acceleration in inertial axes (rad/s²).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
#[repr(transparent)]
pub struct RadPerSec2(Vector3);

impl RadPerSec2 {
    pub const ZERO: Self = Self(Vector3::ZERO);

    pub const fn new(value: Vector3) -> Self {
        Self(value)
    }

    pub const fn vector(self) -> Vector3 {
        self.0
    }
}

/// Body-to-inertial attitude and its spatial derivatives. Both derivatives
/// use inertial axes, unlike the body-axis rate of a control estimate.
/// The quaternion is raw so that control can validate recorded input in order.
///
/// Rates and accelerations require explicit units and cannot be interchanged.
/// ```
/// # use orbital_foundation_rotation::{RadPerSec, RadPerSec2, Vector3};
/// let _: RadPerSec = RadPerSec::ZERO;
/// ```
/// ```compile_fail
/// # use orbital_foundation_rotation::{RadPerSec, RadPerSec2, Vector3};
/// let _: RadPerSec = RadPerSec2::ZERO;
/// ```
/// ```
/// # use orbital_foundation_rotation::{RadPerSec, RadPerSec2, Vector3};
/// let _: RadPerSec = RadPerSec::new(Vector3::ZERO);
/// ```
/// ```compile_fail
/// # use orbital_foundation_rotation::{RadPerSec, RadPerSec2, Vector3};
/// let _: RadPerSec = Vector3::ZERO;
/// ```
/// ```
/// # use orbital_foundation_rotation::{RadPerSec, RadPerSec2, Vector3};
/// let _ = RadPerSec::ZERO.vector();
/// ```
/// ```compile_fail
/// # use orbital_foundation_rotation::{RadPerSec, RadPerSec2, Vector3};
/// let _ = RadPerSec::ZERO.0;
/// ```
/// ```
/// # use orbital_foundation_rotation::{RadPerSec, RadPerSec2, Vector3};
/// let _ = RadPerSec::new(Vector3::ZERO);
/// ```
/// ```compile_fail
/// # use orbital_foundation_rotation::{RadPerSec, RadPerSec2, Vector3};
/// let _ = RadPerSec(Vector3::ZERO);
/// ```
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Reference {
    pub attitude: Quaternion,
    pub rate_inertial_rad_s: RadPerSec,
    pub acceleration_inertial_rad_s2: RadPerSec2,
}

/// Three Cartesian components in a single frame.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
#[repr(transparent)]
pub struct Vector3(pub [f64; 3]);

impl core::ops::Add for Vector3 {
    type Output = Self;
    #[inline]
    fn add(self, rhs: Self) -> Self {
        let [x, y, z] = self.0;
        let [a, b, c] = rhs.0;
        Self([x + a, y + b, z + c])
    }
}
impl core::ops::Sub for Vector3 {
    type Output = Self;
    #[inline]
    fn sub(self, rhs: Self) -> Self {
        let [x, y, z] = self.0;
        let [a, b, c] = rhs.0;
        Self([x - a, y - b, z - c])
    }
}
impl Vector3 {
    pub const ZERO: Self = Self([0.; 3]);
    #[inline]
    pub fn scale(self, k: f64) -> Self {
        Self(self.0.map(|v| v * k))
    }
    #[inline]
    pub fn dot(self, rhs: Self) -> f64 {
        let [x, y, z] = self.0;
        let [a, b, c] = rhs.0;
        x * a + y * b + z * c
    }
    #[inline]
    pub fn cross(self, rhs: Self) -> Self {
        let [a, b, c] = self.0;
        let [x, y, z] = rhs.0;
        Self([b * z - c * y, c * x - a * z, a * y - b * x])
    }
    /// Polynomial term for a vector part u and scalar w. No unit assumption.
    /// Preserve the grouping (c w + u × c) × 2 with c = u × v. This term
    /// alone is not a rotation. Use [UnitQuaternion::rotate] for unit inputs.
    #[inline]
    pub fn rotation_term(self, w: f64, v: Self) -> Self {
        let c = self.cross(v);
        (c.scale(w) + self.cross(c)).scale(2.)
    }
}

/// Raw [w, x, y, z], including non-unit integrator stages and pure rates.
#[derive(Clone, Copy, Debug, PartialEq)]
#[repr(transparent)]
pub struct Quaternion(pub [f64; 4]);
impl Quaternion {
    /// Hamilton product. For active rotations the right factor acts first.
    #[inline]
    pub fn product(self, rhs: Self) -> Self {
        let [a, b, c, d] = self.0;
        let [w, x, y, z] = rhs.0;
        Self([
            a * w - b * x - c * y - d * z,
            a * x + b * w + c * z - d * y,
            a * y - b * z + c * w + d * x,
            a * z + b * y - c * x + d * w,
        ])
    }
    #[inline]
    pub fn conjugate(self) -> Self {
        let [w, x, y, z] = self.0;
        Self([w, -x, -y, -z])
    }
    /// For finite inputs, test the first nonzero component, skipping both signs of zero.
    #[inline]
    pub fn leading_negative(self) -> bool {
        self.0
            .into_iter()
            .find(|&v| v != 0.)
            .is_some_and(|v| v < 0.)
    }
    #[inline]
    fn squared_norm(self) -> f64 {
        self.0.iter().map(|x| x * x).sum()
    }
    /// Divide by the supplied square root of the squared norm. Return the
    /// raw quotient and divisor, preserving exceptional results for the caller.
    #[inline]
    pub fn normalize_with(self, sqrt: impl FnOnce(f64) -> f64) -> (Self, f64) {
        let n = sqrt(self.squared_norm());
        (Self(self.0.map(|x| x / n)), n)
    }
}

/// Finite rotation with absolute squared norm defect at most 2 × 10⁻¹².
#[derive(Clone, Copy, Debug, PartialEq)]
#[repr(transparent)]
pub struct UnitQuaternion(Quaternion);
impl UnitQuaternion {
    /// Preserve the input bits. NaN, infinity and overflow fail the comparison.
    #[inline(always)]
    pub fn checked(q: Quaternion) -> Option<Self> {
        ((q.squared_norm() - 1.).abs() <= 2e-12).then_some(Self(q))
    }
    #[inline]
    pub fn quaternion(self) -> Quaternion {
        self.0
    }
    #[inline]
    pub fn conjugate(self) -> Self {
        Self(self.0.conjugate())
    }
    /// Apply the active rotation, adding the correction only after doubling it.
    #[inline]
    pub fn rotate(self, v: Vector3) -> Vector3 {
        let Quaternion([w, x, y, z]) = self.0;
        v + Vector3([x, y, z]).rotation_term(w, v)
    }
}
