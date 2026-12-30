//! Full-day horizon index and request-local certificates, at most 128 cells.
use super::{
    Block,
    Class::{Interior, InteriorWithHistory},
    Run, Site,
};
use crate::{dot, norm, scale, sub, V};
use orbital_trajectory::{rotate, Source};
pub struct Enclosure {
    pub start_s: f64,
    pub end_s: f64,
    pub center_km: V,
    pub reach_km: f64,
    pub fixed_sun: V,
    pub drift_rad: f64,
    pub dark: bool,
}
pub struct Interval {
    pub index: usize,
    pub start_s: f64,
    pub end_s: f64,
}
pub struct Report {
    pub levels: Vec<Enclosure>,
    pub hits: Vec<Interval>,
    pub certificates: Vec<Interval>,
}
pub struct Request {
    pub site: Site,
    pub start_s: f64,
    pub end_s: f64,
}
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
pub struct Screen<'a> {
    pub source: &'a Source<'a>,
    pub omega_rad_s: f64,
    pub sun_rate_rad_s: f64,
    pub acceleration_km_s2: f64,
    pub radius_km: f64,
    pub lookback_s: f64,
}
#[derive(Clone, Copy)]
struct Frame {
    rotation: [V; 3],
    sun: V,
}
impl Screen<'_> {
    fn frame(&self, t: f64) -> Option<Frame> {
        Some(Frame {
            rotation: self.source.orientation(t).ok()?,
            sun: self.source.sun_at(t).ok()?,
        })
    }

    fn enclosure(
        &self,
        frame: Frame,
        left: f64,
        right: f64,
        p: V,
        d: f64,
        out: &mut Vec<Enclosure>,
    ) -> (V, f64) {
        let h = right - left;
        let Frame { rotation: m, sun } = frame;
        let center = rotate(m, p);
        let reach = d + norm(p) * self.omega_rad_s * h + 1e-6;
        let drift = self.sun_rate_rad_s * h + 1e-12;
        let displacement = d + norm(p) * drift + 1e-6;
        let dark =
            dot(p, sun) + displacement < 0. && norm(cross(p, sun)) + displacement < self.radius_km;
        out.push(Enclosure {
            start_s: left,
            end_s: right,
            center_km: center,
            reach_km: reach,
            fixed_sun: rotate(m, sun),
            drift_rad: drift + self.omega_rad_s * h,
            dark,
        });
        (center, reach)
    }
    fn cell(&self, i: usize, out: &mut Vec<Enclosure>) -> Option<Cell> {
        let a = self.source.anchor(i).ok()?;
        let b = self.source.anchor(i + 1).ok()?;
        let (t, end) = (a.utc_s, b.utc_s);
        let h = end - t;
        let (p, v, r) = (a.position_km, a.velocity_km_s, b.position_km);
        let speed = norm(v);
        if h > 60. || norm(p) - h * (speed + h * self.acceleration_km_s2) - 1e-6 <= self.radius_km {
            return None;
        }
        let c = scale(add(p, r), 0.5);
        let x = sub(p, c);
        let line = norm(x).max(norm(add(x, scale(v, h))));
        let d = norm(sub(r, c)).max(line + 0.5 * self.acceleration_km_s2 * h * h + 1e-6);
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
            let mut length = speed * (w - u) / 2. + self.acceleration_km_s2 * w * w / 2. + 1e-6;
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
            self.omega_rad_s,
            self.sun_rate_rad_s,
            self.acceleration_km_s2,
            self.radius_km,
            self.lookback_s,
        ]);
        let mut classifier = Block::new(params)?;
        if i > 0 {
            let prev = self.source.anchor(i - 1).ok()?;
            let dt = t - prev.utc_s;
            let pv = prev.velocity_km_s;
            let pp = prev.position_km;
            if dt >= self.lookback_s
                && norm(pp) - dt * (norm(pv) + dt * self.acceleration_km_s2) > self.radius_km + 1e-6
            {
                let join = norm(sub(add(pp, scale(pv, dt)), p));
                classifier.history_error = Some(
                    self.acceleration_km_s2 * dt * dt / 2.
                        + join
                        + self.lookback_s * norm(sub(pv, v))
                        + 1e-6,
                );
            }
        }
        let mid = add(p, scale(v, h / 2.));
        let extent = (speed * h / 2. + self.acceleration_km_s2 * h * h / 2.).max(norm(sub(mid, r)))
            + norm(mid) * self.omega_rad_s * h / 2.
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

fn emit(out: &mut Vec<Interval>, index: usize, start_s: f64, end_s: f64) {
    out.push(Interval {
        index,
        start_s,
        end_s,
    })
}
impl Screen<'_> {
    /// Each full interval is followed by its four quarter-cell enclosures.
    pub fn evaluate(
        &self,
        first: usize,
        sites: impl ExactSizeIterator<Item = Request>,
    ) -> Option<Report> {
        let src = self.source;
        if sites.len() > 4096 || first >= src.anchor_count().checked_sub(1)? {
            return None;
        }
        let mut levels = vec![];
        let mut hits = vec![];
        let mut certs = vec![];
        let cells = (first..(first + 128).min(src.anchor_count() - 1))
            .map(|i| self.cell(i, &mut levels))
            .collect::<Option<Vec<_>>>()?;
        let mut runs = Vec::with_capacity(16);
        for (i, row) in sites.enumerate() {
            let site = row.site.values();
            let up = [site[0], site[1], site[2]];
            let offset = dot(up, [site[9], site[10], site[11]]) - 1e-8;
            let (a, b) = (row.start_s, row.end_s);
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
                for &Run {
                    end_sixteenth: last,
                    class: flag,
                    ..
                } in &runs
                {
                    let right = cell.t + (cell.end - cell.t) * f64::from(last) / 16.;
                    if flag == Interior || flag == InteriorWithHistory {
                        let start = if flag == Interior {
                            left.max(cell.t + self.lookback_s)
                        } else {
                            left
                        };
                        if start < right {
                            emit(&mut certs, i, start, right)
                        }
                    }
                    left = right;
                }
                if certs.len() > 100_000 {
                    return None;
                }
            }
            if let Some(start) = hit {
                emit(&mut hits, i, start, cells.last().unwrap().end)
            }
        }
        Some(Report {
            levels,
            hits,
            certificates: certs,
        })
    }
}
