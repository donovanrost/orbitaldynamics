mod field;
mod map;

use field::{norm, Field};
use map::Map;
use rustler::{Binary, Env, Error, NewBinary, NifResult, ResourceArc};

struct Model {
    field: Field,
    map: Map,
}
#[rustler::resource_impl]
impl rustler::Resource for Model {}

#[rustler::nif(schedule = "DirtyCpu")]
fn prepare(map: Binary, field: Binary, id: u32, epoch: u32) -> NifResult<ResourceArc<Model>> {
    if map.len() > 1_000_000 || field.len() > 100_000 {
        return Err(Error::BadArg);
    }
    let map = Map::parse(
        std::str::from_utf8(&map).map_err(|_| Error::BadArg)?,
        id,
        epoch,
    )
    .ok_or(Error::BadArg)?;
    let field = Field::parse(
        std::str::from_utf8(&field).map_err(|_| Error::BadArg)?,
        id == 2 && epoch == 1970,
    )
    .ok_or(Error::BadArg)?;
    Ok(ResourceArc::new(Model { field, map }))
}

type Output<'a> = (Binary<'a>, Binary<'a>, Binary<'a>, Binary<'a>, Binary<'a>);
fn put(data: &mut [u8], index: usize, value: f64) {
    data[8 * index..8 * index + 8].copy_from_slice(&value.to_le_bytes());
}

#[rustler::nif(schedule = "DirtyCpu")]
fn evaluate<'a>(
    env: Env<'a>,
    model: ResourceArc<Model>,
    positions: Vec<(f64, f64, f64)>,
    lookup: bool,
    energies: Vec<f64>,
) -> NifResult<Output<'a>> {
    let n = positions.len();
    let cells = n.checked_mul(energies.len()).ok_or(Error::BadArg)?;
    if n > 1_000_000 || cells > 10_000_000 {
        return Err(Error::BadArg);
    }
    let grid = model.map.grid(&energies).ok_or(Error::BadArg)?;
    let mut integral = NewBinary::new(env, cells * 8);
    let mut differential = NewBinary::new(env, cells * 8);
    let mut flags = NewBinary::new(env, cells);
    let mut spatial = NewBinary::new(env, n);
    let mut coordinates = NewBinary::new(env, n * 56);
    let mut index = 0;
    for (row, (x, y, z)) in positions.into_iter().enumerate() {
        let (vector, b, min, l, ratio) = if lookup {
            ([0.; 3], 0., 0., x, y)
        } else {
            let p = [x, y, z].map(|v| v / 6371.2);
            let vector = model.field.at(p);
            let b = norm(vector);
            let (min, l) = model.field.trace(p, vector).unwrap_or_default();
            (vector, b, min, l, b * l.powi(3) / 31165.3)
        };
        for (k, value) in [vector[0], vector[1], vector[2], b, min, l, ratio]
            .into_iter()
            .enumerate()
        {
            if !value.is_finite() {
                return Err(Error::BadArg);
            }
            put(&mut coordinates, 7 * row + k, value);
        }
        spatial[row] = model.map.sample(&grid, l, ratio, |a, d, f| {
            put(&mut integral, index, a);
            put(&mut differential, index, d);
            flags[index] = f;
            index += 1;
        });
    }
    Ok((
        integral.into(),
        differential.into(),
        flags.into(),
        spatial.into(),
        coordinates.into(),
    ))
}
rustler::init!("Elixir.Orbital.Radiation.Native");
