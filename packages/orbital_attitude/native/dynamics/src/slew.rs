//! Ground terms use previously normalized attitudes, body axes and centres.
use crate::{
    agility, envelope,
    math::{v, Triple},
};
use orbital_attitude_slew::*;
use rustler::{Encoder, Env, NifResult, Term};
rustler::atoms! { arithmetic_error, blocked, inconclusive, ok }
type Raw = (f64, f64, f64, f64);
type Path = (Raw, Triple, f64);
type Rule = (Triple, Triple, f64, f64);
fn q((w, x, y, z): Raw) -> NifResult<Q> {
    Q::checked(Quaternion([w, x, y, z])).ok_or(rustler::Error::BadArg)
}
fn raw(q: Q) -> Raw {
    let [a, b, c, d] = q.quaternion().0;
    (a, b, c, d)
}
fn triple(V([x, y, z]): V) -> Triple {
    (x, y, z)
}
fn arc((r, k, degrees): Path) -> NifResult<Arc> {
    Ok(Arc {
        q: q(r)?,
        axis: v(k),
        degrees,
    })
}
fn cones(rules: Vec<Rule>) -> NifResult<Vec<Cone>> {
    rules
        .into_iter()
        .enumerate()
        .map(|(i, (axis, u, low, high))| {
            Cone::from_units(i.to_string(), v(axis), Some(v(u)), low, high)
                .map_err(|_| rustler::Error::BadArg)
        })
        .collect()
}

#[rustler::nif]
fn slew_direct<'a>(
    env: Env<'a>,
    from: (Raw, Triple),
    to: (Raw, Triple),
    gap: f64,
    terminal: bool,
    limits: (f64, f64, f64, f64, f64),
) -> NifResult<Term<'a>> {
    let (brake, ramp, rate, accel, settle_s) = limits;
    let a = Endpoint {
        attitude: q(from.0)?,
        rate_inertial_deg_s: v(from.1),
        epoch_s: 0.,
    };
    let b = Endpoint {
        attitude: q(to.0)?,
        rate_inertial_deg_s: v(to.1),
        epoch_s: gap,
    };
    let hold = if terminal {
        Hold::Terminal
    } else {
        Hold::BeforeSlew
    };
    let Ok(t) = emit(
        a,
        b,
        gap,
        hold,
        Bound {
            brake,
            ramp,
            slew: Caps { rate, accel },
            settle_s,
        },
    ) else {
        return Ok(arithmetic_error().encode(env));
    };
    let phases: Vec<_> = t
        .phases
        .iter()
        .map(|p| {
            let kind = match p.kind {
                Kind::Brake => "brake",
                Kind::Hold => "hold",
                Kind::Accelerate => "slew_accelerate",
                Kind::Cruise => "slew_cruise",
                Kind::Decelerate => "slew_decelerate",
                Kind::Settle => "settle",
                Kind::Ramp => "ramp_to_tracking",
            };
            (
                kind,
                (p.start_s, p.end_s),
                p.q.quaternion().0.to_vec(),
                p.rate.0.to_vec(),
                p.acceleration.0.to_vec(),
                p.correction_deg,
            )
        })
        .collect();
    Ok((
        (t.required_s, t.brake_s, t.angle_deg, t.slew_s),
        t.ramp_s,
        t.peak_deg_s,
        t.residual_deg,
        t.residual_deg_s,
        phases,
    )
        .encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn slew_check<'a>(
    env: Env<'a>,
    paths: Vec<Path>,
    rules: Vec<Rule>,
    candidate: bool,
) -> NifResult<Term<'a>> {
    let paths = paths.into_iter().map(arc).collect::<NifResult<Vec<_>>>()?;
    Ok(match clearance(&paths, &cones(rules)?, candidate) {
        Clearance::Clear { margins_deg, .. } => (ok(), margins_deg).encode(env),
        Clearance::Unsafe(b) => {
            (blocked(), b.cone, b.upper, b.travel_deg, b.margin_deg).encode(env)
        }
        _ => inconclusive().encode(env),
    })
}
#[rustler::nif(schedule = "DirtyCpu")]
fn slew_search<'a>(
    env: Env<'a>,
    path: Path,
    to: Raw,
    obstruction: (bool, f64),
    available: f64,
    rules: Vec<Rule>,
    limits: (f64, f64),
    model: Term<'a>,
) -> NifResult<Term<'a>> {
    let arc = arc(path)?;
    let target = q(to)?;
    let cones = cones(rules)?;
    let block = Block {
        arc: 0,
        cone: 0,
        upper: obstruction.0,
        travel_deg: obstruction.1,
        margin_deg: 0.,
    };
    let run = |wheels: Wheels, labels: &[Term<'a>], fan: bool| {
        let Ok(s) = search(
            arc,
            target,
            block,
            available,
            &cones,
            Caps {
                rate: limits.0,
                accel: limits.1,
            },
            wheels,
        ) else {
            return Ok(arithmetic_error().encode(env));
        };
        let best = s.best.map(|b| {
            let legs = b
                .legs
                .into_iter()
                .map(|l| {
                    let e = match l.evidence {
                        Evidence::Declared => None::<u8>.encode(env),
                        Evidence::Directional(axis, r) => (
                            triple(axis),
                            r.rate,
                            r.accel,
                            r.rate_binding,
                            r.accel_binding,
                        )
                            .encode(env),
                        Evidence::Stored(axis, r, ms) => {
                            let label =
                                |binding| envelope::binding_label(env, labels, fan, binding);
                            (
                                triple(axis),
                                (
                                    r.rate,
                                    r.accel,
                                    label(r.rate_binding),
                                    label(r.accel_binding),
                                    ms,
                                ),
                            )
                                .encode(env)
                        }
                    };
                    (
                        raw(l.arc.q),
                        triple(l.arc.axis),
                        l.arc.degrees,
                        (l.ta, l.tc, l.peak, l.caps.accel),
                        e,
                    )
                })
                .collect::<Vec<_>>();
            (legs, b.duration_s, b.margin_deg, b.margins_deg)
        });
        Ok((s.tried, s.fastest, s.margin, s.blocker, s.fits, best).encode(env))
    };
    if model.is_atom() {
        run(Wheels::Declared, &[], false)
    } else if let Ok((regions, caps)) = model.decode::<(Term, Term)>() {
        agility::with_model(regions, caps, |m| run(Wheels::Directional(m), &[], false))
    } else {
        let (h, motors, links, l): (envelope::Hardware, Term, Vec<Vec<(usize, f64)>>, Triple) =
            model.decode()?;
        envelope::with_model(h, motors, links, |m, labels| {
            run(Wheels::Stored(m, v(l)), labels, m.minimax.is_some())
        })
    }
}
