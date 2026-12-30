//! Orbit-only queries borrow the timeline's anchor table. Neither Sun nor
//! orientation coverage is required.
use super::{finite, Source, V};
use crate::ephemeris::*;

const UTC: Clock = Clock::J2000(Scale::Utc);

impl Source<'_> {
    // Estimate the index from the span, even when the configured maximum
    // step is larger than the cadence. Only stored keys can admit t.
    // Retain binary search for adaptive grids and rounded boundaries.
    #[inline]
    fn preceding_anchor(&self, t: f64) -> Option<usize> {
        let first = self.first();
        let intervals = self.anchor_count() - 1;
        let i = ((t - first) * intervals as f64 / (self.last() - first)) as usize;
        if i < intervals && self.anchors.time(i) <= t && t < self.anchors.time(i + 1) {
            Some(i)
        } else {
            self.anchors.preceding(t)
        }
    }

    // Expose the native clock and position-only branches to batch loops.
    #[inline(always)]
    fn evaluate<const FULL: bool>(&self, at: Epoch) -> Result<(V, Option<V>), OrbitError> {
        let t = at.projected(UTC)?;
        let i = self
            .preceding_anchor(t)
            .ok_or(OrbitError::OutsideSpan(at))?;
        let a = self.anchors.row(i).ok_or(OrbitError::InvalidData(at))?;
        if !self.valid_gap(i, a.utc_s) {
            return Err(OrbitError::Gap(at));
        }
        let (r, v) = self
            .model
            .reconstruct::<FULL>(
                a,
                t,
                #[inline(always)]
                || self.anchors.row(i + 1),
            )
            .ok_or(OrbitError::Stencil(at))?;
        if !finite(r) || v.is_some_and(|v| !finite(v)) {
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

    #[inline(always)]
    fn position_at(&self, at: Epoch) -> Result<Position, OrbitError> {
        Ok(Position {
            epoch: at,
            position_km: self.evaluate::<false>(at)?.0,
        })
    }
}
impl StateEphemeris for Source<'_> {
    #[inline(always)]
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
