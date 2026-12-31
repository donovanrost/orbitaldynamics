//! Earth-centred passive rotations. Velocities are coordinate derivatives.
use super::*;

/// UT1−TAI derivative (s/s) and xp, yp, dX, dY derivatives (rad/s).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Rates {
    pub ut1_rate: f64,
    pub pole_rad_s: [f64; 4],
}

/// One publication and prediction policy for simultaneous orbit and site rotations.
/// The table and leap records borrow their backing slices.
pub struct Earth<'a> {
    pub table: Table<'a>,
    pub leaps: Leaps<'a>,
    pub fixed: Option<Fixed>,
    pub predicted: Predicted,
}

impl Earth<'_> {
    /// Position-only preparation does not require daily derivatives.
    pub fn resolve(&self, epoch: Epoch) -> Result<Resolved, OrientationError> {
        let t = self
            .table
            .resolve_time::<false>(epoch, self.fixed, &self.leaps, self.predicted)?;
        Ok(Resolved {
            tt_s: t.tt.project(),
            era_rad: t.era_rad,
            eop: t.eop,
        })
    }

    pub fn resolve_state(&self, epoch: Epoch) -> Result<StateTime, OrientationError> {
        self.table
            .resolve_state(epoch, self.fixed, &self.leaps, self.predicted)
    }
}

/// Fixed EOP and rates. A daily sample may supply its own integer DAT
/// to cross an inserted second without first forming a UTC label.
#[derive(Clone, Copy, Debug)]
pub struct Fixed {
    pub eop: Eop,
    pub rates: Rates,
    pub tai_minus_utc_s: Option<i64>,
}
impl Fixed {
    pub fn civil(eop: Eop, rates: Rates) -> Self {
        Self {
            eop,
            rates,
            tai_minus_utc_s: None,
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct StateTime {
    pub tt: Instant,
    pub ut1: Instant,
    pub era_rad: f64,
    pub eop: Eop,
    pub rates: Rates,
}

/// The packed forward path applies frame bias before polar motion.
/// Tree traversal finishes each edge before composing the next.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Order {
    Prepared,
    Tree,
}

/// Passive source-to-target matrix and target-axis angular velocity (rad/s).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Kinematic {
    pub matrix: Rotation,
    pub omega: V,
}

pub(super) fn transpose([[a, b, c], [d, e, f], [g, h, i]]: Rotation) -> Rotation {
    [[a, d, g], [b, e, h], [c, f, i]]
}
fn cross([a, b, c]: V, [x, y, z]: V) -> V {
    [b * z - c * y, c * x - a * z, a * y - b * x]
}

impl Kinematic {
    /// Transform km and km/s in the same origin.
    pub fn apply(self, r: V, v: V) -> (V, V) {
        let p = rotate(self.matrix, r);
        let u = rotate(self.matrix, v);
        let spin = cross(self.omega, p);
        (p, std::array::from_fn(|i| u[i] - spin[i]))
    }
    /// Undo the velocity correction before rotating back.
    pub fn unapply(self, r: V, v: V) -> (V, V) {
        let m = transpose(self.matrix);
        let spin = cross(self.omega, r);
        (
            rotate(m, r),
            rotate(m, std::array::from_fn(|i| v[i] + spin[i])),
        )
    }
    pub fn inverse(self) -> Self {
        let matrix = transpose(self.matrix);
        Self {
            matrix,
            omega: rotate(matrix, self.omega).map(|x| -x),
        }
    }
    /// Apply prev first, then self.
    pub fn compose(self, prev: Self) -> Self {
        let w = rotate(self.matrix, prev.omega);
        Self {
            matrix: mul(self.matrix, prev.matrix),
            omega: std::array::from_fn(|i| self.omega[i] + w[i]),
        }
    }
}

impl Table<'_> {
    /// Resolve a dated Earth state. Daily corrections use projected TAI
    /// plus 32.184, while the pole grid uses the split TT projection.
    pub fn resolve_state(
        &self,
        epoch: Epoch,
        fixed: Option<Fixed>,
        leaps: &Leaps<'_>,
        predicted: Predicted,
    ) -> Result<StateTime, OrientationError> {
        let t = self.resolve_time::<true>(epoch, fixed, leaps, predicted)?;
        if !t.rates.ut1_rate.is_finite() || !t.rates.pole_rad_s.iter().all(|x| x.is_finite()) {
            return Err(OrientationError::InvalidEop);
        }
        Ok(t)
    }

    /// Evaluate the coordinate transform at the resolved instant.
    pub fn kinematic(
        &self,
        t: StateTime,
        axes: Axes,
        direction: Direction,
        order: Order,
    ) -> Result<Kinematic, OrientationError> {
        let early = direction == Direction::Forward && order == Order::Prepared;
        let resolved = Resolved {
            tt_s: t.tt.project(),
            era_rad: t.era_rad,
            eop: t.eop,
        };
        let (q, w, omega) =
            self.components::<true>(resolved, if early { axes } else { Axes::Gcrf }, t.rates)?;
        let mut edge = Kinematic {
            matrix: mul(w, q),
            omega,
        };
        if direction == Direction::Inverse {
            edge = edge.inverse();
        }
        if !early && axes == Axes::Eme2000 {
            let bias = Kinematic {
                matrix: self.pole.bias,
                omega: [0.; 3],
            };
            edge = if direction == Direction::Inverse {
                Kinematic {
                    matrix: transpose(bias.matrix),
                    ..bias
                }
                .compose(edge)
            } else {
                edge.compose(bias)
            };
        }
        if !edge
            .matrix
            .iter()
            .flatten()
            .chain(&edge.omega)
            .all(|x| x.is_finite())
        {
            return Err(OrientationError::NumericalRange);
        }
        Ok(edge)
    }
}

// Derivatives of the six cardinal polynomials, including at knots.
pub(super) fn derivatives(f: f64, h: f64) -> [f64; 6] {
    [
        ((((5. * f - 20.) * f + 15.) * f + 10.) * f - 6.) / (-120. * h),
        ((((5. * f - 16.) * f - 3.) * f + 32.) * f - 12.) / (24. * h),
        ((((5. * f - 12.) * f - 15.) * f + 30.) * f + 4.) / (-12. * h),
        ((((5. * f - 8.) * f - 21.) * f + 16.) * f + 12.) / (12. * h),
        ((((5. * f - 4.) * f - 21.) * f + 2.) * f + 6.) / (-24. * h),
        ((5. * f * f - 15.) * f * f + 4.) / (120. * h),
    ]
}

// The left value is subtracted before summation to avoid cancellation.
pub(super) fn cubic_derivatives(x: f64, u: f64, v: f64, z: f64) -> V {
    [
        (3. * x * x - 2. * (v + z) * x + v * z) / (u * (u - v) * (u - z)),
        (3. * x * x - 2. * (u + z) * x + u * z) / ((v - u) * v * (v - z)),
        (3. * x * x - 2. * (u + v) * x + u * v) / ((z - u) * z * (z - v)),
    ]
}
