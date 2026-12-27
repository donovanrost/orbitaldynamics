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
            if b.is_finite() && b > 0. {
                let (min, l) = model.field.trace(p, vector).unwrap_or_default();
                (vector, b, min, l, b * l.powi(3) / 31165.3)
            } else {
                ([0.; 3], 0., 0., 0., 0.)
            }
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
// Row-major integration keeps the two packed arrays contiguous. Coverage
// uses the identical endpoint weights, including short final intervals.
type Bin = (f64, f64, Vec<f64>, Vec<f64>);
#[rustler::nif(schedule = "DirtyCpu")]
fn integrate(
    times: Vec<f64>,
    integral: Binary,
    differential: Binary,
    flags: Binary,
    spatial: Binary,
    columns: usize,
) -> NifResult<Vec<Bin>> {
    let n = times.len();
    let cells = n.checked_mul(columns).ok_or(Error::BadArg)?;
    if n < 2
        || columns == 0
        || cells > 10_000_000
        || spatial.len() != n
        || integral.len() != 8 * cells
        || differential.len() != 8 * cells
        || flags.len() != cells
        || times.windows(2).any(|w| w[1] <= w[0])
    {
        return Err(Error::BadArg);
    }
    let mut bins = vec![(0., 0., [0.; 4], [0.; 5]); columns];
    let read =
        |data: &[u8], k: usize| f64::from_le_bytes(data[k * 8..k * 8 + 8].try_into().unwrap());
    for i in 0..n {
        let weight = (times[(i + 1).min(n - 1)] - times[i.saturating_sub(1)]) * 0.5;
        let status = spatial[i] as usize;
        if status > 2 {
            return Err(Error::BadArg);
        }
        for (j, bin) in bins.iter_mut().enumerate() {
            let k = i * columns + j;
            // 0 valid, 1 outside L range, 2 failed trace, 3 below map,
            // 4 missing secant endpoint with a valid integral at E.
            let a = if status == 0 && flags[k] & 1 != 0 {
                3
            } else {
                status
            };
            let d = if a == 0 && flags[k] & 2 != 0 { 4 } else { a };
            bin.0 += weight * read(&integral, k);
            bin.1 += weight * read(&differential, k);
            bin.2[a] += weight;
            bin.3[d] += weight;
        }
    }
    Ok(bins
        .into_iter()
        .map(|(a, d, ca, cd)| (a, d, ca.to_vec(), cd.to_vec()))
        .collect())
}
rustler::init!("Elixir.Orbital.Radiation.Native");
