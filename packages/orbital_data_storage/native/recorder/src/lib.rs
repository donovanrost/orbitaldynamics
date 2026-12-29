mod ledger;
use orbital_data_storage_recorder::{Change, Error as RecorderError, RecorderMb};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};

fn translate(error: RecorderError) -> Error {
    match error {
        RecorderError::NonFinite => Error::RaiseAtom("badarith"),
        _ => Error::BadArg,
    }
}

// Bound normal scheduler occupancy even for direct calls to the binding.
#[rustler::nif]
fn series<'a>(
    env: Env<'a>,
    initial: f64,
    capacity: f64,
    changes: Binary<'a>,
) -> NifResult<Binary<'a>> {
    if changes.len() > 256 * 16 {
        return Err(Error::BadArg);
    }
    apply(env, initial, capacity, changes)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn series_dirty<'a>(
    env: Env<'a>,
    initial: f64,
    capacity: f64,
    changes: Binary<'a>,
) -> NifResult<Binary<'a>> {
    apply(env, initial, capacity, changes)
}

// Input pairs are produced/offered bits. Output columns are decimal MB.
fn apply<'a>(
    env: Env<'a>,
    initial: f64,
    capacity: f64,
    changes: Binary<'a>,
) -> NifResult<Binary<'a>> {
    let mut recorder = RecorderMb::new(initial, capacity).map_err(translate)?;
    let (pairs, tail) = changes.as_slice().as_chunks::<16>();
    if !tail.is_empty() {
        return Err(Error::BadArg);
    }
    let size = pairs.len().checked_mul(32).ok_or(Error::BadArg)?;
    let mut output = OwnedBinary::new(size).ok_or(Error::RaiseAtom("enomem"))?;
    let (rows, _) = output.as_mut_slice().as_chunks_mut::<32>();
    for (pair, row) in pairs.iter().zip(rows) {
        let (produced, offered) = pair.split_at(8);
        let change = Change {
            produced_bit: f64::from_ne_bytes(produced.try_into().unwrap()),
            offered_bit: f64::from_ne_bytes(offered.try_into().unwrap()),
        };
        let b = recorder.advance(change).map_err(translate)?;
        let (fields, _) = row.as_chunks_mut::<8>();
        for (slot, value) in fields
            .iter_mut()
            .zip([b.fill, b.delivered, b.overflow, b.empty])
        {
            *slot = value.to_ne_bytes();
        }
    }
    Ok(Binary::from_owned(output, env))
}

rustler::init!("Elixir.Orbital.DataStorage.Native");
