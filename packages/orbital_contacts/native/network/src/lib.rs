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

#[derive(Clone, Copy)]
struct Segment {
    start: f64,
    end: f64,
    rate: f64,
    light: f64,
}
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
    let mut j = 0;
    for (i, (start, end, rate)) in rows.into_iter().enumerate() {
        if start < value(&times, 0) || end > value(&times, n - 1) {
            return Err(Error::BadArg);
        }
        while j + 1 < n && value(&times, j + 1) <= start {
            j += 1
        }
        let mut maximum = value(&light, j);
        while j + 1 < n && value(&times, j) < end {
            j += 1;
            maximum = maximum.max(value(&light, j));
        }
        j = j.saturating_sub(1);
        for (dst, v) in cols.iter_mut().zip([start, end, rate, maximum]) {
            dst[8 * i..8 * i + 8].copy_from_slice(&v.to_ne_bytes());
        }
    }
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
    let mut last = f64::NEG_INFINITY;
    (0..n)
        .map(|i| {
            let [start, end, rate, light] = [a, b, c, d].map(|x| value(&x, i));
            if ![start, end, rate, light].into_iter().all(f64::is_finite)
                || start < last
                || start >= end
                || rate <= 0.
                || light < 0.
            {
                return Err(Error::BadArg);
            }
            last = end;
            Ok(Segment {
                start,
                end,
                rate,
                light,
            })
        })
        .collect()
}

struct Support {
    start: f64,
    end: f64,
    resolved: bool,
}

struct Link {
    support: Vec<Support>,
    nodes: [usize; 2],
    rf: bool,
    available: [Vec<Segment>; 2],
    assigned: [Vec<Segment>; 2],
}
struct Plan {
    links: Vec<Link>,
    outgoing: Vec<Vec<(usize, usize)>>,
    events: Vec<(Key, u8, usize)>,
}
#[rustler::resource_impl]
impl rustler::Resource for Plan {}

#[rustler::nif(schedule = "DirtyCpu")]
fn timeline(plan: ResourceArc<Plan>, offset: usize, size: usize) -> Vec<(f64, u8, usize)> {
    plan.events
        .iter()
        .skip(offset)
        .take(size)
        .map(|&(t, e, i)| (t.0, e, i))
        .collect()
}

#[rustler::nif(schedule = "DirtyCpu")]
fn assigned(
    plan: ResourceArc<Plan>,
    index: usize,
    dir: usize,
) -> NifResult<Vec<(f64, f64, f64, f64)>> {
    let rows = plan
        .links
        .get(index)
        .and_then(|l| l.assigned.get(dir))
        .ok_or(Error::BadArg)?;
    Ok(rows
        .iter()
        .map(|s| (s.start, s.end, s.rate, s.light))
        .collect())
}
rustler::init!("Elixir.Orbital.Contacts.Network.Native");
