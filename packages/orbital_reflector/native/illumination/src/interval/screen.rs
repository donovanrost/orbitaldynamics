use orbital_trajectory::{rotate, Source};
use orbital_trajectory_nif::{decode, Handle};
// Fused fixed-frame enclosures for the reference sampler's single-anchor
// cadence. The horizon index uses the full day, certificates use request time.
use super::{Block, INTERIOR, INTERIOR_WITH_HISTORY};
use crate::{dot, norm, read, scale, sub, V};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};
struct Cell {
    t: f64,
    end: f64,
    center: V,
    reach: f64,
    classifier: Block,
    mid: V,
    extent: f64,
}
fn add(a: V, b: V) -> V {
    std::array::from_fn(|i| a[i] + b[i])
}
fn cross(a: V, b: V) -> V {
    [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ]
}
fn pos(a: [f64; 7]) -> V {
    [a[1], a[2], a[3]]
}
fn vel(a: [f64; 7]) -> V {
    [a[4], a[5], a[6]]
}
fn numbers(dst: &mut Vec<u8>, values: &[f64]) {
    for v in values {
        dst.extend(v.to_be_bytes())
    }
}
struct Screen<'a> {
    src: &'a Source<'a>,
    omega: f64,
    rate: f64,
    acc: f64,
    radius: f64,
    lookback: f64,
}
#[derive(Clone, Copy)]
struct Frame {
    rotation: [V; 3],
    sun: V,
}
impl Screen<'_> {
    fn frame(&self, t: f64) -> Option<Frame> {
        Some(Frame {
            rotation: self.src.orientation(t)?,
            sun: self.src.sun_at(t)?,
        })
    }

    fn enclosure(
        &self,
        frame: Frame,
        left: f64,
        right: f64,
        p: V,
        d: f64,
        out: &mut Vec<u8>,
    ) -> (V, f64) {
        let h = right - left;
        let Frame { rotation: m, sun } = frame;
        let center = rotate(m, p);
        let reach = d + norm(p) * self.omega * h + 1e-6;
        let drift = self.rate * h + 1e-12;
        let displacement = d + norm(p) * drift + 1e-6;
        let dark =
            dot(p, sun) + displacement < 0. && norm(cross(p, sun)) + displacement < self.radius;
        numbers(out, &[left, right]);
        numbers(out, &center);
        numbers(out, &[reach]);
        numbers(out, &rotate(m, sun));
        numbers(out, &[drift + self.omega * h]);
        out.push(dark as u8);
        (center, reach)
    }
    fn cell(&self, i: usize, out: &mut Vec<u8>) -> Option<Cell> {
        let a = self.src.anchor(i)?;
        let b = self.src.anchor(i + 1)?;
        let (t, end) = (a[0], b[0]);
        let h = end - t;
        let (p, v, r) = (pos(a), vel(a), pos(b));
        let speed = norm(v);
        if h > 60. || norm(p) - h * (speed + h * self.acc) - 1e-6 <= self.radius {
            return None;
        }
        let c = scale(add(p, r), 0.5);
        let x = sub(p, c);
        let line = norm(x).max(norm(add(x, scale(v, h))));
        let d = norm(sub(r, c)).max(line + 0.5 * self.acc * h * h + 1e-6);
        // The whole cell starts with its first quarter. The classifier
        // uses the same midpoint as the start of the third quarter.
        let start = self.frame(t)?;
        let middle = self.frame(t + h / 2.)?;
        let (center, reach) = self.enclosure(start, t, end, c, d, out);
        for j in 0..4 {
            let left = t + h * j as f64 / 4.;
            let right = if j == 3 {
                end
            } else {
                t + h * (j + 1) as f64 / 4.
            };
            let (u, w) = (left - t, right - t);
            let point = add(p, scale(v, (u + w) / 2.));
            let mut length = speed * (w - u) / 2. + self.acc * w * w / 2. + 1e-6;
            if j == 3 {
                length = length.max(norm(sub(r, point)) + 1e-6)
            }
            let frame = match j {
                0 => start,
                2 => middle,
                _ => self.frame(left)?,
            };
            self.enclosure(frame, left, right, point, length, out);
        }
        let m = middle.rotation;
        let sun = rotate(m, middle.sun);
        let mut params = [0.; 19];
        params[..3].copy_from_slice(&rotate(m, p));
        params[3..6].copy_from_slice(&rotate(m, v));
        params[6..9].copy_from_slice(&rotate(m, r));
        params[9..12].copy_from_slice(&sun);
        params[13..].copy_from_slice(&[
            h,
            self.omega,
            self.rate,
            self.acc,
            self.radius,
            self.lookback,
        ]);
        let mut classifier = Block::new(params)?;
        if i > 0 {
            let prev = self.src.anchor(i - 1)?;
            let dt = t - prev[0];
            let pv = vel(prev);
            let pp = pos(prev);
            if dt >= self.lookback
                && norm(pp) - dt * (norm(pv) + dt * self.acc) > self.radius + 1e-6
            {
                let join = norm(sub(add(pp, scale(pv, dt)), p));
                classifier.history_error =
                    Some(self.acc * dt * dt / 2. + join + self.lookback * norm(sub(pv, v)) + 1e-6);
            }
        }
        let mid = add(p, scale(v, h / 2.));
        let extent = (speed * h / 2. + self.acc * h * h / 2.).max(norm(sub(mid, r)))
            + norm(mid) * self.omega * h / 2.
            + 1e-5;
        Some(Cell {
            t,
            end,
            center,
            reach,
            classifier,
            mid: rotate(m, mid),
            extent,
        })
    }
}
fn emit(buf: &mut Vec<u8>, index: usize, a: f64, b: f64) {
    buf.extend((index as u32).to_be_bytes());
    numbers(buf, &[a, b]);
}
fn binary<'a>(env: Env<'a>, v: &[u8]) -> NifResult<Binary<'a>> {
    let mut out = OwnedBinary::new(v.len()).ok_or(Error::BadArg)?;
    out.copy_from_slice(v);
    Ok(out.release(env))
}
type Output<'a> = (Binary<'a>, Binary<'a>, Binary<'a>);
#[rustler::nif(schedule = "DirtyCpu")]
fn screen<'a>(
    env: Env<'a>,
    src: Handle<'a>,
    params: Binary<'a>,
    sites: Binary<'a>,
    first: usize,
) -> NifResult<Option<Output<'a>>> {
    let src = decode(src)?;
    if params.len() != 40
        || !sites.len().is_multiple_of(136)
        || sites.len() > 4096 * 136
        || first >= src.anchor_count() - 1
    {
        return Err(Error::BadArg);
    }
    let s = Screen {
        src: &src,
        omega: read(&params, 0),
        rate: read(&params, 1),
        acc: read(&params, 2),
        radius: read(&params, 3),
        lookback: read(&params, 4),
    };
    let mut levels = vec![];
    let mut hits = vec![];
    let mut certs = vec![];
    let Some(cells) = (first..(first + 128).min(src.anchor_count() - 1))
        .map(|i| s.cell(i, &mut levels))
        .collect::<Option<Vec<_>>>()
    else {
        return Ok(None);
    };
    let mut runs = Vec::with_capacity(16);
    for (i, row) in sites.as_chunks::<136>().0.iter().enumerate() {
        let site = std::array::from_fn(|j| read(row, j));
        let up = [site[0], site[1], site[2]];
        let offset = dot(up, [site[12], site[13], site[14]]) - 1e-8;
        let (a, b) = (read(row, 15), read(row, 16));
        let mut hit = None;
        for cell in &cells {
            if dot(cell.center, up) + cell.reach >= offset {
                hit.get_or_insert(cell.t);
            } else if let Some(start) = hit.take() {
                emit(&mut hits, i, start, cell.t)
            }
            if cell.end < a || cell.t > b || dot(cell.mid, up) + cell.extent < offset {
                continue;
            }
            runs.clear();
            cell.classifier.runs(site, 0, 16, &mut runs);
            let mut left = cell.t;
            for &[last, flag, _] in &runs {
                let right = cell.t + (cell.end - cell.t) * f64::from(last) / 16.;
                if flag == INTERIOR || flag == INTERIOR_WITH_HISTORY {
                    let start = if flag == INTERIOR {
                        left.max(cell.t + s.lookback)
                    } else {
                        left
                    };
                    if start < right {
                        emit(&mut certs, i, start, right)
                    }
                }
                left = right;
            }
            if certs.len() > 2_000_000 {
                return Ok(None);
            }
        }
        if let Some(start) = hit {
            emit(&mut hits, i, start, cells.last().unwrap().end)
        }
    }
    Ok(Some((
        binary(env, &levels)?,
        binary(env, &hits)?,
        binary(env, &certs)?,
    )))
}
