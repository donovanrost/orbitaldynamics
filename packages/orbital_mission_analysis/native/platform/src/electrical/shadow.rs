//! Fixed installations. Arithmetic follows Shadow.Polygon, including vertex
//! order and fragment accumulation so a supported prefix can resume in BEAM.
mod search;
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
fn chain(out: &mut Vec<Point>, ps: impl Iterator<Item = Point>) {
    let start = out.len();
    for p in ps {
        while out.len() >= start + 2 {
            let i = out.len();
            if side(out[i - 2], out[i - 1], p) > 0. {
                break;
            }
            out.pop();
        }
        out.push(p);
    }
    if out.len() > start {
        out.pop();
    }
}
#[derive(Default)]
struct Polygon {
    bounds: Rect,
    hull: Vec<Point>,
}
fn project(
    vertices: &[Triple],
    s: V,
    active: Rect,
    ps: &mut Vec<Point>,
    poly: &mut Polygon,
) -> bool {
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
        return false;
    }
    ps.clear();
    ps.extend(vertices.iter().map(|&(x, y, z)| (x - z * u, y - z * v)));
    ps.sort_unstable_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    ps.dedup();
    let hull = &mut poly.hull;
    hull.clear();
    chain(hull, ps.iter().copied());
    chain(hull, ps.iter().rev().copied());
    if hull.len() < 3 {
        return false;
    }
    let (x, y) = hull[0];
    let bounds = hull.iter().fold((x, y, x, y), |(a, b, c, d), &(x, y)| {
        (a.min(x), b.min(y), c.max(x), d.max(y))
    });
    poly.bounds = bounds;
    true
}
fn union((a, b, c, d): Rect, (x, y, z, w): Rect) -> Rect {
    (a.min(x), b.min(y), c.max(z), d.max(w))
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
// The caller has already checked the silhouette bounds.
fn single(r: Rect, p: &Polygon, stack: &mut [Point; 64]) -> f64 {
    let (x, y, z, w) = r;
    let rect = [(x, y), (z, y), (z, w), (x, w)];
    let mut heap;
    // Clip a large hull by the four cell sides, avoiding quadratic growth.
    let (subject, planes, buffer): (&[Point], &[Point], &mut [Point]) = if p.hull.len() > 12 {
        heap = vec![(0., 0.); 2 * (p.hull.len() + 8)];
        (&p.hull, &rect, &mut heap)
    } else {
        (&rect, &p.hull, stack)
    };
    let (mut points, mut next) = buffer.split_at_mut(buffer.len() / 2);
    let mut start = points.len() - subject.len();
    points[start..].copy_from_slice(subject);
    // Scalar clipping prepends each vertex. Write backwards and swap
    // buffers, preserving that order without a reverse copy per plane.
    let mut a = planes[0];
    for &b in planes[1..].iter().chain(&planes[..1]) {
        let mut q = points[points.len() - 1];
        let mut t = side(a, b, q);
        let mut dst = next.len();
        for &v in &points[start..] {
            let s = side(a, b, v);
            if (s < 0.) != (t < 0.) {
                let k = t / (t - s);
                dst -= 1;
                next[dst] = (q.0 + k * (v.0 - q.0), q.1 + k * (v.1 - q.1));
            }
            if s >= 0. {
                dst -= 1;
                next[dst] = v;
            }
            q = v;
            t = s;
        }
        if next.len() - dst < 3 {
            return 1.;
        }
        std::mem::swap(&mut points, &mut next);
        start = dst;
        a = b;
    }
    let area = points[start + 1..]
        .windows(2)
        .map(|pair| side(points[start], pair[0], pair[1]))
        .sum::<f64>()
        .abs()
        * 0.5;
    snap(1. - area / ((z - x) * (w - y)))
}
fn lit(r: Rect, polys: &[Polygon], stack: &mut [Point; 64]) -> f64 {
    if let [p] = polys {
        return if overlap(r, p.bounds) {
            single(r, p, stack)
        } else {
            1.
        };
    }
    let mut hits = polys.iter().filter(|p| overlap(r, p.bounds));
    let Some(p) = hits.next() else { return 1. };
    if hits.next().is_none() {
        return single(r, p, stack);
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

// Storage belongs to one replay. Retain the high-water capacity of each
// receiver and reuse layout masks when copy counts change between samples.
#[derive(Default)]
struct Silhouettes {
    polygons: Vec<Polygon>,
    used: usize,
}
#[derive(Default)]
pub(crate) struct Sample {
    polys: Vec<Silhouettes>,
    points: Vec<Point>,
    flags: Vec<bool>,
    partial: bool,
    index: usize,
    masks: Vec<Vec<(usize, f64)>>,
    blocks: Vec<Vec<Rect>>,
}
impl Scene {
    pub fn sample(
        &self,
        ray: V,
        rotation: Option<motion::Rotation>,
        visible: bool,
        sample: &mut Sample,
    ) -> Option<()> {
        sample.index = 0;
        // Consecutive copies share a pitch. Reject whole blocks of
        // unwired space without changing the first-seen merge order.
        if sample.blocks.is_empty() {
            for (_, _, strings, _) in &self.panels {
                for copies in strings {
                    sample.blocks.push(
                        copies
                            .chunks(8)
                            .map(|chunk| {
                                chunk
                                    .iter()
                                    .flatten()
                                    .map(|g| g.0)
                                    .reduce(union)
                                    .unwrap_or_default()
                            })
                            .collect(),
                    );
                }
            }
        }
        sample.partial = false;
        sample.flags.resize(self.panels.len(), false);
        sample.flags.fill(false);
        sample
            .polys
            .resize_with(self.panels.len(), Silhouettes::default);
        let sun = if visible {
            let m = rotation.or_else(|| self.fixed.map(rows))?;
            std::array::from_fn(|i| dot([m[0][i], m[1][i], m[2][i]], ray))
        } else {
            [0.; 3]
        };
        for ((axes, solids, _, bounds), out) in self.panels.iter().zip(&mut sample.polys) {
            out.used = 0;
            let s = rows(*axes).map(|axis| dot(axis, sun));
            if s[2] <= 1e-12 {
                continue;
            }
            for vertices in solids {
                if out.used == out.polygons.len() {
                    out.polygons.push(Polygon::default());
                }
                if project(
                    vertices,
                    s,
                    *bounds,
                    &mut sample.points,
                    &mut out.polygons[out.used],
                ) {
                    out.used += 1;
                }
            }
        }
        Some(())
    }
    pub fn commit(&mut self, s: &Sample, dt: f64) -> bool {
        for (x, &flag) in self.seconds.iter_mut().zip(&s.flags) {
            if flag {
                *x += dt
            }
        }
        s.partial
    }
}
impl Sample {
    pub fn clear(&self) -> bool {
        self.polys.iter().all(|p| p.used == 0)
    }
    fn strings(&mut self, scene: &Scene, strings: &[Layout], out: &mut Vec<Layout>) -> Option<()> {
        let mut stack = [(0., 0.); 64];
        self.masks.extend(out.drain(..).map(|s| s.groups));
        for l in strings {
            let &(index, n, harness) = scene.wiring.get(self.index)?;
            self.index += 1;
            let copies = scene.panels.get(l.panel)?.2.get(index)?;
            let panel = &self.polys[l.panel];
            let polys = &panel.polygons[..panel.used];
            if polys.is_empty() {
                let mut groups = self.masks.pop().unwrap_or_default();
                groups.clone_from(&l.groups);
                out.push(Layout { groups, ..*l });
                continue;
            }
            let start = out.len();
            let mut clear = None;
            let offset: usize = scene.panels[..l.panel].iter().map(|p| p.2.len()).sum();
            let blocks = &self.blocks[offset + index];
            let mut add_clear =
                |out: &mut Vec<Layout>, masks: &mut Vec<Vec<(usize, f64)>>, count| {
                    let i = *clear.get_or_insert_with(|| {
                        if let Some(i) = out[start..].iter().position(|s| s.groups == l.groups) {
                            return start + i;
                        }
                        let mut groups = masks.pop().unwrap_or_default();
                        groups.clone_from(&l.groups);
                        out.push(Layout {
                            count: 0,
                            groups,
                            ..*l
                        });
                        out.len() - 1
                    });
                    out[i].count += count;
                };
            for (chunk, &bounds) in copies.chunks(8).zip(blocks) {
                if !polys.iter().any(|p| overlap(bounds, p.bounds)) {
                    add_clear(out, &mut self.masks, chunk.len());
                    continue;
                }
                for copy in chunk {
                    if !copy
                        .iter()
                        .any(|g| polys.iter().any(|p| overlap(g.0, p.bounds)))
                    {
                        add_clear(out, &mut self.masks, 1);
                        continue;
                    }
                    let mut groups = self.masks.pop().unwrap_or_default();
                    groups.clear();
                    for &(r, nu, nv, mask) in copy {
                        let mut sum = 0.;
                        let mut low = 1.0_f64;
                        if polys.iter().any(|p| overlap(r, p.bounds)) {
                            if !(1..=256).contains(&nu) || !(1..=256).contains(&nv) || nu * nv > 256
                            {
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
                                    let f = lit(cell, polys, &mut stack);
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
                        self.masks.push(groups);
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
        }
        Some(())
    }
    pub fn array(&mut self, scene: &Scene, base: &Array, array: &mut Array) -> Option<()> {
        for (ch, orig) in array.channels.iter_mut().zip(&base.channels) {
            self.strings(scene, &orig.strings, &mut ch.strings)?;
        }
        Some(())
    }
    pub fn direct(&mut self, scene: &Scene, base: &Direct, array: &mut Direct) -> Option<()> {
        self.strings(scene, &base.strings, &mut array.strings)
    }
}
