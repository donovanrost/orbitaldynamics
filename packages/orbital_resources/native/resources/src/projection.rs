use orbital_resources_projection::{Error as ProjectionError, Initial, Projection, Step};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};

type State = (
    Option<f64>,
    Option<f64>,
    Option<f64>,
    Option<f64>,
    Option<f64>,
);
type Output<'a> = (Binary<'a>, Option<f64>, Option<usize>);

fn translate(e: ProjectionError) -> Error {
    match e {
        ProjectionError::Negative => Error::BadArg,
        ProjectionError::NonFinite => Error::RaiseAtom("badarith"),
    }
}

#[rustler::nif]
fn project<'a>(env: Env<'a>, state: State, steps: Binary<'a>) -> NifResult<Output<'a>> {
    if steps.len() > 256 * 24 {
        return Err(Error::BadArg);
    }
    apply(env, state, steps)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn project_dirty<'a>(env: Env<'a>, state: State, steps: Binary<'a>) -> NifResult<Output<'a>> {
    apply(env, state, steps)
}

fn apply<'a>(env: Env<'a>, state: State, steps: Binary<'a>) -> NifResult<Output<'a>> {
    let (
        storage_used_mb,
        storage_capacity_mb,
        downlink_capacity_mb,
        battery_used_wh,
        battery_capacity_wh,
    ) = state;
    let mut projection = Projection::new(Initial {
        storage_used_mb,
        storage_capacity_mb,
        downlink_capacity_mb,
        battery_used_wh,
        battery_capacity_wh,
    })
    .map_err(translate)?;
    let (inputs, tail) = steps.as_slice().as_chunks::<24>();
    if !tail.is_empty() {
        return Err(Error::BadArg);
    }
    let size = inputs.len().checked_mul(104).ok_or(Error::BadArg)?;
    let mut output = OwnedBinary::new(size).ok_or(Error::RaiseAtom("enomem"))?;
    for (index, (input, row)) in inputs
        .iter()
        .zip(output.as_mut_slice().as_chunks_mut::<104>().0)
        .enumerate()
    {
        let fields = input.as_chunks::<8>().0;
        let r = match projection.advance(Step {
            produced_mb: f64::from_ne_bytes(fields[0]),
            offered_mb: f64::from_ne_bytes(fields[1]),
            battery_delta_wh: f64::from_ne_bytes(fields[2]),
        }) {
            Ok(row) => row,
            // OTP must render earlier rows before surfacing this arithmetic error.
            // Never expose the uninitialized tail, even on a failed request.
            Err(ProjectionError::NonFinite) if index > 0 => {
                if !output.realloc(index * 104) {
                    return Err(Error::RaiseAtom("enomem"));
                }
                return Ok((Binary::from_owned(output, env), None, Some(index)));
            }
            Err(error) => return Err(translate(error)),
        };
        // Only optional, nonnegative fields use the -1 sentinel.
        for (slot, x) in row.as_chunks_mut::<8>().0.iter_mut().zip([
            r.storage_used_mb.unwrap_or(-1.),
            r.available_mb.unwrap_or(-1.),
            r.delivered_mb,
            r.overflow_mb.unwrap_or(-1.),
            r.unused_mb,
            r.storage_delta_mb,
            r.storage_margin.unwrap_or(-1.),
            r.downlink_used_mb,
            r.downlink_margin.unwrap_or(-1.),
            r.shortfall_mb.unwrap_or(-1.),
            r.battery_used_wh.unwrap_or(-1.),
            r.state_of_charge.unwrap_or(-1.),
            r.overuse_wh.unwrap_or(-1.),
        ]) {
            slot.copy_from_slice(&x.to_ne_bytes());
        }
    }
    Ok((
        Binary::from_owned(output, env),
        projection.overflow_mb(),
        None,
    ))
}
