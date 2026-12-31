mod assignment;
mod delivery;
mod routing;
use rustler::{Binary, Env, Error, NifResult, OwnedBinary, ResourceArc};
use std::cmp::Ordering;

#[derive(Clone, Copy, PartialEq, Default)]
struct Key(f64);
impl Eq for Key {}
impl PartialOrd for Key {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for Key {
    fn cmp(&self, other: &Self) -> Ordering {
        self.0.partial_cmp(&other.0).expect("finite key")
    }
}

use network::{Direction, Segment};
use orbital_contacts_network as network;
fn bad_arg(_: network::Error) -> Error {
    Error::BadArg
}
struct Plan(network::Plan);
type Columns<'a> = (Binary<'a>, Binary<'a>, Binary<'a>, Binary<'a>);
fn value(data: &[u8], i: usize) -> f64 {
    f64::from_ne_bytes(data[8 * i..8 * i + 8].try_into().unwrap())
}

// Linear-time merge of rate intervals with the geometry grid. Include the
// bracketing samples on both sides of each off-grid boundary.
#[rustler::nif(schedule = "DirtyCpu")]
fn pack<'a>(
    env: Env<'a>,
    rows: Vec<(f64, f64, f64)>,
    times: Binary,
    light: Binary,
) -> NifResult<Columns<'a>> {
    let n = times.len() / 8;
    if n == 0 || times.len() != n * 8 || light.len() != times.len() {
        return Err(Error::BadArg);
    }
    let alloc = || OwnedBinary::new(rows.len() * 8).ok_or(Error::BadArg);
    let mut cols = [alloc()?, alloc()?, alloc()?, alloc()?];

    let mut i = 0;
    network::merge_ordered(
        &rows,
        n,
        |j| value(&times, j),
        |j| value(&light, j),
        |s| {
            for (dst, v) in cols
                .iter_mut()
                .zip([s.start_s, s.end_s, s.rate_bps, s.light_s])
            {
                dst[8 * i..8 * i + 8].copy_from_slice(&v.to_ne_bytes());
            }
            i += 1;
        },
    )
    .map_err(bad_arg)?;
    let [a, b, c, d] = cols;
    Ok((
        a.release(env),
        b.release(env),
        c.release(env),
        d.release(env),
    ))
}

fn segments((a, b, c, d): Columns) -> NifResult<Vec<Segment>> {
    let n = a.len() / 8;
    if [a, b, c, d].iter().any(|x| x.len() != 8 * n) {
        return Err(Error::BadArg);
    }

    Ok((0..n)
        .map(|i| Segment {
            start_s: value(&a, i),
            end_s: value(&b, i),
            rate_bps: value(&c, i),
            light_s: value(&d, i),
        })
        .collect())
}
#[rustler::resource_impl]
impl rustler::Resource for Plan {}

#[rustler::nif(schedule = "DirtyCpu")]
fn timeline(plan: ResourceArc<Plan>, offset: usize, size: usize) -> Vec<(f64, u8, usize)> {
    plan.0
        .events()
        .iter()
        .skip(offset)
        .take(size)
        .map(|event| (event.time_s, event.kind as u8, event.link))
        .collect()
}

#[rustler::nif(schedule = "DirtyCpu")]
fn assigned(
    plan: ResourceArc<Plan>,
    index: usize,
    dir: usize,
) -> NifResult<Vec<(f64, f64, f64, f64)>> {
    let rows = plan
        .0
        .links()
        .get(index)
        .and_then(|l| Direction::BOTH.get(dir).map(|&d| l.assigned(d)))
        .ok_or(Error::BadArg)?;
    Ok(rows
        .iter()
        .map(|s| (s.start_s, s.end_s, s.rate_bps, s.light_s))
        .collect())
}
rustler::init!("Elixir.Orbital.Contacts.Network.Native");
