//! Fixed installations. Arithmetic follows Shadow.Polygon, including vertex
//! order and fragment accumulation so a supported prefix can resume in BEAM.
use super::{Array, Direct, Layout};
use crate::{dot, motion};
use orbital_trajectory::V;

type Triple = (f64, f64, f64);
type Frame = (Triple, Triple, Triple);
type Point = (f64, f64);
type Rect = (f64, f64, f64, f64);
type Group = (Rect, usize, usize, f64);
type Copies = Vec<Vec<Group>>;
type Receiver = (Frame, Vec<Vec<Triple>>, Vec<Copies>, Rect);
type Wiring = (usize, usize, f64);
#[derive(rustler::NifTuple)]
pub(crate) struct Scene {
    fixed: Option<Frame>,
    panels: Vec<Receiver>,
    wiring: Vec<Wiring>,
    resistance: f64,
    minimum: bool,
    pub seconds: Vec<f64>,
}

fn vector((x, y, z): Triple) -> V {
    [x, y, z]
}
fn rows((x, y, z): Frame) -> motion::Rotation {
    [vector(x), vector(y), vector(z)]
}
fn side(a: Point, b: Point, p: Point) -> f64 {
    (b.0 - a.0) * (p.1 - a.1) - (b.1 - a.1) * (p.0 - a.0)
}
fn chain(ps: impl Iterator<Item = Point>) -> Vec<Point> {
    let mut out = Vec::new();
    for p in ps {
        while out.len() >= 2 {
            let i = out.len();
            if side(out[i - 2], out[i - 1], p) > 0. {
                break;
            }
            out.pop();
        }
        out.push(p);
    }
    out.pop();
    out
}
struct Polygon {
    bounds: Rect,
    hull: Vec<Point>,
}
fn project(vertices: &[Triple], s: V, active: Rect) -> Option<Polygon> {
    let (u, v) = (s[0] / s[2], s[1] / s[2]);
    // A separating panel axis rules out every cell before sorting or allocating.
    let (a, b, c, d) = active;
    let mut mask = 15u8;
    for &(x, y, z) in vertices {
        let (x, y) = (x - z * u, y - z * v);
        mask &= (x <= a) as u8
            | (((x >= c) as u8) << 1)
            | (((y <= b) as u8) << 2)
            | (((y >= d) as u8) << 3);
        if mask == 0 {
            break;
        }
    }
    if mask != 0 {
        return None;
    }
    let mut ps: Vec<_> = vertices
        .iter()
        .map(|&(x, y, z)| (x - z * u, y - z * v))
        .collect();
    ps.sort_unstable_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    ps.dedup();
    let mut hull = chain(ps.iter().copied());
    hull.extend(chain(ps.iter().rev().copied()));
    if hull.len() < 3 {
        return None;
    }
    let (x, y) = hull[0];
    let bounds = hull.iter().fold((x, y, x, y), |(a, b, c, d), &(x, y)| {
        (a.min(x), b.min(y), c.max(x), d.max(y))
    });
    Some(Polygon { bounds, hull })
}
fn overlap((a, b, c, d): Rect, (x, y, z, w): Rect) -> bool {
    a < z && b < w && c > x && d > y
}
fn subtract(mut points: Vec<Point>, p: &Polygon, out: &mut Vec<Vec<Point>>) {
    let first = out.len();
    for (&a, &b) in p.hull.iter().zip(p.hull.iter().cycle().skip(1)) {
        let mut q = *points.last().unwrap();
        let mut t = side(a, b, q);
        let mut inside = Vec::new();
        let mut outside = Vec::new();
        for x in points {
            let s = side(a, b, x);
            if (s < 0.) != (t < 0.) {
                let k = t / (t - s);
                let cut = (q.0 + k * (x.0 - q.0), q.1 + k * (x.1 - q.1));
                inside.push(cut);
                outside.push(cut);
            }
            if s < 0. {
                outside.push(x)
            } else {
                inside.push(x)
            }
            q = x;
            t = s;
        }
        if outside.len() >= 3 {
            outside.reverse();
            out.push(outside)
        }
        if inside.len() < 3 {
            break;
        }
        inside.reverse();
        points = inside;
    }
    out[first..].reverse();
}
// A rectangle clipped by k planes has at most 4+k vertices. The usual
// box/plate case needs no heap allocation or outside fragment list.
fn single(r: Rect, p: &Polygon) -> f64 {
    if !overlap(r, p.bounds) {
        return 1.;
    }
    let (x, y, z, w) = r;
    let rect = [(x, y), (z, y), (z, w), (x, w)];
    let mut stack = [(0., 0.); 64];
    let mut heap;
    // Clip a large hull by the four cell sides, avoiding quadratic growth.
    let (subject, planes, buffer): (&[Point], &[Point], &mut [Point]) = if p.hull.len() > 12 {
        heap = vec![(0., 0.); 2 * (p.hull.len() + 8)];
        (&p.hull, &rect, &mut heap)
    } else {
        (&rect, &p.hull, &mut stack)
    };
    let (points, next) = buffer.split_at_mut(buffer.len() / 2);
    let mut n = subject.len();
    points[..n].copy_from_slice(subject);
    for (&a, &b) in planes.iter().zip(planes.iter().cycle().skip(1)) {
        let mut q = points[n - 1];
        let mut t = side(a, b, q);
        let mut used = 0;
        for &v in &points[..n] {
            let s = side(a, b, v);
            if (s < 0.) != (t < 0.) {
                let k = t / (t - s);
                next[used] = (q.0 + k * (v.0 - q.0), q.1 + k * (v.1 - q.1));
                used += 1;
            }
            if s >= 0. {
                next[used] = v;
                used += 1
            }
            q = v;
            t = s;
        }
        if used < 3 {
            return 1.;
        }
        for (slot, &v) in points.iter_mut().zip(next[..used].iter().rev()) {
            *slot = v
        }
        n = used;
    }
    let area = points[1..n]
        .windows(2)
        .map(|pair| side(points[0], pair[0], pair[1]))
        .sum::<f64>()
        .abs()
        * 0.5;
    snap(1. - area / ((z - x) * (w - y)))
}
fn lit(r: Rect, polys: &[Polygon]) -> f64 {
    let mut hits = polys.iter().filter(|p| overlap(r, p.bounds));
    let Some(p) = hits.next() else { return 1. };
    if hits.next().is_none() {
        return single(r, p);
    }

    let (a, b, c, d) = r;
    let mut parts = None;
    for p in polys.iter().filter(|p| overlap(r, p.bounds)) {
        let mut out = Vec::new();
        if let Some(pieces) = parts {
            for points in pieces {
                subtract(points, p, &mut out)
            }
        } else {
            subtract(vec![(a, b), (c, b), (c, d), (a, d)], p, &mut out)
        }
        if out.is_empty() {
            return 0.;
        }
        parts = Some(out);
    }
    let Some(parts) = parts else { return 1. };
    let area = parts
        .iter()
        .map(|p| {
            p[1..]
                .windows(2)
                .map(|w| side(p[0], w[0], w[1]))
                .sum::<f64>()
                .abs()
                * 0.5
        })
        .sum::<f64>();
    snap(area / ((c - a) * (d - b)))
}
fn snap(f: f64) -> f64 {
    if f > 1. - 1e-14 {
        1.
    } else if f < 1e-14 {
        0.
    } else {
        f
    }
}

pub(crate) struct Sample {
    polys: Vec<Vec<Polygon>>,
    flags: Vec<bool>,
    partial: bool,
    index: usize,
}
impl Scene {
    pub fn sample(
        &self,
        ray: V,
        rotation: Option<motion::Rotation>,
        visible: bool,
    ) -> Option<Sample> {
        if !visible {
            return Some(Sample {
                polys: Vec::new(),
                flags: Vec::new(),
                partial: false,
                index: 0,
            });
        }
        let m = rotation.or_else(|| self.fixed.map(rows))?;
        let sun: V = std::array::from_fn(|i| dot([m[0][i], m[1][i], m[2][i]], ray));
        let polys = self
            .panels
            .iter()
            .map(|(axes, solids, _, bounds)| {
                let s = rows(*axes).map(|axis| dot(axis, sun));
                if s[2] <= 1e-12 {
                    Vec::new()
                } else {
                    solids
                        .iter()
                        .filter_map(|v| project(v, s, *bounds))
                        .collect()
                }
            })
            .collect();
        Some(Sample {
            polys,
            flags: vec![false; self.panels.len()],
            partial: false,
            index: 0,
        })
    }
    pub fn commit(&mut self, s: Sample, dt: f64) -> bool {
        for (x, flag) in self.seconds.iter_mut().zip(s.flags) {
            if flag {
                *x += dt
            }
        }
        s.partial
    }
}
impl Sample {
    pub fn clear(&self) -> bool {
        self.polys.iter().all(Vec::is_empty)
    }
    fn strings(&mut self, scene: &Scene, strings: &[Layout]) -> Option<Vec<Layout>> {
        let mut out: Vec<Layout> = Vec::new();
        for l in strings {
            let &(index, n, harness) = scene.wiring.get(self.index)?;
            self.index += 1;
            let copies = scene.panels.get(l.panel)?.2.get(index)?;
            let polys = &self.polys[l.panel];
            if polys.is_empty() {
                out.push(l.clone());
                continue;
            }
            let start = out.len();
            let mut clear = None;
            for copy in copies {
                if !copy
                    .iter()
                    .any(|g| polys.iter().any(|p| overlap(g.0, p.bounds)))
                {
                    if let Some(i) = clear {
                        let prior: &mut Layout = &mut out[i];
                        prior.count += 1;
                    } else {
                        let i = out[start..]
                            .iter()
                            .position(|s| s.groups == l.groups)
                            .map(|i| start + i);
                        if let Some(i) = i {
                            out[i].count += 1;
                            clear = Some(i)
                        } else {
                            clear = Some(out.len());
                            out.push(Layout {
                                count: 1,
                                ..l.clone()
                            })
                        }
                    }
                    continue;
                }
                let mut groups = Vec::with_capacity(copy.len());
                for &(r, nu, nv, mask) in copy {
                    let mut sum = 0.;
                    let mut low = 1.0_f64;
                    if polys.iter().any(|p| overlap(r, p.bounds)) {
                        if !(1..=256).contains(&nu) || !(1..=256).contains(&nv) || nu * nv > 256 {
                            return None;
                        }
                        let (a, b, c, d) = r;
                        let dx = (c - a) / nu as f64;
                        let dy = (d - b) / nv as f64;
                        for i in 0..nu {
                            for j in 0..nv {
                                let cell = (
                                    a + i as f64 * dx,
                                    b + j as f64 * dy,
                                    a + (i + 1) as f64 * dx,
                                    b + (j + 1) as f64 * dy,
                                );
                                let f = lit(cell, polys);
                                sum += f;
                                low = low.min(f);
                                self.partial |= f > 0. && f < 1.;
                            }
                        }
                    } else {
                        sum = (nu * nv) as f64
                    }
                    let mean = sum / (nu * nv) as f64;
                    self.flags[l.panel] |= mean < 1.;
                    groups.push((n, mask * if scene.minimum { low } else { mean }));
                }
                let mut r = harness;
                let mut rs = scene.resistance;
                let value = groups.first()?.1;
                if groups.iter().all(|g| g.1 == value) {
                    let cells = n.checked_mul(groups.len())?;
                    r += cells as f64 * rs;
                    rs = 0.;
                    groups.truncate(1);
                    groups[0].0 = cells;
                }
                if let Some(s) = out[start..].iter_mut().find(|s| s.groups == groups) {
                    s.count += 1
                } else {
                    out.push(Layout {
                        groups,
                        r,
                        rs,
                        count: 1,
                        ..*l
                    })
                }
            }
        }
        Some(out)
    }
    pub fn array(&mut self, scene: &Scene, base: &Array) -> Option<Array> {
        let mut array = base.clone();
        for ch in &mut array.channels {
            ch.strings = self.strings(scene, &ch.strings)?
        }
        Some(array)
    }
    pub fn direct(&mut self, scene: &Scene, base: &Direct) -> Option<Direct> {
        Some(Direct {
            cell: base.cell.clone(),
            strings: self.strings(scene, &base.strings)?,
        })
    }
}
