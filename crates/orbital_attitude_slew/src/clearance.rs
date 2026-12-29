use super::*;

/// A closed separation interval. Reference is inertial, axis is body-fixed.
/// None explicitly records an unavailable direction.
#[derive(Clone, Debug)]
pub struct Cone {
    pub id: String,
    pub(crate) axis: V,
    pub(crate) reference: Option<V>,
    pub(crate) low: f64,
    pub(crate) high: f64,
}
impl Cone {
    pub fn new(
        id: impl Into<String>,
        axis: V,
        reference: Option<V>,
        low: f64,
        high: f64,
    ) -> Result<Self, Error> {
        Self::from_units(id, unit(axis)?, reference.map(unit).transpose()?, low, high)
    }
    /// Use already normalized vectors without rounding them a second time.
    pub fn from_units(
        id: impl Into<String>,
        axis: V,
        reference: Option<V>,
        low: f64,
        high: f64,
    ) -> Result<Self, Error> {
        let id = id.into();
        if id.is_empty()
            || !(-180. ..=180.).contains(&low)
            || !(low..=180.).contains(&high)
            || [Some(axis), reference]
                .into_iter()
                .flatten()
                .any(|v| !(0.999999999998..=1.000000000002).contains(&v.dot(v)))
        {
            return Err(Error::InvalidCone);
        }
        Ok(Self {
            id,
            axis,
            reference,
            low,
            high,
        })
    }
}
/// Positive travel about a signed unit inertial axis from a body-to-inertial attitude.
#[derive(Clone, Copy, Debug)]
pub struct Arc {
    pub q: Q,
    pub axis: V,
    pub degrees: f64,
}
impl Arc {
    pub fn new(q: Q, rotation_deg: V) -> Self {
        let degrees = norm(rotation_deg);
        Self {
            q,
            axis: if degrees == 0. {
                X
            } else {
                rotation_deg.scale(1. / degrees)
            },
            degrees,
        }
    }
    pub(crate) fn at(self, t: f64) -> Q {
        product(increment(self.axis.scale(t)), self.q)
    }
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Block {
    pub cone: usize,
    pub arc: usize,
    pub upper: bool,
    pub travel_deg: f64,
    pub margin_deg: f64,
}
#[derive(Clone, Debug, PartialEq)]
pub enum Clearance {
    Clear {
        margins_deg: Vec<f64>,
        limiting: Option<usize>,
    },
    Unsafe(Block),
    Unresolved {
        cone: usize,
        arc: usize,
    },
    Unavailable {
        cone: usize,
    },
}

// Rodrigues reduces the dot product to A + B cos(t) + C sin(t).
// Evaluate separation with atan2 even at the poles.
fn extrema(a: Arc, axis: V, u: V) -> ((f64, f64), (f64, f64)) {
    let v = rotate(a.q, axis);
    let parallel = a.axis.scale(a.axis.dot(v));
    let b = v - parallel;
    let c = a.axis.cross(v);
    let angle = |t: f64| {
        let z = if t == 0. {
            v
        } else {
            parallel + (b.scale((t * RAD).cos()) + c.scale(sine(t * RAD)))
        };
        (norm(z.cross(u)).atan2(z.dot(u)) / RAD, t)
    };
    let first = angle(0.);
    if a.degrees == 0. {
        return (first, first);
    }
    let last = angle(a.degrees);
    let peak = c.dot(u).atan2(b.dot(u)) / RAD;
    let peak = peak + 360. * (-peak / 360.).ceil();
    let trough = if peak >= 180. {
        peak - 180.
    } else {
        peak + 180.
    };
    (
        if peak <= a.degrees {
            angle(peak)
        } else if first <= last {
            first
        } else {
            last
        },
        if trough <= a.degrees {
            angle(trough)
        } else if first >= last {
            first
        } else {
            last
        },
    )
}
/// Arc-major order, then declaration order. A proven blocker overrides
/// earlier uncertainty on direct paths. Candidates stop at any failure.
/// Nonfinite travel or a non-unit rotation axis yields Unresolved.
pub fn clearance(arcs: &[Arc], cones: &[Cone], candidate: bool) -> Clearance {
    if arcs.is_empty() {
        return clear(Vec::new());
    }
    let mut margins = vec![f64::INFINITY; cones.len()];
    let mut uncertain = None;
    for (arc, &a) in arcs.iter().enumerate() {
        for (cone, c) in cones.iter().enumerate() {
            let Some(u) = c.reference else {
                uncertain = Some(Clearance::Unavailable { cone });
                if candidate {
                    return uncertain.unwrap();
                }
                continue;
            };
            if !a.degrees.is_finite()
                || a.degrees < 0.
                || !(0.999999999998..=1.000000000002).contains(&a.axis.dot(a.axis))
            {
                return Clearance::Unresolved { cone, arc };
            }
            let ((lo, p), (hi, r)) = extrema(a, c.axis, u);
            let lower = if c.low <= 0. { 360. } else { lo - c.low };
            let upper = if c.high >= 180. { 360. } else { c.high - hi };
            let m = lower.min(upper);
            if m >= 1e-8 || (!candidate && m >= 0.) {
                margins[cone] = margins[cone].min(m);
                continue;
            }
            let high = lo >= c.low - 1e-10;
            if !high || hi > c.high + 1e-10 {
                return Clearance::Unsafe(Block {
                    cone,
                    arc,
                    upper: high,
                    travel_deg: if high { r } else { p },
                    margin_deg: if high { upper } else { lower },
                });
            }
            uncertain = Some(Clearance::Unresolved { cone, arc });
            if candidate {
                return uncertain.unwrap();
            }
        }
    }
    uncertain.unwrap_or_else(|| clear(margins))
}
pub(crate) fn clear(margins_deg: Vec<f64>) -> Clearance {
    let limiting =
        (0..margins_deg.len()).min_by(|&i, &j| margins_deg[i].total_cmp(&margins_deg[j]));
    Clearance::Clear {
        margins_deg,
        limiting,
    }
}
