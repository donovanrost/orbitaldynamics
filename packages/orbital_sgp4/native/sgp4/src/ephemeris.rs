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
    Binary<'a>,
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
}
impl<'a> Arc<'a> {
    fn new(
        ((start, stop), n, hermite, times, size, batches, rotation): Input<'a>,
        count: usize,
    ) -> NifResult<Self> {
        let rows = times.len() / 16;
        if !(2..=16).contains(&n)
            || rows < n
            || times.len() % 16 != 0
            || size == 0
            || batches.len() != rows.div_ceil(size)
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
}

// Keep the previous segment index across time tiles so a break exactly at
// a tile edge survives. Zero denotes an uncovered or failed sample.
#[rustler::nif(schedule = "DirtyCpu")]
fn ephemeris<'a>(
    env: Env<'a>,
    inputs: Vec<Input<'a>>,
    grid: Binary<'a>,
    previous: usize,
) -> NifResult<(Binary<'a>, Binary<'a>, Vec<isize>, usize)> {
    let mut previous = previous;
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
    for j in 0..count {
        let t = time(&grid, j);
        let index = arcs.partition_point(|a| a.start <= t);
        let mut code = 250;
        let mut state = [f64::from_bits(0x7ff8_0000_0000_0000); 6];
        if index != 0 && t <= arcs[index - 1].stop {
            let arc = &arcs[index - 1];
            code = 251;
            if let Some(mut pv) = arc.sample(t) {
                if !arc.rotation.is_empty() {
                    pv = super::rotate(pv, &arc.rotation[j * 96..]);
                }
                if pv.iter().all(|x| x.is_finite()) {
                    state = pv;
                    code = 0;
                    if previous != 0 && previous != index {
                        breaks.push(j as isize - 1);
                    }
                }
            }
        }
        previous = if code == 0 { index } else { 0 };
        codes.as_mut_slice()[j] = code;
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
        previous,
    ))
}
