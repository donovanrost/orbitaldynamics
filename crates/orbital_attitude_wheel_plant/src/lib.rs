//! Four-wheel rigid-body simulator for bounded host experiments.
//!
//! Wheel momenta are ordered scalars, distinct from the attitude.
//! ```
//! # use orbital_foundation_rotation::{Quaternion, UnitQuaternion, Vector3};
//! # let raw = Quaternion([1.,0.,0.,0.]);
//! # use orbital_attitude_wheel_plant::Plant;
//! # let wheels = [0.;4];
//! # let p = Plant { q: raw, rate: Vector3::ZERO, h: wheels };
//! let _ = Plant { q: raw, ..p };
//! ```
//! ```compile_fail
//! # use orbital_foundation_rotation::{Quaternion, UnitQuaternion, Vector3};
//! # let raw = Quaternion([1.,0.,0.,0.]);
//! # use orbital_attitude_wheel_plant::Plant;
//! # let wheels = [0.;4];
//! # let p = Plant { q: raw, rate: Vector3::ZERO, h: wheels };
//! let _ = Plant { q: wheels, ..p };
//! ```
#![no_std]
#![forbid(unsafe_code)]
mod plant;
pub use plant::*;
