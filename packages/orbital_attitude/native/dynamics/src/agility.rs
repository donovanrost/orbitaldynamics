//! Decode the existing distributable Elixir model once per search.
use crate::math::{v, Triple, V};
use orbital_attitude_agility::{Caps, Error, Facet, Prepared, Region};
use rustler::{Atom, Encoder, Env, NifResult, Term};

rustler::atoms! { rows, arithmetic_error, scalar }

fn list(term: Term) -> NifResult<rustler::types::list::ListIterator> {
    term.list_length()?;
    term.decode()
}

fn leaf(term: Term, width: usize, data: &mut Vec<V>) -> NifResult<Region> {
    let (tag, terms): (Atom, Term) = term.decode()?;
    if tag != rows() || terms.list_length()? != width {
        return Err(rustler::Error::BadArg);
    }
    // Inertia.new! converts validated tensor entries to floats before
    // Allocation.transform multiplies them into every prepared row.
    let index = data.len() / width;
    for row in list(terms)? {
        data.push(v(row.decode()?));
    }
    Ok(Region::Leaf(index))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn agility_limits<'a>(
    env: Env<'a>,
    regions: Term<'a>,
    caps: Term<'a>,
    axes: Term<'a>,
    rate: Term,
    accel: Term,
) -> NifResult<Term<'a>> {
    // Prepared hardware is binary64. Keep arbitrary-precision caller
    // integers on the BEAM when conversion could round a comparison.
    let (Ok(vmax), Ok(amax)) = (rate.decode::<f64>(), accel.decode::<f64>()) else {
        return Ok(scalar().encode(env));
    };
    const EXACT: f64 = (1_u64 << 53) as f64;
    if (vmax.abs() >= EXACT && rate.is_integer()) || (amax.abs() >= EXACT && accel.is_integer()) {
        return Ok(scalar().encode(env));
    }
    with_model(regions, caps, |model| {
        let mut out = Vec::with_capacity(axes.list_length()?);
        for item in list(axes)? {
            let Ok(triple) = item.decode::<Triple>() else {
                return Ok(scalar().encode(env));
            };
            let axis = v(triple);
            if axis.0.iter().any(|x| x.abs() >= EXACT) {
                let (x, y, z): (Term, Term, Term) = item.decode()?;
                if [x, y, z]
                    .into_iter()
                    .zip(axis.0)
                    .any(|(t, n)| n.abs() >= EXACT && t.is_integer())
                {
                    return Ok(scalar().encode(env));
                }
            }
            match model.limits(axis, vmax, amax) {
                Ok(x) => out.push((x.rate, x.accel, x.rate_binding, x.accel_binding, x.leaf)),
                Err(Error::Arithmetic) => return Ok(arithmetic_error().encode(env)),
                Err(_) => return Err(rustler::Error::BadArg),
            }
        }
        Ok(out.encode(env))
    })
}

pub(crate) fn with_model<T>(
    regions: Term,
    caps: Term,
    run: impl FnOnce(Prepared) -> NifResult<T>,
) -> NifResult<T> {
    let caps = list(caps)?
        .map(|item| {
            let (plus, minus, motor, _, _): (f64, f64, f64, Term, Term) = item.decode()?;
            Ok(Caps { plus, minus, motor })
        })
        .collect::<NifResult<Vec<_>>>()?;
    let width = caps.len();
    if width == 0 {
        return Err(rustler::Error::BadArg);
    }
    let (mut data, mut fan, mut planar) = (Vec::new(), Vec::new(), Vec::new());
    if regions.is_list() {
        if regions.list_length()? == 0 {
            return Err(rustler::Error::BadArg);
        }
        for entry in list(regions)? {
            let (g, r): (Triple, Term) = entry.decode()?;
            let region = if r.is_list() {
                let start = planar.len();
                for child in list(r)? {
                    let (g, r): (Triple, Term) = child.decode()?;
                    planar.push(Facet {
                        gauge: v(g),
                        region: leaf(r, width, &mut data)?,
                    });
                }
                Region::Planar {
                    start,
                    end: planar.len(),
                }
            } else {
                leaf(r, width, &mut data)?
            };
            fan.push(Facet {
                gauge: v(g),
                region,
            });
        }
    } else {
        leaf(regions, width, &mut data)?;
    }
    let model = Prepared::new(&caps, &data, &fan, &planar).map_err(|_| rustler::Error::BadArg)?;
    run(model)
}
