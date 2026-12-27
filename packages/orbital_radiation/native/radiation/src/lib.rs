mod dose;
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

type Coordinates = (field::Point, f64, f64, f64, f64);
fn trace(field: &Field, [x, y, z]: field::Point) -> NifResult<Coordinates> {
    let p = [x, y, z].map(|v| v / 6371.2);
    let vector = field.at(p);
    let b = norm(vector);
    if b.is_finite() && b > 0. {
        let (min, l) = field.trace(p, vector).unwrap_or_default();
        let ratio = b * l.powi(3) / 31165.3;
        if ![vector[0], vector[1], vector[2], b, min, l, ratio]
            .iter()
            .all(|x| x.is_finite())
        {
            return Err(Error::BadArg);
        }
        Ok((vector, b, min, l, ratio))
    } else {
        Ok(([0.; 3], 0., 0., 0., 0.))
    }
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
            trace(&model.field, [x, y, z])?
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
        spatial[row] = model.map.sample(&grid, l, ratio, |a, d, f, _| {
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
    let mut bins = vec![Accumulator::default(); columns];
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
            bin.add(
                weight,
                read(&integral, k),
                read(&differential, k),
                flags[k],
                status,
            );
        }
    }
    Ok(bins.into_iter().map(Accumulator::finish).collect())
}

#[derive(Default, Clone)]
struct Accumulator(f64, f64, [f64; 4], [f64; 5]);
impl Accumulator {
    fn add(&mut self, w: f64, a: f64, d: f64, flags: u8, status: usize) {
        // 0 valid, 1 outside L range, 2 failed trace, 3 below map,
        // 4 missing secant endpoint with a valid integral at E.
        let ia = if status == 0 && flags & 1 != 0 {
            3
        } else {
            status
        };
        let id = if ia == 0 && flags & 2 != 0 { 4 } else { ia };
        self.0 += w * a;
        self.1 += w * d;
        self.2[ia] += w;
        self.3[id] += w;
    }
    fn finish(self) -> Bin {
        (self.0, self.1, self.2.to_vec(), self.3.to_vec())
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn paired_fluence(
    a: ResourceArc<Model>,
    b: ResourceArc<Model>,
    positions: Vec<(f64, f64, f64)>,
    times: Vec<f64>,
    ea: Vec<f64>,
    eb: Vec<f64>,
) -> NifResult<(Vec<Bin>, Vec<Bin>)> {
    // The caller includes one neighboring time on either side. Endpoints
    // repeat only at mission boundaries. Each state is traced exactly once.
    if positions.len() > 4096
        || times.len() != positions.len() + 2
        || ea.len() + eb.len() > 4096
        || times.windows(2).any(|p| p[0] > p[1])
    {
        return Err(Error::BadArg);
    }
    let ga = a.map.grid(&ea).ok_or(Error::BadArg)?;
    let gb = b.map.grid(&eb).ok_or(Error::BadArg)?;
    let mut sa = vec![Accumulator::default(); ea.len()];
    let mut sb = vec![Accumulator::default(); eb.len()];
    let shared = a.field == b.field;
    for ((x, y, z), t) in positions.into_iter().zip(times.windows(3)) {
        let point = [x, y, z];
        let weight = (t[2] - t[0]) * 0.5;
        let ca = trace(&a.field, point)?;
        let cb = if shared { ca } else { trace(&b.field, point)? };
        for (model, grid, bins, c) in [(&a, &ga, &mut sa, ca), (&b, &gb, &mut sb, cb)] {
            let mut j = 0;
            model.map.sample(grid, c.3, c.4, |v, d, f, status| {
                bins[j].add(weight, v, d, f, status as usize);
                j += 1;
            });
        }
    }
    Ok((
        sa.into_iter().map(Accumulator::finish).collect(),
        sb.into_iter().map(Accumulator::finish).collect(),
    ))
}
rustler::init!("Elixir.Orbital.Radiation.Native");
