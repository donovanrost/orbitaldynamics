//! Regulated channels. Keep the order of arithmetic and tie breaks aligned
//! with SolarArray.Electrical.Curve for exact scalar replay at batch stops.
pub(crate) mod shadow;
use super::{dot, motion, Panel};
use rustler::NifMap;

#[derive(NifMap, Clone)]
pub struct Array {
    cell: Cell,
    channels: Vec<Channel>,
}
#[derive(NifMap, Clone)]
struct Cell {
    b: f64,
    optical: f64,
    limit: f64,
}
#[derive(NifMap, Clone)]
struct Channel {
    lo: f64,
    hi: f64,
    tracking: f64,
    eff: f64,
    input: f64,
    output: f64,
    amps: f64,
    strings: Vec<Layout>,
}
#[derive(NifMap, Clone)]
struct Layout {
    panel: usize,
    count: usize,
    groups: Vec<(usize, f64)>,
    r: f64,
    rs: f64,
    block: f64,
    bypass: f64,
    reference: f64,
    il: f64,
    i0: f64,
    shunt: f64,
    a: f64,
}
#[derive(Clone, Copy, Default)]
struct Group {
    n: f64,
    il: f64,
    k: f64,
    i0: f64,
    a: f64,
    hi: f64,
}
struct Branch<'a> {
    s: &'a Layout,
    groups: [Group; 8],
    cutoff: f64,
    knees: [(f64, f64); 8],
}
type Jet = (f64, f64, f64);

pub(crate) fn root(mut a: f64, mut b: f64, mut x: f64, f: impl Fn(f64) -> (f64, f64)) -> f64 {
    for left in (1..=80).rev() {
        let (y, d) = f(x);
        if y > 0. {
            a = x
        } else {
            b = x
        }
        let next = if d < 0. { x - y / d } else { f64::NAN };
        if y == 0. || (next - x).abs() <= 2e-14 * x.abs() {
            return x;
        }
        if b - a <= 2e-15 * x.abs().max(1e-8) {
            return (a + b) * 0.5;
        }
        x = if left > 55 && a < next && next < b {
            next
        } else {
            (a + b) * 0.5
        };
    }
    x
}

impl Group {
    fn diode(&self, u: f64) -> Jet {
        let e = (u / self.a).exp();
        let slope = self.i0 * e / self.a;
        (
            self.il - self.i0 * (e - 1.) - self.k * u,
            -slope - self.k,
            -slope / self.a,
        )
    }
    fn at_voltage(&self, r: f64, v: f64) -> f64 {
        let n = self.n;
        if self.il == 0. || v >= n * self.hi {
            return 0.;
        }
        if r == 0. {
            return self.diode(v / n).0.max(0.);
        }
        let upper = if v < 0. {
            self.hi
        } else {
            self.hi.min((v + r * self.il) / n)
        };
        let u = root(v / n, upper, upper, |u| {
            let (i, d, _) = self.diode(u);
            (v + r * i - n * u, r * d - n)
        });
        self.diode(u).0.max(0.)
    }
    fn voltage(&self, i: f64, vb: f64, rs: f64) -> Jet {
        let n = self.n;
        let lo = rs * i - vb / n;
        if self.il == 0. || lo >= self.hi || i > self.diode(lo).0 {
            return (-vb, 0., 0.);
        }
        let gap = self.il - i;
        let start = if gap <= 0. {
            0.
        } else {
            (gap / self.k).min(self.a * (1. + gap / self.i0).ln())
        };
        let u = root(lo, self.hi, start, |u| {
            let e = (u / self.a).exp();
            (
                gap - self.i0 * (e - 1.) - self.k * u,
                -self.i0 * e / self.a - self.k,
            )
        });
        let (_, d, d2) = self.diode(u);
        (n * (u - rs * i), n * (1. / d - rs), -n * d2 / (d * d * d))
    }
}

impl<'a> Branch<'a> {
    fn new(s: &'a Layout, flux: f64, limit: f64) -> Option<Self> {
        if !(1..=8).contains(&s.groups.len()) {
            return None;
        }
        let mut groups = [Group::default(); 8];
        for (g, &(n, mask)) in groups.iter_mut().zip(&s.groups) {
            if flux * mask > limit {
                return None;
            }
            let ratio = flux * mask / s.reference;
            let il = s.il * ratio;
            *g = Group {
                n: n as f64,
                il,
                k: ratio / s.shunt,
                i0: s.i0,
                a: s.a,
                hi: s.a * (1. + il / s.i0).ln(),
            };
        }
        let mut branch = Self {
            s,
            groups,
            cutoff: 0.,
            knees: [(0., 0.); 8],
        };
        if s.groups.len() > 1 {
            branch.cutoff = branch.voltage(0.).0;
            for (j, g) in groups.iter().take(s.groups.len()).enumerate() {
                let i = g.at_voltage(g.n * s.rs, -s.bypass);
                branch.knees[j] = (branch.voltage(i).0, i);
            }
        }
        Some(branch)
    }
    fn groups(&self) -> &[Group] {
        &self.groups[..self.s.groups.len()]
    }
    fn voltage(&self, i: f64) -> Jet {
        let s = self.s;
        let mut out = (-s.block - s.r * i, -s.r, 0.);
        for g in self.groups() {
            let (v, d, d2) = g.voltage(i, s.bypass, s.rs);
            out.0 += v;
            out.1 += d;
            out.2 += d2;
        }
        out
    }
    fn branch(&self, v: f64) -> Jet {
        let s = self.s;
        if let [g] = self.groups() {
            let i = g.at_voltage(s.r, v + s.block);
            if i <= 0. {
                return (0., 0., 0.);
            }
            let (_, d, d2) = g.diode((v + s.block + s.r * i) / g.n);
            let z = g.n - s.r * d;
            return (i, d / z, g.n * d2 / (z * z * z));
        }
        if self.cutoff <= v {
            return (0., 0., 0.);
        }
        // Each group with a transition below v conducts. The other
        // groups determine the current floor and contribute fixed drops.
        let mut lo: f64 = 0.;
        let mut hi = f64::INFINITY;
        let mut active = 0;
        let mut last = None;
        for (g, &(knee, amps)) in self.groups().iter().zip(&self.knees) {
            if v >= knee && g.il > 0. {
                active += 1;
                last = Some(g);
                hi = hi.min(amps);
            } else {
                lo = lo.max(amps);
            }
        }
        if let Some(g) = last {
            if active == 1 {
                let r = s.r + g.n * s.rs;
                let target = v + s.block + (self.groups().len() - 1) as f64 * s.bypass;
                let i = g.at_voltage(r, target);
                let (_, d, d2) = g.diode((target + r * i) / g.n);
                let z = g.n - r * d;
                return (i, d / z, g.n * d2 / (z * z * z));
            }
        } else {
            return (0., 0., 0.);
        }
        if let [x, y] = self.groups() {
            let (weak, strong) = if x.il <= y.il { (x, y) } else { (y, x) };
            let n = weak.n;
            let r = s.r + (n + strong.n) * s.rs;
            let target = v + s.block;
            // Eliminate the other junction by Kirchhoff's voltage law.
            // The higher-current group must supply at least this voltage.
            let floor = strong.voltage(hi, s.bypass, s.rs).0 + strong.n * s.rs * hi;
            let upper = weak.hi.min((target + r * hi - floor) / n);
            let residual = |u: f64| {
                let (i, d, _) = weak.diode(u);
                let other = (target + r * i - n * u) / strong.n;
                if other > strong.hi {
                    return (1., 0.);
                }
                let (j, e, _) = strong.diode(other);
                (i - j, d - e * (r * d - n) / strong.n)
            };
            let u = root(s.rs * hi - s.bypass / n, upper, upper, residual);
            let (i, d, d2) = weak.diode(u);
            let (_, e, e2) = strong.diode((target + r * i - n * u) / strong.n);
            let p = n / d + strong.n / e - r;
            let q = -n * d2 / (d * d * d) - strong.n * e2 / (e * e * e);
            return (i.max(0.), 1. / p, -q / (p * p * p));
        }
        let i = root(lo, hi, hi, |i| {
            let (u, d, _) = self.voltage(i);
            (u - v, d)
        });
        let (_, d, d2) = self.voltage(i);
        (i, 1. / d, -d2 / (d * d * d))
    }
    fn single(&self, g: &Group, low: f64, high: f64) -> (f64, f64) {
        let s = self.s;
        let n = g.n;
        if g.il == 0. || n * g.hi <= s.block + low {
            return (low, 0.);
        }
        let u = root(0., g.hi, g.hi, |u| {
            let (i, d, d2) = g.diode(u);
            let w = n * u - s.block - 2. * s.r * i;
            (n * i + w * d, 2. * (n - s.r * d) * d + w * d2)
        });
        let i = g.diode(u).0;
        let v = n * u - s.block - s.r * i;
        let count = s.count as f64;
        if v <= low {
            (low, count * g.at_voltage(s.r, low + s.block))
        } else if v >= high {
            (high, count * g.at_voltage(s.r, high + s.block))
        } else {
            (v, count * i.max(0.))
        }
    }
}

fn parallel(strings: &[Branch], v: f64) -> Jet {
    let mut out = (0., 0., 0.);
    for s in strings {
        let (x, p, q) = s.branch(v);
        let count = s.s.count as f64;
        out.0 += count * x;
        out.1 += count * p;
        out.2 += count * q;
    }
    out
}

impl Channel {
    fn operating_point(&self, strings: &[Branch]) -> (f64, f64) {
        if self.lo == self.hi {
            return (self.lo, parallel(strings, self.lo).0);
        }
        if let [s] = strings {
            if let [g] = s.groups() {
                return s.single(g, self.lo, self.hi);
            }
        }
        let mut edges = vec![self.lo, self.hi];
        for s in strings {
            if s.groups().len() == 1 {
                let v = s.voltage(0.).0;
                if self.lo < v && v < self.hi {
                    edges.push(v)
                }
            } else {
                if self.lo < s.cutoff && s.cutoff < self.hi {
                    edges.push(s.cutoff)
                }
                for &(v, _) in &s.knees[..s.groups().len()] {
                    if self.lo < v && v < self.hi {
                        edges.push(v)
                    }
                }
            }
        }
        edges.sort_unstable_by(f64::total_cmp);
        edges.dedup();
        let peaks = edges.windows(2).map(|ab| {
            let slope = |v| {
                let (i, d, d2) = parallel(strings, v);
                (i + v * d, 2. * d + v * d2)
            };
            let pad = (ab[1] - ab[0]) * 1e-12;
            if slope(ab[0] + pad).0 <= 0. {
                ab[0]
            } else if slope(ab[1] - pad).0 >= 0. {
                ab[1]
            } else {
                root(ab[0], ab[1], (ab[0] + ab[1]) * 0.5, slope)
            }
        });
        let mut best = (self.lo, 0.);
        for v in edges.iter().copied().chain(peaks) {
            let i = parallel(strings, v).0;
            if v * i > best.0 * best.1 {
                best = (v, i)
            }
        }
        best
    }
}

impl Array {
    pub fn watts(
        &self,
        flux: f64,
        ray: [f64; 3],
        panels: &[Panel],
        rotation: Option<motion::Rotation>,
    ) -> Option<f64> {
        let mut total = 0.;
        let cell = &self.cell;
        for ch in &self.channels {
            let branch = |s: &Layout| {
                let &((x, y, z), _) = panels.get(s.panel)?;
                let normal = rotation.map_or([x, y, z], |rows| rows.map(|row| dot(row, [x, y, z])));
                let cosine = dot(normal, ray).clamp(-1., 1.);
                Some(flux * ((1. + cell.b) * cosine - cell.b).max(0.) * cell.optical)
            };
            let (v, i) = if let [s] = ch.strings.as_slice() {
                ch.operating_point(&[Branch::new(s, branch(s)?, cell.limit)?])
            } else {
                let strings = ch
                    .strings
                    .iter()
                    .map(|s| Branch::new(s, branch(s)?, cell.limit))
                    .collect::<Option<Vec<_>>>()?;
                ch.operating_point(&strings)
            };
            let accepted = (v * i * ch.tracking).min(ch.input.min(v * ch.amps));
            total += (accepted * ch.eff).min(ch.output);
        }
        (0. ..=1e12).contains(&total).then_some(total)
    }
}

// A direct bus has one voltage, even across differently illuminated channels.
// Build every string and its regime boundaries once per illumination sample.
#[derive(NifMap, Clone)]
pub(crate) struct Direct {
    cell: Cell,
    strings: Vec<Layout>,
}
pub(crate) struct Field<'a> {
    strings: Vec<Branch<'a>>,
    pub edges: Vec<f64>,
}
impl Direct {
    pub fn field(
        &self,
        flux: f64,
        ray: [f64; 3],
        panels: &[Panel],
        rotation: Option<motion::Rotation>,
    ) -> Option<Field<'_>> {
        let mut strings = Vec::with_capacity(self.strings.len());
        let mut edges = Vec::with_capacity(self.strings.len());
        for s in &self.strings {
            let &((x, y, z), _) = panels.get(s.panel)?;
            let normal = rotation.map_or([x, y, z], |rows| rows.map(|row| dot(row, [x, y, z])));
            let cosine = dot(normal, ray).clamp(-1., 1.);
            let g = flux * ((1. + self.cell.b) * cosine - self.cell.b).max(0.) * self.cell.optical;
            let b = Branch::new(s, g, self.cell.limit)?;
            if b.groups().len() == 1 {
                edges.push(b.voltage(0.).0);
            } else {
                edges.push(b.cutoff);
                edges.extend(b.knees[..b.groups().len()].iter().map(|k| k.0));
            }
            strings.push(b);
        }
        edges.sort_unstable_by(|a, b| b.total_cmp(a));
        edges.dedup();
        Some(Field { strings, edges })
    }
}
impl Field<'_> {
    pub fn current(&self, v: f64) -> Jet {
        parallel(&self.strings, v)
    }
}
