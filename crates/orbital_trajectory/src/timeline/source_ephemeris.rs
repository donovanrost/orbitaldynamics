//! Orbit-only queries borrow the timeline's anchor table. Neither Sun nor
//! orientation coverage is required.
use super::{Source, V};
use crate::ephemeris::*;

const UTC: Clock = Clock::J2000(Scale::Utc);

impl Source<'_> {
    #[inline]
    fn evaluate<const FULL: bool>(&self, at: Epoch) -> Result<(V, Option<V>), OrbitError> {
        let t = at.projected(UTC)?;
        let i = self
            .anchors
            .preceding(t)
            .ok_or(OrbitError::OutsideSpan(at))?;
        let a = self.anchors.row(i).ok_or(OrbitError::InvalidData(at))?;
        if !self.valid_gap(i, a[0]) {
            return Err(OrbitError::Gap(at));
        }
        let (r, v) = self
            .model
            .reconstruct::<FULL>(a, t, || self.anchors.row(i + 1))
            .ok_or(OrbitError::Stencil(at))?;
        if !r.into_iter().all(f64::is_finite)
            || v.is_some_and(|v| !v.into_iter().all(f64::is_finite))
        {
            return Err(OrbitError::NumericalRange(at));
        }
        Ok((r, v))
    }
}
impl Ephemeris for Source<'_> {
    fn domain(&self) -> Domain {
        // Ordered finite keys are guaranteed by construction or by the
        // ground producer's validation of the borrowed table.
        Domain {
            frame: Frame::Eme2000,
            clock: UTC,
            span: Span {
                start: Epoch::native(self.first()).expect("finite first anchor"),
                end: Epoch::native(self.last()).expect("finite last anchor"),
                include_start: true,
                include_end: true,
            },
        }
    }

    #[inline]
    fn position_at(&self, at: Epoch) -> Result<Position, OrbitError> {
        Ok(Position {
            epoch: at,
            position_km: self.evaluate::<false>(at)?.0,
        })
    }
}
impl StateEphemeris for Source<'_> {
    #[inline]
    fn state_at(&self, at: Epoch) -> Result<State, OrbitError> {
        let (position_km, velocity) = self.evaluate::<true>(at)?;
        Ok(State {
            position: Position {
                epoch: at,
                position_km,
            },
            velocity_km_s: velocity.expect("full reconstruction"),
        })
    }
}
