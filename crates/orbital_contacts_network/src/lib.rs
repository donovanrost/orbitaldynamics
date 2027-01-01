//! Terminal assignment and directed service on a common seconds axis.
//! Index nodes and links in ascending identifier order for deterministic ties.
//! Each link consumes one slot from each of its two independently indexed pools.
#![forbid(unsafe_code)]

mod assignment;
mod delivery;
mod plan;
mod routing;
mod segment;
pub use assignment::*;
pub use delivery::*;
pub use plan::*;
pub use routing::*;
pub use segment::*;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Error {
    InvalidGrid,
    InvalidSegment,
    InvalidLink,
    InvalidPolicy,
    InvalidSupply,
    InvalidQuery,
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(match self {
            Self::InvalidGrid => "invalid or insufficient geometry samples",
            Self::InvalidSegment => "invalid directed service interval",
            Self::InvalidLink => "invalid endpoints, weight or support",
            Self::InvalidPolicy => "invalid assignment delay or switch cost",
            Self::InvalidSupply => "supply does not match pending requests",
            Self::InvalidQuery => "invalid plan query",
        })
    }
}
impl std::error::Error for Error {}
use std::cmp::Ordering;

#[derive(Clone, Copy, PartialEq, Default)]
struct Key(f64);
impl Eq for Key {}
impl PartialOrd for Key {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for Key {
    fn cmp(&self, other: &Self) -> Ordering {
        self.0.partial_cmp(&other.0).expect("finite key")
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};
