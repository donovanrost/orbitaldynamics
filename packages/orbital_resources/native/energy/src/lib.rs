use orbital_resources_energy::{Battery, Error as EnergyError};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};

fn translate(error: EnergyError) -> Error {
    match error {
        EnergyError::NonFinite => Error::RaiseAtom("badarith"),
        _ => Error::BadArg,
    }
}

#[rustler::nif]
fn series<'a>(
    env: Env<'a>,
    initial: f64,
    capacity: f64,
    deltas: Binary<'a>,
) -> NifResult<Binary<'a>> {
    if deltas.len() > 256 * 8 {
        return Err(Error::BadArg);
    }
    apply(env, initial, capacity, deltas)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn series_dirty<'a>(
    env: Env<'a>,
    initial: f64,
    capacity: f64,
    deltas: Binary<'a>,
) -> NifResult<Binary<'a>> {
    apply(env, initial, capacity, deltas)
}

fn apply<'a>(
    env: Env<'a>,
    initial: f64,
    capacity: f64,
    deltas: Binary<'a>,
) -> NifResult<Binary<'a>> {
    let mut battery = Battery::new(initial, capacity).map_err(translate)?;
    let (values, tail) = deltas.as_slice().as_chunks::<8>();
    if !tail.is_empty() {
        return Err(Error::BadArg);
    }
    let size = values.len().checked_mul(40).ok_or(Error::BadArg)?;
    let mut output = OwnedBinary::new(size).ok_or(Error::RaiseAtom("enomem"))?;
    for (value, row) in values
        .iter()
        .zip(output.as_mut_slice().as_chunks_mut::<40>().0)
    {
        let b = battery
            .advance(f64::from_ne_bytes(*value))
            .map_err(translate)?;
        for (slot, x) in row.as_chunks_mut::<8>().0.iter_mut().zip([
            b.unconstrained_wh,
            b.depletion_wh,
            b.overflow_wh,
            b.remaining_wh,
            b.charge_fraction,
        ]) {
            slot.copy_from_slice(&x.to_ne_bytes());
        }
    }
    Ok(Binary::from_owned(output, env))
}
rustler::init!("Elixir.Orbital.Resources.ResourceStateTrace.Energy.Native");
