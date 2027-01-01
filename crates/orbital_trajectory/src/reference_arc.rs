//! Uniformly spaced Cartesian knots, evaluated at a member's phase and rotated about inertial Z.
use super::{ephemeris::*, V};

/// Phase delay and caller-supplied direction cosines for the inertial Z turn.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Member {
    pub delay_s: f64,
    pub cos: f64,
    pub sin: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ArcError {
    TooFewKnots,
    InvalidMember,
    InvalidSpacing,
    UnrepresentableSpan,
    InvalidClock,
}

impl core::fmt::Display for ArcError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::TooFewKnots => f.write_str("too few reference knots"),
            Self::InvalidMember => f.write_str("invalid reference member"),
            Self::InvalidSpacing => f.write_str("invalid knot spacing"),
            Self::UnrepresentableSpan => f.write_str("reference span cannot be represented"),
            Self::InvalidClock => f.write_str("invalid reference clock"),
        }
    }
}

impl core::error::Error for ArcError {}

/// A member of a shared reference orbit. The zero of elapsed time is
/// independent of the epoch used to calibrate the shell.
#[derive(Clone, Copy)]
pub struct ReferenceArc<'a> {
    knots: &'a [[f64; 6]],
    spacing_s: f64,
    derivative_scale: f64,
    member: Member,
    frame: Frame,
    clock: Clock,
}

impl<'a> ReferenceArc<'a> {
    /// Each knot holds inertial position (km) and velocity (km/s).
    /// The phase quotient (elapsed + delay) / spacing_s must lie in
    /// [0, n−1). This includes a negative phase that rounds to −0.
    /// Member parameters are delay in seconds, cosine and sine of the Z turn.
    pub fn new(
        knots: &'a [[f64; 6]],
        spacing_s: f64,
        member: Member,
        frame: Frame,
        clock: Clock,
    ) -> Result<Self, ArcError> {
        if knots.len() < 2 {
            return Err(ArcError::TooFewKnots);
        }
        if ![member.delay_s, member.cos, member.sin]
            .into_iter()
            .all(f64::is_finite)
        {
            return Err(ArcError::InvalidMember);
        }
        let derivative_scale = 6. / spacing_s;
        let end = (knots.len() - 1) as f64 * spacing_s - member.delay_s;
        if spacing_s <= 0. || !derivative_scale.is_finite() || !spacing_s.is_finite() {
            return Err(ArcError::InvalidSpacing);
        }
        if !end.is_finite() || end <= -member.delay_s {
            return Err(ArcError::UnrepresentableSpan);
        }
        match clock {
            Clock::Local => (),
            Clock::Relative { zero, .. } if valid_label(zero) => (),
            _ => return Err(ArcError::InvalidClock),
        }
        Ok(Self {
            knots,
            spacing_s,
            derivative_scale,
            member,
            frame,
            clock,
        })
    }

    /// The rounded span is descriptive. Always check the original expression,
    /// including at the nominal right endpoint.
    // Keep the native-coordinate branch visible to position and state callers.
    #[inline(always)]
    fn segment(&self, at: Epoch) -> Result<Segment<'_>, OrbitError> {
        let Member {
            delay_s: delay,
            cos: c,
            sin: s,
        } = self.member;
        let x = (at.projected(self.clock)? + delay) / self.spacing_s;
        if !(0.0..(self.knots.len() - 1) as f64).contains(&x) {
            return Err(OrbitError::OutsideSpan(at));
        }
        let i = x as usize;
        Ok(Segment {
            a: &self.knots[i],
            b: &self.knots[i + 1],
            // x is finite and nonnegative here. Truncate in floating point
            // in parallel with indexing. abs gives +0 like i as f64 at -0.
            u: x - x.trunc().abs(),
            c,
            s,
        })
    }
}

struct Segment<'a> {
    a: &'a [f64; 6],
    b: &'a [f64; 6],
    u: f64,
    c: f64,
    s: f64,
}
impl Segment<'_> {
    #[inline(always)]
    fn turn(&self, [x, y, z]: V) -> V {
        [self.c * x - self.s * y, self.s * x + self.c * y, z]
    }

    #[inline(always)]
    fn failure(&self, at: Epoch) -> OrbitError {
        if self.a.iter().chain(self.b).all(|x| x.is_finite()) {
            OrbitError::NumericalRange(at)
        } else {
            OrbitError::InvalidData(at)
        }
    }

    #[inline(always)]
    fn position(&self, spacing_s: f64) -> V {
        let Self { a, b, u, .. } = *self;
        let w = u * u * (3. - 2. * u);
        let l = spacing_s * u * (1. - u) * (1. - u);
        let r = spacing_s * u * u * (u - 1.);
        let p = std::array::from_fn(|j| a[j] + w * (b[j] - a[j]) + l * a[j + 3] + r * b[j + 3]);
        self.turn(p)
    }
}

#[inline]
fn finite([x, y, z]: V) -> bool {
    x.is_finite() & y.is_finite() & z.is_finite()
}

impl Ephemeris for ReferenceArc<'_> {
    fn domain(&self) -> Domain {
        let delay = self.member.delay_s;
        Domain {
            frame: self.frame,
            clock: self.clock,
            span: Span {
                start: Epoch::native(-delay).expect("finite delay"),
                end: Epoch::native((self.knots.len() - 1) as f64 * self.spacing_s - delay)
                    .expect("finite bound"),
                include_start: true,
                include_end: false,
            },
        }
    }
    #[inline]
    fn position_at(&self, at: Epoch) -> Result<Position, OrbitError> {
        let segment = self.segment(at)?;
        let position_km = segment.position(self.spacing_s);
        if !finite(position_km) {
            return Err(segment.failure(at));
        }
        Ok(Position {
            epoch: at,
            position_km,
        })
    }
}
impl StateEphemeris for ReferenceArc<'_> {
    #[inline]
    fn state_at(&self, at: Epoch) -> Result<State, OrbitError> {
        let segment = self.segment(at)?;
        let position_km = segment.position(self.spacing_s);
        let Segment { a, b, u, .. } = segment;
        let v = std::array::from_fn(|j| {
            self.derivative_scale * u * (1. - u) * (b[j] - a[j])
                + (1. - u) * (1. - 3. * u) * a[j + 3]
                + u * (3. * u - 2.) * b[j + 3]
        });
        let velocity_km_s = segment.turn(v);
        if !(finite(position_km) & finite(velocity_km_s)) {
            return Err(segment.failure(at));
        }
        Ok(State {
            position: Position {
                epoch: at,
                position_km,
            },
            velocity_km_s,
        })
    }
}
