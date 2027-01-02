use crate::{ForceError, QuantityError, SolverError, TimeError};
use std::{error::Error as Cause, fmt};

/// Admission, integration or endpoint conversion failed.
#[derive(Debug, Clone, PartialEq)]
pub enum Error {
    Backward,
    Time(TimeError),
    Force(ForceError),
    Solver(SolverError),
    Position(QuantityError),
    Velocity(QuantityError),
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Backward => f.write_str("stop precedes the initial epoch"),
            Self::Time(_) => f.write_str("invalid elapsed time"),
            Self::Force(_) => f.write_str("initial force undefined"),
            Self::Solver(_) => f.write_str("propagation failed"),
            Self::Position(e) => write!(f, "invalid terminal position: {e:?}"),
            Self::Velocity(e) => write!(f, "invalid terminal velocity: {e:?}"),
        }
    }
}

impl Cause for Error {
    fn source(&self) -> Option<&(dyn Cause + 'static)> {
        match self {
            Self::Time(e) => Some(e),
            Self::Force(e) => Some(e),
            Self::Solver(e) => Some(e),
            Self::Backward | Self::Position(_) | Self::Velocity(_) => None,
        }
    }
}

/// The point-mass adapter rejected a trial stage.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StageError {
    Position(QuantityError),
    Gravity(ForceError),
}

impl fmt::Display for StageError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Position(e) => write!(f, "invalid stage position: {e:?}"),
            Self::Gravity(_) => f.write_str("gravity rejected the stage"),
        }
    }
}

impl Cause for StageError {
    fn source(&self) -> Option<&(dyn Cause + 'static)> {
        match self {
            Self::Gravity(e) => Some(e),
            Self::Position(_) => None,
        }
    }
}

/// First difference between a result and an expected request.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mismatch {
    Run,
    Model,
    Epoch,
    Context,
    State,
    Stop,
}

impl fmt::Display for Mismatch {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "propagation request mismatch: {self:?}")
    }
}

impl Cause for Mismatch {}

/// The direction has a different stamp or the local derivative is unavailable.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DirectionalError {
    Epoch,
    Context,
    Force(ForceError),
}

impl fmt::Display for DirectionalError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Epoch => f.write_str("direction epoch differs from the endpoint"),
            Self::Context => f.write_str("direction context differs from the endpoint"),
            Self::Force(_) => f.write_str("local derivative unavailable"),
        }
    }
}

impl Cause for DirectionalError {
    fn source(&self) -> Option<&(dyn Cause + 'static)> {
        match self {
            Self::Force(e) => Some(e),
            Self::Epoch | Self::Context => None,
        }
    }
}
