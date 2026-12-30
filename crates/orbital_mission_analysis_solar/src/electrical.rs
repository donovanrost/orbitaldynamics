//! Regulated channels. Keep the order of arithmetic and tie breaks aligned
//! with SolarArray.Electrical.Curve for exact scalar replay at batch stops.
use super::{Error, PanelPose as Panel, Rotation};
use orbital_trajectory::dot;
mod input;
pub use input::*;

/// Conditioned regulated channels in declaration order.
#[derive(Clone, Debug)]
pub struct Prepared {
    cell: Optics,
    channels: Vec<Channel>,
}
#[derive(Clone, Debug)]
struct Channel {
    lo: f64,
    hi: f64,
    tracking: f64,
    eff: f64,
    input: f64,
    output: f64,
    amps: f64,
    strings: Strings,
}

/// An opaque string. Shadow processing can inspect the wiring but cannot
/// change the operating junction.
#[derive(Clone, Debug)]
pub struct Layout {
    panel: usize,
    count: usize,
    groups: Vec<(usize, f64)>,
    r: f64,
    rs: f64,
    block: f64,
    bypass: f64,
    junction: Junction,
    node: Option<usize>,
}
impl Layout {
    pub fn panel(&self) -> usize {
        self.panel
    }
    pub fn parallel(&self) -> usize {
        self.count
    }
    pub fn groups(&self) -> &[(usize, f64)] {
        &self.groups
    }
}

/// Reusable shadow output for one channel or direct field.
#[derive(Clone, Debug)]
pub struct Strings(Vec<Layout>);
impl Strings {
    pub fn layouts(&self) -> &[Layout] {
        &self.0
    }
    /// Return all group buffers to the caller before rebuilding a shaded sample.
    #[inline]
    pub fn recycle(&mut self, pool: &mut Vec<Vec<(usize, f64)>>) {
        pool.extend(self.0.drain(..).map(|s| s.groups));
    }
    /// Append clear copies without recalculating folded resistance.
    #[inline]
    pub fn push_clear(&mut self, source: &Layout, count: usize, mut groups: Vec<(usize, f64)>) {
        groups.clone_from(&source.groups);
        self.0.push(Layout {
            groups,
            count,
            ..*source
        });
    }
    /// Accumulate copies at a previously emitted index. Invalid indices or
    /// count overflow leave the set unchanged.
    pub fn add_parallel(&mut self, index: usize, count: usize) -> Option<()> {
        let layout = self.0.get_mut(index)?;
        layout.count = layout.count.checked_add(count)?;
        Some(())
    }
}

impl Prepared {
    /// Consume trusted, previously validated operating inputs in channel order.
    /// No temperature translation or resistance folding is performed.
    pub fn from_operating(cell: Optics, channels: Vec<OperatingChannel>) -> Self {
        Self {
            cell,
            channels: channels.into_iter().map(Into::into).collect(),
        }
    }
    pub fn channels(&self) -> impl Iterator<Item = &Strings> {
        self.channels.iter().map(|c| &c.strings)
    }
    pub fn channels_mut(&mut self) -> impl Iterator<Item = &mut Strings> {
        self.channels.iter_mut().map(|c| &mut c.strings)
    }
    // Keep the temperature and irradiance checks interleaved, even in eclipse.
    pub(super) fn condition(
        &mut self,
        reference: CellReference,
        temperatures: &[Option<f64>],
        flux: f64,
        panels: &[Panel],
        m: Rotation,
        ray: [f64; 3],
    ) -> Result<(), Error> {
        for layout in self.channels.iter_mut().flat_map(|ch| &mut ch.strings.0) {
            if let Some(i) = layout.node {
                layout.junction = reference.translate(
                    temperatures
                        .get(i)
                        .copied()
                        .flatten()
                        .ok_or(Error::MissingTemperature)?,
                )?;
            }
            let normal = panels[layout.panel].0.into();
            let c = dot(m.map(|row| dot(row, normal)), ray).clamp(-1., 1.);
            let g = self.cell.projected(flux, c);
            if layout
                .groups
                .iter()
                .any(|&(_, mask)| g * mask > self.cell.max_group_w_m2)
            {
                return Err(Error::Envelope);
            }
        }
        Ok(())
    }
}

#[derive(Clone, Copy, Default, PartialEq)]
struct Group {
    n: f64,
    il: f64,
    k: f64,
    i0: f64,
    a: f64,
    hi: f64,
}
struct Branch {
    count: usize,
    len: usize,
    r: f64,
    rs: f64,
    block: f64,
    bypass: f64,
    groups: [Group; 8],
    cutoff: f64,
    knees: [(f64, f64); 8],
}
type Jet = (f64, f64, f64);

/// Bracketed Newton iteration for a decreasing residual and its derivative.
pub fn root(a: f64, b: f64, x: f64, f: impl Fn(f64) -> (f64, f64)) -> f64 {
    solve(a, b, x, |x| {
        let (y, d) = f(x);
        (y, d, ())
    })
    .0
}

// A converged Newton iterate already has its diode current. A midpoint
// returned on bracket exhaustion must be evaluated at its own voltage.
fn solve<T>(
    mut a: f64,
    mut b: f64,
    mut x: f64,
    f: impl Fn(f64) -> (f64, f64, T),
) -> (f64, Option<T>) {
    for left in (1..=80).rev() {
        let (y, d, value) = f(x);
        if y > 0. {
            a = x
        } else {
            b = x
        }
        let next = if d < 0. { x - y / d } else { f64::NAN };
        if y == 0. || (next - x).abs() <= 2e-14 * x.abs() {
            return (x, Some(value));
        }
        if b - a <= 2e-15 * x.abs().max(1e-8) {
            return ((a + b) * 0.5, None);
        }
        x = if left > 55 && a < next && next < b {
            next
        } else {
            (a + b) * 0.5
        };
    }
    (x, None)
}

impl Group {
    fn new(s: &Layout, irradiance: f64, n: usize) -> Self {
        let ratio = irradiance / s.junction.reference_w_m2;
        let il = s.junction.photocurrent_a * ratio;
        Group {
            n: n as f64,
            il,
            k: ratio / s.junction.shunt_ohm,
            i0: s.junction.saturation_current_a,
            a: s.junction.modified_ideality_v,
            hi: s.junction.modified_ideality_v * (1. + il / s.junction.saturation_current_a).ln(),
        }
    }

    // At u <= hi - a the exponential draws at most (il + i0)/e.
    // With the checks below the residual exceeds il/4, and the
    // Newton correction exceeds a/4. Neither early exit can return
    // there: the upper bracket cannot move below hi - a. Allow a
    // further full thermal voltage for rounding and final bisection
    // (55 halvings of a bracket at most 160*a + 10 V wide).
    fn open_floor(&self, bypass: f64) -> f64 {
        if (1e-4..=12.).contains(&self.a)
            && self.hi <= 160. * self.a
            && self.n <= 256.
            && (0. ..=10.).contains(&bypass)
            && self.il > 1e-20
            && self.i0 <= self.il * 0.25
            && self.k * self.hi <= self.il * 0.25
        {
            self.hi - 2. * self.a
        } else {
            f64::NEG_INFINITY
        }
    }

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
        let (u, current) = solve(v / n, upper, upper, |u| {
            let (i, d, _) = self.diode(u);
            (v + r * i - n * u, r * d - n, i)
        });
        current.unwrap_or_else(|| self.diode(u).0).max(0.)
    }
    fn voltage(&self, i: f64, vb: f64, rs: f64) -> Jet {
        let n = self.n;
        let lo = rs * i - vb / n;
        // At lo <= 0, exp(lo/a) <= 1 and -k*lo >= 0, so even
        // after rounding the available current is at least il.
        if self.il == 0. || lo >= self.hi || ((lo > 0. || i > self.il) && i > self.diode(lo).0) {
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

// Only the group parameters, series resistance and bypass drop enter
// these two solves. A clear group often recurs in every shaded copy.
#[derive(Default)]
struct SharedGroup {
    key: Option<(Group, f64, f64)>,
    open: f64,
    amps: f64,
}
impl Branch {
    fn new(s: &Layout, flux: f64, limit: f64) -> Option<Self> {
        Self::build(s, flux, limit, None, &mut SharedGroup::default())
    }
    fn build(
        s: &Layout,
        flux: f64,
        limit: f64,
        bus: Option<f64>,
        shared: &mut SharedGroup,
    ) -> Option<Self> {
        if !(1..=8).contains(&s.groups.len()) {
            return None;
        }
        let mut groups = [Group::default(); 8];
        for (g, &(n, mask)) in groups.iter_mut().zip(&s.groups) {
            if flux * mask > limit {
                return None;
            }
            *g = Group::new(s, flux * mask, n);
        }
        let mut branch = Self {
            count: s.count,
            len: s.groups.len(),
            r: s.r,
            rs: s.rs,
            block: s.block,
            bypass: s.bypass,
            groups,
            cutoff: 0.,
            knees: [(0., 0.); 8],
        };
        if s.groups.len() > 1 {
            // An operating voltage below a lower bound on open-circuit
            // voltage does not need the exact cutoff. Never expose this
            // bound to MPPT or a bus that samples multiple voltages.
            let floor = branch
                .groups()
                .iter()
                .fold(-s.block, |v, g| v + g.n * g.open_floor(s.bypass));
            let conducting = bus.is_some_and(|v| v < floor);
            branch.cutoff = if conducting { floor } else { -s.block };
            for (j, g) in groups[..s.groups.len()].iter().enumerate() {
                let key = (*g, s.rs, s.bypass);
                let (open, i) = if shared.key == Some(key) && (conducting || shared.open > 0.) {
                    (shared.open, shared.amps)
                } else {
                    let open = if conducting {
                        0.
                    } else {
                        g.voltage(0., s.bypass, s.rs).0
                    };
                    let amps = g.at_voltage(g.n * s.rs, -s.bypass);
                    if s.groups[j].1 == 1. {
                        *shared = SharedGroup {
                            key: Some(key),
                            open,
                            amps,
                        };
                    }
                    (open, amps)
                };
                if !conducting {
                    branch.cutoff += open;
                }
                // When i >= il, voltage() either clamps or starts its root
                // at zero with nonpositive residual. Hence u <= 0. Every
                // other junction is bounded by its own root ceiling. Sum
                // in string order, dropping only nonpositive losses.
                let upper = if bus.is_some() && i >= g.il {
                    branch
                        .groups()
                        .iter()
                        .enumerate()
                        .fold(
                            -s.block,
                            |v, (k, h)| if k == j { v } else { v + h.n * h.hi },
                        )
                } else {
                    f64::INFINITY
                };
                let knee = if bus.is_some_and(|v| v >= upper) {
                    upper
                } else {
                    branch.voltage(i).0
                };
                branch.knees[j] = (knee, i);
            }
        }
        Some(branch)
    }
    fn groups(&self) -> &[Group] {
        &self.groups[..self.len]
    }
    fn voltage(&self, i: f64) -> Jet {
        let s = self;
        let mut out = (-s.block - s.r * i, -s.r, 0.);
        for g in self.groups() {
            let (v, d, d2) = g.voltage(i, s.bypass, s.rs);
            out.0 += v;
            out.1 += d;
            out.2 += d2;
        }
        out
    }
    fn branch<const DERIVATIVES: bool>(&self, v: f64) -> Jet {
        let s = self;
        if let [g] = self.groups() {
            let i = g.at_voltage(s.r, v + s.block);
            if !DERIVATIVES || i <= 0. {
                return (i, 0., 0.);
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
                if !DERIVATIVES {
                    return (i, 0., 0.);
                }
                let (_, d, d2) = g.diode((target + r * i) / g.n);
                let z = g.n - r * d;
                return (i, d / z, g.n * d2 / (z * z * z));
            }
        } else {
            return (0., 0., 0.);
        }
        if let [x, y] = self.groups() {
            let (weak, strong) = if x.il <= y.il { (x, y) } else { (y, x) };
            return pair::<DERIVATIVES>(weak, strong, hi, s.r, s.rs, s.bypass, v + s.block);
        }
        let i = root(lo, hi, hi, |i| {
            let (u, d, _) = self.voltage(i);
            (u - v, d)
        });
        let (_, d, d2) = self.voltage(i);
        (i, 1. / d, -d2 / (d * d * d))
    }
    fn single(&self, g: &Group, low: f64, high: f64) -> (f64, f64) {
        let s = self;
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

fn pair<const DERIVATIVES: bool>(
    weak: &Group,
    strong: &Group,
    hi: f64,
    harness: f64,
    rs: f64,
    bypass: f64,
    target: f64,
) -> Jet {
    let n = weak.n;
    let r = harness + (n + strong.n) * rs;

    // Eliminate the other junction by Kirchhoff's voltage law.
    // The higher-current group must supply at least this voltage.
    let floor = strong.voltage(hi, bypass, rs).0 + strong.n * rs * hi;
    let upper = weak.hi.min((target + r * hi - floor) / n);
    let residual = |u: f64| {
        let (i, d, _) = weak.diode(u);
        let other = (target + r * i - n * u) / strong.n;
        if other > strong.hi {
            return (1., 0., i);
        }
        let (j, e, _) = strong.diode(other);
        (i - j, d - e * (r * d - n) / strong.n, i)
    };
    let (u, current) = solve(rs * hi - bypass / n, upper, upper, residual);
    if !DERIVATIVES {
        return (current.unwrap_or_else(|| weak.diode(u).0).max(0.), 0., 0.);
    }
    let (i, d, d2) = weak.diode(u);
    let (_, e, e2) = strong.diode((target + r * i - n * u) / strong.n);
    let p = n / d + strong.n / e - r;
    let q = -n * d2 / (d * d * d) - strong.n * e2 / (e * e * e);
    (i.max(0.), 1. / p, -q / (p * p * p))
}

// A high fixed bus needs only the weaker knee current when both
// groups conduct. Do not construct a sweep of the whole IV curve.
fn fixed_current(
    s: &Layout,
    flux: f64,
    limit: f64,
    v: f64,
    shared: &mut SharedGroup,
) -> Option<f64> {
    if let [(n, mask)] = s.groups.as_slice() {
        let irradiance = flux * mask;
        if irradiance > limit {
            return None;
        }
        return Some(Group::new(s, irradiance, *n).at_voltage(s.r, v + s.block));
    }
    if let [(n, x), (m, y)] = s.groups.as_slice() {
        if flux * x > limit || flux * y > limit {
            return None;
        }
        let a = Group::new(s, flux * x, *n);
        let b = Group::new(s, flux * y, *m);
        let (weak, strong) = if a.il <= b.il { (&a, &b) } else { (&b, &a) };
        if v < -s.block + a.n * a.open_floor(s.bypass) + b.n * b.open_floor(s.bypass)
            && v >= -s.block + (a.n * a.hi).max(b.n * b.hi)
            && s.bypass > strong.n * s.rs * strong.il + 1e-6
        {
            let hi = weak.at_voltage(weak.n * s.rs, -s.bypass);
            // For the stronger group the reverse-voltage residual is
            // strictly negative at all u >= 0, hence its transition
            // current is at least il. Here i0 <= il/4, k*hi <= il/4
            // and n*rs*il < bypass, so |slope| <= n + 2*bypass/a.
            // With hi <= 160*a, a <= 12, n <= 256 and bypass <= 10,
            // 1e-6 V exceeds the residual at the Newton step tolerance.
            if hi >= weak.il && hi <= strong.il {
                return Some(pair::<false>(weak, strong, hi, s.r, s.rs, s.bypass, v + s.block).0);
            }
        }
    }
    Some(
        Branch::build(s, flux, limit, Some(v), shared)?
            .branch::<false>(v)
            .0,
    )
}

fn parallel(strings: &[Branch], v: f64) -> Jet {
    let mut out = (0., 0., 0.);
    for s in strings {
        let (x, p, q) = s.branch::<true>(v);
        let count = s.count as f64;
        out.0 += count * x;
        out.1 += count * p;
        out.2 += count * q;
    }
    out
}

impl Channel {
    fn operating_point(&self, strings: &[Branch], edges: &mut Vec<f64>) -> (f64, f64) {
        if let [s] = strings {
            if let [g] = s.groups() {
                return s.single(g, self.lo, self.hi);
            }
        }
        edges.clear();
        edges.extend([self.lo, self.hi]);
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

#[derive(Default)]
/// Reusable curve storage and ordered switching voltages for a direct bus.
pub struct Field {
    strings: Vec<Branch>,
    pub edges: Vec<f64>,
}

impl Prepared {
    pub fn watts(
        &self,
        flux: f64,
        ray: [f64; 3],
        panels: &[Panel],
        rotation: Option<Rotation>,
    ) -> Option<f64> {
        self.evaluate(flux, ray, panels, rotation, &mut Field::default())
    }
    pub fn evaluate(
        &self,
        flux: f64,
        ray: [f64; 3],
        panels: &[Panel],
        rotation: Option<Rotation>,
        field: &mut Field,
    ) -> Option<f64> {
        self.outputs(flux, ray, panels, rotation, field, |_, _| {})
    }
    pub(super) fn outputs(
        &self,
        flux: f64,
        ray: [f64; 3],
        panels: &[Panel],
        rotation: Option<Rotation>,
        field: &mut Field,
        mut record: impl FnMut(f64, f64),
    ) -> Option<f64> {
        let mut total = 0.;
        let mut shared = SharedGroup::default();
        let cell = &self.cell;
        for ch in &self.channels {
            let branch = |s: &Layout| {
                let &((x, y, z), _) = panels.get(s.panel)?;
                let normal = rotation.map_or([x, y, z], |rows| rows.map(|row| dot(row, [x, y, z])));
                let cosine = dot(normal, ray).clamp(-1., 1.);
                Some(cell.projected(flux, cosine))
            };
            let (v, i) = if ch.lo == ch.hi {
                let mut current = 0.;
                for s in ch.strings.layouts() {
                    current += s.count as f64
                        * fixed_current(s, branch(s)?, cell.max_group_w_m2, ch.lo, &mut shared)?;
                }
                (ch.lo, current)
            } else if let [s] = ch.strings.layouts() {
                ch.operating_point(
                    &[Branch::new(s, branch(s)?, cell.max_group_w_m2)?],
                    &mut field.edges,
                )
            } else {
                field.strings.clear();
                for s in ch.strings.layouts() {
                    field.strings.push(Branch::build(
                        s,
                        branch(s)?,
                        cell.max_group_w_m2,
                        None,
                        &mut shared,
                    )?);
                }
                ch.operating_point(&field.strings, &mut field.edges)
            };
            record(v, i);
            let accepted = (v * i * ch.tracking).min(ch.input.min(v * ch.amps));
            total += (accepted * ch.eff).min(ch.output);
        }
        (0. ..=1e12).contains(&total).then_some(total)
    }
}

// A direct bus has one voltage, even across differently illuminated channels.
// Build every string and its regime boundaries once per illumination sample.
#[derive(Clone, Debug)]
/// Prepared strings for a caller that solves the bus voltage externally.
pub struct Direct {
    cell: Optics,
    strings: Strings,
}
impl Direct {
    /// Consume trusted, validated strings at operating temperature, with
    /// resistance already folded for single groups.
    pub fn from_operating(cell: Optics, strings: Vec<OperatingString>) -> Self {
        Self {
            cell,
            strings: Strings(strings.into_iter().map(Into::into).collect()),
        }
    }
    pub fn strings(&self) -> &Strings {
        &self.strings
    }
    pub fn strings_mut(&mut self) -> &mut Strings {
        &mut self.strings
    }

    pub fn field(
        &self,
        flux: f64,
        ray: [f64; 3],
        panels: &[Panel],
        rotation: Option<Rotation>,
        field: &mut Field,
    ) -> Option<()> {
        let Field { strings, edges } = field;
        strings.clear();
        edges.clear();
        let mut shared = SharedGroup::default();
        for s in self.strings.layouts() {
            let &((x, y, z), _) = panels.get(s.panel)?;
            let normal = rotation.map_or([x, y, z], |rows| rows.map(|row| dot(row, [x, y, z])));
            let cosine = dot(normal, ray).clamp(-1., 1.);
            let g = self.cell.projected(flux, cosine);
            let b = Branch::build(s, g, self.cell.max_group_w_m2, None, &mut shared)?;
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
        Some(())
    }
}
impl Field {
    pub fn current(&self, v: f64) -> Jet {
        parallel(&self.strings, v)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn last_bisection_is_the_scalar_zero_budget_iterate() {
        // Force bisection toward zero so relative convergence never fires.
        let calls = std::cell::Cell::new(0);
        let (x, value) = solve(0., 1e30, 0.5e30, |_| {
            calls.set(calls.get() + 1);
            (-1., 0., ())
        });
        assert_eq!(x, 0.5e30 * 2f64.powi(-80));
        assert_eq!(calls.get(), 80);
        let i = std::cell::Cell::new(0);
        assert_eq!(
            root(0., 1e30, 0.5e30, |_| {
                i.set(i.get() + 1);
                (if i.get() == 80 { 0. } else { -1. }, 0.)
            }),
            2. * x
        );
        assert_eq!(value, None);
    }
    #[test]
    fn fixed_bus_above_either_group_knee_avoids_the_sweep() {
        // Match the two-group fixed-voltage case in the public replay.
        let cell = CellReference {
            reference_k: 301.,
            min_k: 190.,
            max_k: 405.,
            photocurrent_a: 0.53,
            open_circuit_v: 2.72,
            modified_ideality_v: 0.081,
            photocurrent_a_per_k: 0.00032,
            open_circuit_v_per_k: -0.006,
            shunt_ohm: 900.,
            series_ohm: 0.08,
            reference_w_m2: 1361.,
        };
        let layout = Layout {
            panel: 0,
            count: 1,
            groups: vec![(8, 1.), (8, 0.8)],
            r: 0.08,
            rs: cell.series_ohm,
            block: 0.35,
            bypass: 0.5,
            node: None,
            junction: cell.translate(301.).unwrap(),
        };
        let mut shared = SharedGroup::default();
        let i = fixed_current(&layout, 1000., 1700., 28., &mut shared).unwrap();
        // A full branch always caches the unmasked group's knee.
        assert!(shared.key.is_none());
        let sweep = Branch::build(&layout, 1000., 1700., Some(28.), &mut shared).unwrap();
        assert!(shared.key.is_some());
        assert_eq!(i.to_bits(), sweep.branch::<false>(28.).0.to_bits());
    }

    #[test]
    fn fixed_voltage_matches_full_sweep_at_transitions_and_interior() {
        let mut shared = SharedGroup::default();
        let mut s = Layout {
            panel: 0,
            count: 1,
            groups: vec![],
            r: 0.08,
            rs: 0.08,
            block: 0.35,
            bypass: 0.5,
            node: None,
            junction: Junction {
                reference_w_m2: 1361.,
                photocurrent_a: 0.54664,
                saturation_current_a: 5.4e-12,
                shunt_ohm: 900.,
                modified_ideality_v: 0.095,
            },
        };
        for rs in [0., 0.08, 1.] {
            s.rs = rs;
            for mask in [0., 1e-12, 0.01, 0.3, 0.79, 0.99999, 1.] {
                for groups in [
                    vec![(16, mask)],
                    vec![(8, 1.), (8, mask)],
                    vec![(8, mask), (8, 1.)],
                    vec![(8, 1.), (8, mask), (8, 1.)],
                ] {
                    s.groups = groups;
                    for flux in [0., 0.01, 100., 1200., 1361.] {
                        let full = Branch::new(&s, flux, 1700.).unwrap();
                        let edges = full.knees[..s.groups.len()].iter().map(|k| k.0).chain([
                            full.cutoff,
                            29.887,
                            0.,
                            10.,
                            40.,
                        ]);
                        for edge in edges {
                            for v in [edge.next_down(), edge, edge.next_up()] {
                                let expected = full.branch::<true>(v).0;
                                let actual =
                                    fixed_current(&s, flux, 1700., v, &mut shared).unwrap();
                                assert_eq!(
                                    expected.to_bits(),
                                    actual.to_bits(),
                                    "rs {rs} mask {mask} flux {flux} v {v}"
                                );
                            }
                        }
                    }
                }
            }
        }
    }

    // Exercise both the single-voltage filter and the full curve used
    // by MPPT and the direct bus. Recompute every knee independently.
    #[test]
    fn seeded_string_sweep() {
        let mut seed = 0x7249_8517_u64;
        let mut draw = || {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
            (seed >> 11) as f64 / (1u64 << 53) as f64
        };
        let cases = if cfg!(debug_assertions) { 256 } else { 50_000 };
        let mut shared = SharedGroup::default();
        for k in 0..cases {
            let n = match k % 5 {
                0 => 1,
                1 => 256,
                _ => 1 + (draw() * 256.) as usize,
            };
            let mask = match (k / 5) % 5 {
                0 => 0.,
                1 => 1e-12,
                2 => 1.,
                _ => draw(),
            };
            let mut groups = vec![(n, 1.), (n, mask)];
            if k % 3 == 0 {
                groups.reverse();
            }
            if k % 7 == 0 {
                groups.push((n, 1.));
            }
            let il = 10_f64.powf(4. * draw() - 3.);
            let s = Layout {
                panel: 0,
                count: 1,
                groups,
                r: draw(),
                rs: 10_f64.powf(4. * draw() - 4.),
                block: draw(),
                bypass: draw() * 2.,
                node: None,
                junction: Junction {
                    reference_w_m2: 1361.,
                    photocurrent_a: il,
                    saturation_current_a: il * (-1. - 165. * draw()).exp(),
                    shunt_ohm: 10_f64.powf(8. * draw()),
                    modified_ideality_v: 10_f64.powf(3. * draw() - 3.),
                },
            };
            let flux = 1. + draw() * 1699.;
            let mut full = Branch::new(&s, flux, 1700.).unwrap();
            full.cutoff = full.voltage(0.).0;
            for j in 0..full.len {
                let g = full.groups[j];
                let i = g.at_voltage(g.n * s.rs, -s.bypass);
                full.knees[j] = (full.voltage(i).0, i);
            }
            let sweep = Branch::build(&s, flux, 1700., None, &mut shared).unwrap();
            assert_eq!(sweep.cutoff.to_bits(), full.cutoff.to_bits());
            for (a, b) in sweep.knees.iter().zip(full.knees) {
                assert_eq!(
                    (a.0.to_bits(), a.1.to_bits()),
                    (b.0.to_bits(), b.1.to_bits())
                );
            }
            let floor = full
                .groups()
                .iter()
                .fold(-s.block, |v, g| v + g.n * g.open_floor(s.bypass));
            let edges = full.knees[..full.len]
                .iter()
                .map(|k| k.0)
                .chain([full.cutoff, floor, draw() * full.cutoff.max(0.)])
                .filter(|v| v.is_finite());
            for edge in edges {
                for v in [edge.next_down(), edge, edge.next_up()] {
                    let expected = full.branch::<true>(v).0;
                    let actual = fixed_current(&s, flux, 1700., v, &mut shared).unwrap();
                    assert_eq!(actual.to_bits(), expected.to_bits(), "case {k}, v={v}");
                }
            }
        }
    }
}
