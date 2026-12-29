use super::*;
use orbital_attitude_agility::Prepared;
use orbital_attitude_envelope as env;

/// Borrow one prepared model over a whole batch. Momentum is inertial.
pub enum Wheels<'a> {
    Declared,
    Directional(Prepared<'a>),
    Stored(&'a env::Model<'a>, V),
}
#[derive(Clone, Debug)]
pub enum Evidence {
    Declared,
    Directional(V, orbital_attitude_agility::AxisLimits),
    Stored(V, env::Limits, Vec<(f64, f64)>),
}
#[derive(Clone, Debug)]
pub struct Leg {
    pub evidence: Evidence,
    pub arc: Arc,
    pub caps: Caps,
    pub peak: f64,
    pub ta: f64,
    pub tc: f64,
}
impl Leg {
    pub fn duration(&self) -> f64 {
        2. * self.ta + self.tc
    }
    pub(crate) fn commands(&self, t: &mut f64, index: usize) -> [Phase; 3] {
        let half = self.peak * self.ta / 2.;
        [
            (Kind::Accelerate, self.ta, 0., self.caps.accel, 0.),
            (Kind::Cruise, self.tc, self.peak, 0., half),
            (
                Kind::Decelerate,
                self.ta,
                self.peak,
                -self.caps.accel,
                self.arc.degrees - half,
            ),
        ]
        .map(|(kind, d, w, a, x)| {
            let start_s = *t;
            *t += d;
            Phase {
                kind,
                start_s,
                end_s: *t,
                q: self.arc.at(x),
                rate: self.arc.axis.scale(w),
                acceleration: self.arc.axis.scale(a),
                correction_deg: 0.,
                leg: Some(index),
            }
        })
    }
}
#[derive(Debug)]
pub struct Route {
    pub index: usize,
    pub legs: Vec<Leg>,
    pub duration_s: f64,
    pub margins_deg: Vec<f64>,
    pub margin_deg: f64,
}
#[derive(Debug, Default)]
pub struct Search {
    pub tried: usize,
    pub fastest: Option<f64>,
    pub margin: Option<f64>,
    pub blocker: Option<usize>,
    pub fits: bool,
    pub best: Option<Route>,
}

fn fallback(v: V, other: V) -> V {
    let n = norm(v);
    if n < 1e-10 {
        other
    } else {
        v.scale(1. / n)
    }
}
fn perpendicular(v: V) -> V {
    fallback(v.cross(if v.0[0].abs() < 0.8 { X } else { Y }), Z)
}
fn via(q: Q, axis: V, u: V, heading: V, radius: f64) -> Q {
    let t = 179.99f64.min(radius) * RAD;
    let goal = u.scale(t.cos()) + heading.scale(sine(t));
    let b = rotate(q, axis);
    let normal = b.cross(goal);
    let angle = norm(normal).atan2(b.dot(goal)) / RAD;
    product(
        increment(fallback(normal, perpendicular(b)).scale(angle)),
        q,
    )
}

fn candidates(a: Arc, target: Q, c: &Cone, block: Block) -> Result<Vec<Arc>, Error> {
    let mut u = c.reference.ok_or(Error::InvalidCone)?;
    let radius = if block.upper {
        u = u.scale(-1.);
        180. - c.high
    } else {
        c.low
    };
    let p = block.travel_deg;
    let q = a.at(p);
    let b = rotate(q, c.axis);
    let tangent = fallback(a.axis.cross(b), perpendicular(u));
    let lateral = fallback(
        b - u.scale(u.dot(b)),
        fallback(u.cross(tangent), perpendicular(u)),
    );
    let mut along = fallback(lateral.cross(u), tangent);
    if along.dot(tangent) < 0. {
        along = along.scale(-1.)
    }
    let mut arcs = Vec::with_capacity(104);
    let mut add = |from, to| arcs.push(Arc::new(from, delta(from, to)));
    for pad in [0.25, 1.5, 5., 12., 25., 45., 70., 100.] {
        for sign in [1., -1.] {
            let v = via(q, c.axis, u, lateral.scale(sign), radius + pad);
            add(a.q, v);
            add(v, target);
        }
    }
    for span in [30., 55., 75.] {
        for pad in [1., 5., 15., 35.] {
            for sign in [1., -1.] {
                let mut from = a.q;
                for side in [-1., 1.] {
                    let heading = lateral.scale(sign * (span * RAD).cos())
                        + along.scale(side * sine(span * RAD));
                    let base = a.at(p + side
                        * radius.min(if side < 0. { p } else { a.degrees - p })
                        * 0.65);
                    let v = via(base, c.axis, u, heading, radius + pad);
                    add(from, v);
                    from = v;
                }
                add(from, target);
            }
        }
    }
    Ok(arcs)
}

type Sizing = Result<(Caps, Evidence), Error>;

pub(crate) fn size(arcs: &[Arc], caps: Caps, wheels: &Wheels) -> Result<Vec<Sizing>, Error> {
    let body = |a: &Arc| rotate(a.q.conjugate(), a.axis);
    match wheels {
        Wheels::Declared => Ok(vec![Ok((caps, Evidence::Declared)); arcs.len()]),
        Wheels::Directional(model) => Ok(arcs
            .iter()
            .map(|a| {
                if a.degrees == 0. {
                    return Ok((caps, Evidence::Declared));
                }
                let axis = body(a);
                let r = model
                    .limits(axis, caps.rate, caps.accel)
                    .map_err(|_| Error::Arithmetic)?;
                Ok((
                    Caps {
                        rate: r.rate,
                        accel: r.accel,
                    },
                    Evidence::Directional(axis, r),
                ))
            })
            .collect()),
        Wheels::Stored(model, l) => {
            let phases: Vec<_> = arcs
                .iter()
                .filter(|a| a.degrees > 0.)
                .map(|a| env::Phase {
                    momentum: rotate(a.q.conjugate(), *l),
                    axis: body(a),
                    kind: env::Kind::Slew,
                    size: a.degrees,
                    rate: caps.rate,
                    accel: caps.accel,
                })
                .collect();
            let mut results = vec![Err(env::Failure::Arithmetic); phases.len()];
            let mut margins = vec![(0., 0.); phases.len() * model.by_wheel.len()];
            model
                .evaluate_into(&phases, &mut results, &mut margins)
                .map_err(|_| Error::Arithmetic)?;
            let mut rows = results
                .into_iter()
                .zip(margins.chunks_exact(model.by_wheel.len()));
            Ok(arcs
                .iter()
                .map(|a| {
                    if a.degrees == 0. {
                        Ok((caps, Evidence::Declared))
                    } else {
                        let (result, ms) = rows.next().unwrap();
                        result
                            .map(|r| {
                                (
                                    Caps {
                                        rate: r.rate,
                                        accel: r.accel,
                                    },
                                    Evidence::Stored(body(a), r, ms.to_vec()),
                                )
                            })
                            .map_err(|e| match e {
                                env::Failure::Arithmetic | env::Failure::InvalidModel => {
                                    Error::Arithmetic
                                }
                                env::Failure::Capacity => Error::Capacity,
                                _ => Error::Envelope,
                            })
                    }
                })
                .collect())
        }
    }
}

/// Evaluate the bounded family in declaration order. Supply cones in
/// obstruction-first order (the indices in the result use that order).
pub fn search(
    a: Arc,
    target: Q,
    block: Block,
    available_s: f64,
    cones: &[Cone],
    caps: Caps,
    wheels: Wheels,
) -> Result<Search, Error> {
    let c = cones.get(block.cone).ok_or(Error::InvalidCone)?;
    if !available_s.is_finite()
        || !(0. ..=360.).contains(&a.degrees)
        || !(0. ..=a.degrees).contains(&block.travel_deg)
        || (norm(a.axis) - 1.).abs() > 1e-12
        || !norm(a.axis).is_finite()
    {
        return Err(Error::Arithmetic);
    }
    let arcs = candidates(a, target, c, block)?;
    let limits = size(&arcs, caps, &wheels)?;
    let mut rows = arcs.into_iter().zip(limits);
    let mut s = Search::default();
    for index in 0..40 {
        s.tried += 1;
        let count = if index < 16 { 2 } else { 3 };
        let mut legs = Vec::with_capacity(count);
        let mut dt = 0.;
        let mut refused = false;
        // Delay failures until the route visit. A wheel refusal masks all
        // subsequent leg errors on the same route.
        for (arc, result) in rows.by_ref().take(count) {
            if refused {
                continue;
            }
            let (caps, evidence) = match result {
                Ok(v) => v,
                Err(Error::Arithmetic) => return Err(Error::Arithmetic),
                Err(_) => {
                    refused = true;
                    continue;
                }
            };
            let (peak, ta, tc) = times(arc.degrees, caps)?;
            let leg = Leg {
                evidence,
                arc,
                caps,
                peak,
                ta,
                tc,
            };
            dt += leg.duration();
            legs.push(leg);
        }
        if refused {
            continue;
        }
        s.fastest = Some(s.fastest.map_or(dt, |old| old.min(dt)));
        if dt > available_s || s.best.as_ref().is_some_and(|b| dt > b.duration_s) {
            continue;
        }
        s.fits = true;
        let path: Vec<_> = legs.iter().map(|l| l.arc).collect();
        match clearance(&path, cones, true) {
            Clearance::Clear {
                margins_deg,
                limiting: Some(i),
            } => {
                let m = margins_deg[i];
                if s.best
                    .as_ref()
                    .is_none_or(|b| (dt, -m) < (b.duration_s, -b.margin_deg))
                {
                    s.best = Some(Route {
                        index,
                        legs,
                        duration_s: dt,
                        margins_deg,
                        margin_deg: m,
                    });
                    s.margin = Some(m)
                }
            }
            Clearance::Unsafe(b) if s.margin.is_none_or(|m| b.margin_deg > m) => {
                s.margin = Some(b.margin_deg);
                s.blocker = Some(b.cone)
            }
            _ => (),
        }
    }
    Ok(s)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mirror_routes_tie_exactly_and_first_wins() {
        let q = increment(Z.scale(-45.));
        let target = increment(Z.scale(45.));
        let arc = Arc::new(q, Z.scale(90.));
        let cones = [Cone::new("sensor", X, Some(X), 10., 180.).unwrap()];
        let Clearance::Unsafe(block) = clearance(&[arc], &cones, false) else {
            panic!()
        };
        let caps = Caps {
            rate: 4.,
            accel: 1.,
        };
        let winner = search(arc, target, block, 149., &cones, caps, Wheels::Declared)
            .unwrap()
            .best
            .unwrap();
        assert_eq!(winner.index % 2, 0);
        let arcs = candidates(arc, target, &cones[0], block).unwrap();
        let offset = if winner.index < 16 {
            winner.index * 2
        } else {
            32 + (winner.index - 16) * 3
        };
        let count = winner.legs.len();
        let mirror = &arcs[offset + count..offset + 2 * count];
        let duration: f64 = mirror
            .iter()
            .map(|a| {
                let (_, ta, tc) = times(a.degrees, caps).unwrap();
                2. * ta + tc
            })
            .sum();
        let Clearance::Clear { margins_deg, .. } = clearance(mirror, &cones, true) else {
            panic!()
        };
        assert_eq!(duration.to_bits(), winner.duration_s.to_bits());
        assert_eq!(margins_deg[0].to_bits(), winner.margin_deg.to_bits());
    }
}
