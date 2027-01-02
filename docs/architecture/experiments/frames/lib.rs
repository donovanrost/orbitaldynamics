//! Isolated frame study. All inputs use a common resolved clock and right-handed axes.
#![no_std]
#![forbid(unsafe_code)]

pub use orbital_foundation_rotation::Vector3 as V;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Stamp {
    pub tai_fs: i128,
    pub context: u64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Frame<O, A>(pub O, pub A);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    Origin,
    Axes,
    Epoch,
    Context,
    NonFinite,
    Rotation,
}

impl Stamp {
    fn matches(self, other: Self) -> Result<(), Error> {
        if self.tai_fs != other.tai_fs {
            Err(Error::Epoch)
        } else if self.context != other.context {
            Err(Error::Context)
        } else {
            Ok(())
        }
    }
}

pub trait Key: Copy {
    fn matches(self, other: Self) -> Result<(), Error>;
}
impl<O: Copy + Eq, A: Copy + Eq> Key for Frame<O, A> {
    fn matches(self, other: Self) -> Result<(), Error> {
        if self.0 != other.0 {
            Err(Error::Origin)
        } else if self.1 != other.1 {
            Err(Error::Axes)
        } else {
            Ok(())
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PointKm(pub V);
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct DisplacementKm(pub V);
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct FreeVector(pub V);
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct VelocityKmPerS(pub V);
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TargetRateRadS(pub V);
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct State(pub PointKm, pub VelocityKmPerS);
impl State {
    pub fn position_km(self) -> V {
        let PointKm(p) = self.0;
        p
    }
    pub fn velocity_km_s(self) -> V {
        let VelocityKmPerS(v) = self.1;
        v
    }
}

#[derive(Clone, Copy, Debug)]
pub struct At<F, T> {
    pub frame: F,
    pub stamp: Stamp,
    pub value: T,
}

#[derive(Clone, Copy, Debug)]
pub struct Path<S, D> {
    pub from: S,
    pub to: D,
    pub stamp: Stamp,
}

#[derive(Clone, Copy, Debug)]
pub struct Motion {
    // Source origin's position and coordinate derivative expressed in target axes.
    pub origin: State,
    pub rows: [V; 3],
    pub rate: TargetRateRadS,
}

fn finite(v: V) -> Result<V, Error> {
    if v.0.iter().all(|x| x.is_finite()) {
        Ok(v)
    } else {
        Err(Error::NonFinite)
    }
}

pub fn transpose(rows: [V; 3]) -> [V; 3] {
    core::array::from_fn(|i| V(rows.map(|row| row.0[i])))
}

impl Motion {
    fn check(self) -> Result<(), Error> {
        finite(self.origin.position_km())?;
        finite(self.origin.velocity_km_s())?;
        finite(self.rate.0)?;
        let [a, b, c] = self.rows;
        for row in self.rows {
            finite(row)?;
            if (row.dot(row) - 1.).abs() > 1e-11 {
                return Err(Error::Rotation);
            }
        }
        if [a.dot(b), b.dot(c), c.dot(a), a.cross(b).dot(c) - 1.]
            .iter()
            .any(|x| x.abs() > 1e-11)
        {
            return Err(Error::Rotation);
        }
        Ok(())
    }

    fn rotate(self, v: V) -> V {
        V(self.rows.map(|row| row.dot(v)))
    }

    fn state(self, State(PointKm(r), VelocityKmPerS(v)): State) -> Result<State, Error> {
        let p = self.rotate(r);
        let u = self.rotate(v) - self.rate.0.cross(p);
        Ok(State(
            PointKm(finite(p + self.origin.position_km())?),
            VelocityKmPerS(finite(u + self.origin.velocity_km_s())?),
        ))
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Transform<S, D> {
    path: Path<S, D>,
    motion: Motion,
}

impl<S: Key, D: Key> Transform<S, D> {
    pub fn new(path: Path<S, D>, motion: Motion) -> Result<Self, Error> {
        motion.check()?;
        Ok(Self { path, motion })
    }

    // Compare a separately decoded row with the caller's request before reuse.
    pub fn bind(self, requested: Path<S, D>) -> Result<Self, Error> {
        self.path.from.matches(requested.from)?;
        self.path.to.matches(requested.to)?;
        self.path.stamp.matches(requested.stamp)?;
        Ok(self)
    }

    fn map<T>(
        self,
        input: At<S, T>,
        f: impl FnOnce(Motion, T) -> Result<T, Error>,
    ) -> Result<At<D, T>, Error> {
        self.path.from.matches(input.frame)?;
        self.path.stamp.matches(input.stamp)?;
        Ok(At {
            frame: self.path.to,
            stamp: self.path.stamp,
            value: f(self.motion, input.value)?,
        })
    }
    pub fn point(self, x: At<S, PointKm>) -> Result<At<D, PointKm>, Error> {
        self.map(x, |m, p| {
            finite(m.rotate(p.0) + m.origin.position_km()).map(PointKm)
        })
    }
    pub fn displacement(self, x: At<S, DisplacementKm>) -> Result<At<D, DisplacementKm>, Error> {
        self.map(x, |m, d| finite(m.rotate(d.0)).map(DisplacementKm))
    }
    pub fn vector(self, x: At<S, FreeVector>) -> Result<At<D, FreeVector>, Error> {
        self.map(x, |m, v| finite(m.rotate(v.0)).map(FreeVector))
    }
    pub fn state(self, x: At<S, State>) -> Result<At<D, State>, Error> {
        self.map(x, Motion::state)
    }

    /// Apply self first. The second rotation also transports the first origin.
    pub fn then<E: Key>(self, next: Transform<D, E>) -> Result<Transform<S, E>, Error> {
        self.path.to.matches(next.path.from)?;
        self.path.stamp.matches(next.path.stamp)?;
        let a = self.motion;
        let b = next.motion;
        Transform::new(
            Path {
                from: self.path.from,
                to: next.path.to,
                stamp: self.path.stamp,
            },
            Motion {
                rows: transpose(transpose(a.rows).map(|col| b.rotate(col))),
                rate: TargetRateRadS(b.rate.0 + b.rotate(a.rate.0)),
                origin: b.state(a.origin)?,
            },
        )
    }

    pub fn inverse(self) -> Result<Transform<D, S>, Error> {
        let m = self.motion;
        let rows = transpose(m.rows);
        let neg = |x: V| V(rows.map(|row| -row.dot(x)));
        let State(PointKm(p), VelocityKmPerS(v)) = m.origin;
        Transform::new(
            Path {
                from: self.path.to,
                to: self.path.from,
                stamp: self.path.stamp,
            },
            Motion {
                rows,
                rate: TargetRateRadS(neg(m.rate.0)),
                origin: State(PointKm(neg(p)), VelocityKmPerS(neg(v + m.rate.0.cross(p)))),
            },
        )
    }
}
