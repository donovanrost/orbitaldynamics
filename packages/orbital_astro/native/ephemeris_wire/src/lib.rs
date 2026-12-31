//! Decode the existing immutable Ephemeris term, without parsing SPK or
//! changing the prepared data that participates in the ground digest.
use orbital_astro_ephemeris::{Axes, Grid, Metadata, Output, Piece, Record, Source, V};
use rustler::{types::tuple::get_tuple, Atom, Binary, Error, ListIterator, NifResult, Term};

rustler::atoms! { target, observer, axes, outputs, identity, lo, hi, pieces, icrf, eci_j2000, position, state }

fn coefficients(bytes: Binary) -> NifResult<Vec<V>> {
    let (terms, tail) = bytes.as_chunks::<24>();
    if !tail.is_empty() {
        return Err(Error::BadArg);
    }
    Ok(terms
        .iter()
        .map(|xyz| {
            std::array::from_fn(|i| f64::from_le_bytes(xyz[8 * i..8 * i + 8].try_into().unwrap()))
        })
        .collect())
}

fn record(term: Term) -> NifResult<Record> {
    let (mid, radius, p, v): (f64, f64, Binary, Binary) = term.decode()?;
    Ok(Record {
        mid,
        radius,
        position: coefficients(p)?,
        velocity: if v.is_empty() {
            None
        } else {
            Some(coefficients(v)?)
        },
    })
}
fn grid(term: Term) -> NifResult<Grid> {
    let (init, step, first, rows): (f64, f64, i64, Term) = term.decode()?;
    Ok(Grid {
        init,
        step,
        first,
        records: get_tuple(rows)?
            .into_iter()
            .map(record)
            .collect::<NifResult<_>>()?,
    })
}
fn piece(term: Term) -> NifResult<Piece> {
    let (lo, hi, include_lo, include_hi, chain): (f64, f64, bool, bool, ListIterator) =
        term.decode()?;
    Ok(Piece {
        lo,
        hi,
        include_lo,
        include_hi,
        chain: chain.map(grid).collect::<NifResult<_>>()?,
    })
}

pub fn source(term: Term) -> NifResult<Source> {
    let frame = term.map_get(axes())?.decode::<Atom>()?;
    let kind = term.map_get(outputs())?.decode::<Atom>()?;
    let metadata = Metadata {
        target: term.map_get(target())?.decode()?,
        observer: term.map_get(observer())?.decode()?,
        identity: term.map_get(identity())?.decode()?,
        lo: term.map_get(lo())?.decode()?,
        hi: term.map_get(hi())?.decode()?,
        axes: if frame == icrf() {
            Axes::Icrf
        } else if frame == eci_j2000() {
            Axes::Eme2000
        } else {
            return Err(Error::BadArg);
        },
        output: if kind == position() {
            Output::Position
        } else if kind == state() {
            Output::State
        } else {
            return Err(Error::BadArg);
        },
    };
    let spans = term
        .map_get(pieces())?
        .decode::<ListIterator>()?
        .map(piece)
        .collect::<NifResult<_>>()?;
    Source::new(metadata, spans).map_err(|_| Error::BadArg)
}
