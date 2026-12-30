use super::{hermite, Anchor, V};
use orbital_trajectory::ephemeris::*;

/// Validated split knots. Interpolation uses the split duration and the
/// projected offset. Sampled edge refinement has its own width convention.
pub struct Anchors<'a> {
    pub(super) rows: &'a [Anchor],
    pub(super) frame: Frame,
    pub(super) clock: Clock,
}
impl<'a> Anchors<'a> {
    /// Unsupported frames or origins return `Mismatch`. Malformed rows,
    /// including coincident projected times, return `InvalidQuery` at admission.
    pub fn new(rows: &'a [Anchor], frame: Frame, clock: Clock) -> Result<Self, OrbitError> {
        if !matches!(frame, Frame::Eme2000 | Frame::Gcrf)
            || !matches!(clock, Clock::Local | Clock::J2000(_))
        {
            return Err(OrbitError::Mismatch);
        }
        if !(2..=10000).contains(&rows.len())
            || rows.iter().any(|a| {
                !valid_label(a.epoch)
                    || !a
                        .position_km
                        .iter()
                        .chain(&a.velocity_km_s)
                        .all(|x| x.is_finite())
            })
            || rows
                .windows(2)
                .any(|w| w[0].epoch.project() >= w[1].epoch.project())
        {
            return Err(OrbitError::InvalidQuery);
        }
        Ok(Self { rows, frame, clock })
    }
    #[inline]
    fn evaluate<const FULL: bool>(&self, at: Epoch) -> Result<(Position, Option<V>), OrbitError> {
        let original = at.original(self.clock)?;
        let t = at.coordinate_s();
        // Projection stays in [sec, sec + 1], including a possible
        // round up to the next second. Only the query second needs
        // a floating division during the binary search.
        let second = t.floor() as i64;
        let i = self.rows.partition_point(|a| {
            a.epoch.sec < second || (a.epoch.sec == second && a.epoch.project() <= t)
        });
        let a = *self
            .rows
            .get(..i)
            .and_then(|r| r.last())
            .ok_or(OrbitError::OutsideSpan(at))?;
        if a.epoch.project() == t {
            if original.is_some_and(|label| label != a.epoch) {
                return Err(OrbitError::Resolution(at));
            }
            return Ok((
                Position {
                    epoch: self.clock.split(a.epoch)?,
                    position_km: a.position_km,
                },
                FULL.then_some(a.velocity_km_s),
            ));
        }
        let b = *self.rows.get(i).ok_or(OrbitError::OutsideSpan(at))?;
        at.projected(self.clock)?;
        let h = gap(a.epoch, b.epoch).ok_or(OrbitError::Resolution(at))?;
        let u = (t - a.epoch.project()) / h;
        let position_km = hermite(a, b, h, u);
        // Differentiate the four Hermite weights with respect to seconds.
        let velocity = FULL.then(|| {
            // Combine the opposite position weights before scaling. This
            // avoids subtracting two large terms on short intervals.
            let w = 6. * u * (1. - u) / h;
            std::array::from_fn(|j| {
                (b.position_km[j] - a.position_km[j]) * w
                    + a.velocity_km_s[j] * (3. * u * u - 4. * u + 1.)
                    + b.velocity_km_s[j] * (3. * u * u - 2. * u)
            })
        });
        if !position_km.into_iter().all(f64::is_finite)
            || velocity.is_some_and(|v: V| !v.into_iter().all(f64::is_finite))
        {
            return Err(OrbitError::NumericalRange(at));
        }
        Ok((
            Position {
                epoch: at,
                position_km,
            },
            velocity,
        ))
    }
}
impl Ephemeris for Anchors<'_> {
    fn domain(&self) -> Domain {
        let epoch = |a: &Anchor| self.clock.split(a.epoch).expect("validated knot");
        Domain {
            frame: self.frame,
            clock: self.clock,
            span: Span {
                start: epoch(&self.rows[0]),
                end: epoch(&self.rows[self.rows.len() - 1]),
                include_start: true,
                include_end: true,
            },
        }
    }
    #[inline]
    fn position_at(&self, at: Epoch) -> Result<Position, OrbitError> {
        Ok(self.evaluate::<false>(at)?.0)
    }
}
impl StateEphemeris for Anchors<'_> {
    #[inline]
    fn state_at(&self, at: Epoch) -> Result<State, OrbitError> {
        let (position, velocity) = self.evaluate::<true>(at)?;
        Ok(State {
            position,
            velocity_km_s: velocity.expect("full reconstruction"),
        })
    }
}
