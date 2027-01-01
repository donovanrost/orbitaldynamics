//! Deterministic search candidates without evaluation or ranking policy.
#![forbid(unsafe_code)]

pub mod grid;
pub mod neighborhood;

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<grid::Error>();
    check::<neighborhood::Error>();
};
