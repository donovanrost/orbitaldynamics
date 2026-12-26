// Packed OEM interpolation. All times below are split TAI, independent of
// the civil UTC grid passed to the mean-element kernel.
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};

type Time = (i64, i64);
type Pv = [f64; 6];
type Input<'a> = (
    (Time, Time),
    usize,
    bool,
    Binary<'a>,
    usize,
    Vec<(usize, Binary<'a>)>,
    (Binary<'a>, Binary<'a>, Binary<'a>),
);

fn time(data: &[u8], i: usize) -> Time {
    let row = &data[i * 16..];
    (
        i64::from_be_bytes(row[..8].try_into().unwrap()),
        i64::from_be_bytes(row[8..16].try_into().unwrap()),
    )
}
fn diff(a: Time, b: Time) -> f64 {
    let ds = a.0 as i128 - b.0 as i128;
    if a.1 == b.1 {
        return ds as f64;
    }
    // Subtract before projecting, including femtosecond-scale
    // cancellation at a whole-second boundary.
    let fs = a.1 as i128 - b.1 as i128;
    (ds * super::FS as i128 + fs) as f64 / super::FS as f64
}

struct Arc<'a> {
    start: Time,
    stop: Time,
    n: usize,
    hermite: bool,
    times: Binary<'a>,
    size: usize,
    batches: Vec<(usize, Binary<'a>)>,
    rotation: Binary<'a>,
    start_rotation: Binary<'a>,
    stop_rotation: Binary<'a>,
}
impl<'a> Arc<'a> {
    fn new(
        (
            (start, stop),
            n,
            hermite,
            times,
            size,
            batches,
            (rotation, start_rotation, stop_rotation),
        ): Input<'a>,
        count: usize,
    ) -> NifResult<Self> {
        let rows = times.len() / 16;
        if !(2..=16).contains(&n)
            || rows < n
            || times.len() % 16 != 0
            || size == 0
            || batches.len() != rows.div_ceil(size)
            || !matches!(start_rotation.len(), 0 | 96)
            || !matches!(stop_rotation.len(), 0 | 96)
            || (!rotation.is_empty() && rotation.len() != count * 96)
        {
            return Err(Error::BadArg);
        }
        for (i, (stride, data)) in batches.iter().enumerate() {
            if !matches!(stride, 48 | 72) || data.len() != stride * size.min(rows - i * size) {
                return Err(Error::BadArg);
            }
        }
        Ok(Self {
            start,
            stop,
            n,
            hermite,
            times,
            size,
            batches,
            rotation,
            start_rotation,
            stop_rotation,
        })
    }
    fn pv(&self, i: usize) -> Pv {
        let (stride, data) = &self.batches[i / self.size];
        let row = &data[(i % self.size) * stride..];
        std::array::from_fn(|k| f64::from_be_bytes(row[k * 8..k * 8 + 8].try_into().unwrap()))
    }
    fn sample(&self, t: Time) -> Option<Pv> {
        let count = self.times.len() / 16;
        let mut lo = 0;
        let mut hi = count;
        while lo < hi {
            let mid = (lo + hi) / 2;
            match time(&self.times, mid).cmp(&t) {
                std::cmp::Ordering::Equal => return Some(self.pv(mid)),
                std::cmp::Ordering::Less => lo = mid + 1,
                _ => hi = mid,
            }
        }
        if lo == 0 || lo == count {
            return None;
        }
        let first = lo.saturating_sub(self.n / 2).min(count - self.n);
        let mut nodes = [(0, 0); 16];
        let nodes = &mut nodes[..self.n];
        let mut offsets = [0.; 16];
        for (i, x) in nodes.iter_mut().enumerate() {
            *x = time(&self.times, first + i);
            offsets[i] = diff(t, *x);
        }
        let mut out = self.pv(lo - 1);
        out[3..].fill(0.);
        let origin = out;
        for (i, &a) in nodes.iter().enumerate() {
            let (mut l, mut dl, mut slope) = (1., 0., 0.);
            for (j, &b) in nodes.iter().enumerate() {
                if i == j {
                    continue;
                }
                let inv = 1. / diff(a, b);
                let q = offsets[j] * inv;
                dl = dl * q + l * inv;
                l *= q;
                slope += inv;
            }
            let pv = self.pv(first + i);
            let (pp, pv_weight, vp, vv) = if self.hermite {
                let dt = offsets[i];
                let r = 1. - 2. * dt * slope;
                let w = l * l;
                let dw = 2. * l * dl;
                (r * w, dt * w, r * dw - 2. * slope * w, w + dt * dw)
            } else {
                (l, 0., 0., l)
            };
            for k in 0..3 {
                let p = pv[k] - origin[k];
                let v = pv[k + 3];
                out[k] = out[k] + p * pp + v * pv_weight;
                out[k + 3] = out[k + 3] + p * vp + v * vv;
            }
        }
        Some(out)
    }
    fn at(&self, t: Time, rotation: &[u8]) -> Option<Pv> {
        let mut pv = self.sample(t)?;
        if !self.rotation.is_empty() {
            pv = super::rotate(pv, rotation.get(..96)?);
        }
        pv.iter().all(|x| x.is_finite()).then_some(pv)
    }

    fn grid_state(&self, t: Time, j: usize) -> Option<Pv> {
        let rotation = if self.rotation.is_empty() {
            &[]
        } else {
            &self.rotation[j * 96..]
        };
        self.at(t, rotation)
    }
}

type Vector = (f64, f64, f64);
type State = (Vector, Vector);
type Piece = (f64, State, f64, State);
type Record = (usize, bool, Vec<Piece>);

fn state([x, y, z, u, v, w]: Pv) -> State {
    ((x, y, z), (u, v, w))
}

// Only visit arcs intersecting this step. Grid values are reusable on the
// owning arc, but the earlier limit at a shared right node needs its own PV.
fn crossing(
    arcs: &[Arc],
    j: usize,
    a: Time,
    b: Time,
    left: Option<Pv>,
    right: Option<Pv>,
) -> Record {
    let mut cursor = a;
    let mut complete = true;
    let mut pieces = Vec::new();
    let h = diff(b, a);
    for (i, arc) in arcs.iter().enumerate() {
        let start = a.max(arc.start);
        let stop = b.min(arc.stop);
        if start >= stop {
            continue;
        }
        let u = diff(start, a) / h;
        let v = diff(stop, a) / h;
        let x = if start == a {
            left
        } else {
            arc.at(start, &arc.start_rotation)
        };
        let y = if stop != b {
            arc.at(stop, &arc.stop_rotation)
        } else if i + 1 == arcs.len() {
            right
        } else {
            arc.grid_state(b, j)
        };
        complete &= start == cursor;
        cursor = stop;
        match (x, y) {
            (Some(x), Some(y)) if u < v => pieces.push((u, state(x), v, state(y))),
            _ => complete = false,
        }
    }
    (j - 1, complete && cursor == b, pieces)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn ephemeris<'a>(
    env: Env<'a>,
    inputs: Vec<Input<'a>>,
    grid: Binary<'a>,
) -> NifResult<(Binary<'a>, Binary<'a>, Vec<Record>)> {
    let count = grid.len() / 16;
    if count > super::MAX_SAMPLES || grid.len() % 16 != 0 {
        return Err(Error::BadArg);
    }
    let arcs = inputs
        .into_iter()
        .map(|a| Arc::new(a, count))
        .collect::<NifResult<Vec<_>>>()?;
    let mut states = OwnedBinary::new(count * 48).ok_or(Error::RaiseAtom("enomem"))?;
    let mut codes = OwnedBinary::new(count).ok_or(Error::RaiseAtom("enomem"))?;
    let mut breaks = Vec::new();
    let mut previous = (0, false);
    for j in 0..count {
        let t = time(&grid, j);
        let index = arcs.partition_point(|a| a.start <= t);
        let covered = index != 0 && t <= arcs[index - 1].stop;
        let pv = if covered {
            arcs[index - 1].grid_state(t, j)
        } else {
            None
        };
        if j != 0 && previous != (index, covered) {
            let a = time(&grid, j - 1);
            if a < t {
                let first = previous.0 - usize::from(previous.1);
                let left = (codes.as_slice()[j - 1] == 0).then(|| {
                    let row = &states.as_slice()[(j - 1) * 48..];
                    std::array::from_fn(|k| {
                        f64::from_le_bytes(row[k * 8..k * 8 + 8].try_into().unwrap())
                    })
                });
                breaks.push(crossing(&arcs[first..index], j, a, t, left, pv));
            }
        }
        previous = (index, covered);
        codes.as_mut_slice()[j] = if pv.is_some() {
            0
        } else if covered {
            251
        } else {
            250
        };
        let state = pv.unwrap_or([f64::from_bits(0x7ff8_0000_0000_0000); 6]);
        for (dst, x) in states.as_mut_slice()[j * 48..(j + 1) * 48]
            .chunks_exact_mut(8)
            .zip(state)
        {
            dst.copy_from_slice(&x.to_le_bytes());
        }
    }
    Ok((
        Binary::from_owned(states, env),
        Binary::from_owned(codes, env),
        breaks,
    ))
}
