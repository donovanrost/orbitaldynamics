//! Translate the distributable wheel model once per batch.
use crate::math::{v, Triple};
use orbital_attitude_envelope::{Binding, Failure, Kind, Model, Motor, Phase, Projection};
use rustler::{Atom, Encoder, Env, Error, NifResult, Term};

rustler::atoms! { minimax, slew, brake, ramp, fixed, arithmetic_error,
endpoint_momentum_exceeds_capacity, endpoint_rate_exceeds_limit, wheel_envelope_exceeded }

pub(crate) type Hardware<'a> = (
    (Triple, Triple, Triple),
    (Atom, Term<'a>),
    Term<'a>,
    Term<'a>,
    f64,
    f64,
);
type Request = (Atom, Triple, Triple, f64, f64, f64);

fn phase((kind, h, e, size, rate, accel): Request) -> NifResult<Phase> {
    let kind = if kind == slew() {
        Kind::Slew
    } else if kind == brake() {
        Kind::Brake
    } else if kind == ramp() {
        Kind::Ramp
    } else if kind == fixed() {
        Kind::Fixed
    } else {
        return Err(Error::BadArg);
    };
    Ok(Phase {
        kind,
        momentum: v(h),
        axis: v(e),
        size,
        rate,
        accel,
    })
}

#[rustler::nif(schedule = "DirtyCpu")]
fn envelope_limits<'a>(
    env: Env<'a>,
    hardware: Hardware<'a>,
    motors: Term<'a>,
    by_wheel: Vec<Vec<(usize, f64)>>,
    items: Term<'a>,
) -> NifResult<Term<'a>> {
    evaluate(env, hardware, motors, by_wheel, items)
}

// Bound work before decoding any variable-sized lists on a normal scheduler.
// The scalar path accepts at most eight direct rows, one link per wheel,
// and one request. Larger tables and all fan batches use dirty CPU.
fn bounded<'a>(
    mut list: Term<'a>,
    max: usize,
    check: impl Fn(Term<'a>) -> NifResult<()>,
) -> NifResult<()> {
    for _ in 0..max {
        if list.is_empty_list() {
            return Ok(());
        }
        let (head, tail) = list.list_get_cell()?;
        check(head)?;
        list = tail;
    }
    if list.is_empty_list() {
        Ok(())
    } else {
        Err(Error::BadArg)
    }
}

#[rustler::nif]
fn envelope_single<'a>(
    env: Env<'a>,
    hardware: Hardware<'a>,
    motors: Term<'a>,
    links: Term<'a>,
    items: Term<'a>,
) -> NifResult<Term<'a>> {
    let (_, (law, rows), caps, null, _, _) = hardware;
    if law == minimax() {
        return Err(Error::BadArg);
    }
    for list in [rows, caps, null] {
        bounded(list, 8, |_| Ok(()))?;
    }
    bounded(items, 1, |_| Ok(()))?;
    bounded(links, 8, |row| bounded(row, 1, |_| Ok(())))?;
    bounded(motors, 8, |m| {
        let (_, _, _, label): (Term, Term, Term, rustler::Binary) = m.decode()?;
        if label.len() > 32 {
            Err(Error::BadArg)
        } else {
            Ok(())
        }
    })?;
    evaluate(env, hardware, motors, links.decode()?, items)
}

fn evaluate<'a>(
    env: Env<'a>,
    hardware: Hardware<'a>,
    motors: Term<'a>,
    by_wheel: Vec<Vec<(usize, f64)>>,
    items: Term<'a>,
) -> NifResult<Term<'a>> {
    with_model(hardware, motors, by_wheel, |model, labels| {
        let fan = model.minimax.is_some();
        let width = model.by_wheel.len();
        let mut phases = Vec::with_capacity(items.list_length()?);
        for t in items.decode::<rustler::types::list::ListIterator>()? {
            phases.push(phase(t.decode()?)?);
        }
        let mut results = vec![Err(Failure::Arithmetic); phases.len()];
        let mut margins = vec![(0., 0.); phases.len().checked_mul(width).ok_or(Error::BadArg)?];
        model
            .evaluate_into(&phases, &mut results, &mut margins)
            .map_err(|_| Error::BadArg)?;
        let label = |binding| binding_label(env, labels, fan, binding);
        let mut output = Vec::with_capacity(results.len());
        for (result, ms) in results.into_iter().zip(margins.chunks_exact(width)) {
            output.push(match result {
                Ok(r) => (
                    r.rate,
                    r.accel,
                    label(r.rate_binding),
                    label(r.accel_binding),
                    ms,
                )
                    .encode(env),
                Err(Failure::Capacity) => endpoint_momentum_exceeds_capacity().encode(env),
                Err(Failure::Rate) => endpoint_rate_exceeds_limit().encode(env),
                Err(Failure::Envelope) => wheel_envelope_exceeded().encode(env),
                Err(Failure::Arithmetic) => arithmetic_error().encode(env),
                Err(Failure::InvalidModel) => return Err(Error::BadArg),
            });
        }
        Ok(output.encode(env))
    })
}

pub(crate) fn with_model<'a, T>(
    hardware: Hardware<'a>,
    motors: Term<'a>,
    by_wheel: Vec<Vec<(usize, f64)>>,
    run: impl FnOnce(&Model, &[Term<'a>]) -> NifResult<T>,
) -> NifResult<T> {
    let ((a, b, c), (law, rows), capacity, null, fraction, radius) = hardware;
    let caps: Vec<f64> = capacity.decode()?;
    let bias: Vec<f64> = null.decode()?;
    if caps.len() != by_wheel.len() || bias.len() != caps.len() {
        return Err(Error::BadArg);
    }
    let fan = law == minimax();
    let mut projections = Vec::with_capacity(rows.list_length()?);
    for (i, t) in rows
        .decode::<rustler::types::list::ListIterator>()?
        .enumerate()
    {
        projections.push(if fan {
            let (row, _): (Triple, Term) = t.decode()?;
            Projection {
                row: v(row),
                bias: 0.,
                limit: fraction,
            }
        } else {
            let cap = caps.get(i).ok_or(Error::BadArg)?;
            Projection {
                row: v(t.decode()?),
                bias: bias[i],
                limit: cap * fraction,
            }
        });
    }
    let mut labels = Vec::with_capacity(motors.list_length()?);
    let mut lines = Vec::with_capacity(labels.capacity());
    for term in motors.decode::<rustler::types::list::ListIterator>()? {
        let (row, norm, available, name): (Triple, f64, f64, Term) = term.decode()?;
        labels.push(name);
        lines.push(Motor {
            row: v(row),
            norm,
            available,
            label: name.decode()?,
        });
    }
    let model = Model {
        inertia: [v(a), v(b), v(c)],
        projections: &projections,
        minimax: fan.then_some(&caps),
        motors: &lines,
        by_wheel: &by_wheel,
        radius,
    };
    run(&model, &labels)
}

pub(crate) fn binding_label<'a>(
    env: Env<'a>,
    labels: &[Term<'a>],
    fan: bool,
    binding: Binding,
) -> Term<'a> {
    match binding {
        Binding::DeclaredRate => 0usize.encode(env),
        Binding::DeclaredAccel => "declared_accel_cap".encode(env),
        Binding::Projection(_) if fan => minimax().encode(env),
        Binding::Projection(i) => (i + 1).encode(env),
        Binding::Motor(i) => labels[i],
    }
}
