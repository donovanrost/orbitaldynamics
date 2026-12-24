//! Compact thermal replay. Commit only complete supported intervals. A
//! reachable limit returns to the scalar dense-output search before commit.
use super::{decode, dot, geometry, grid, motion, Binary, Handle, Model, Panel, Summary};

const MAX: usize = 32;
const G: f64 = 0.2928932188134524;
type Vector = [f64; MAX];
type Matrix = [Vector; MAX];
type Node = (f64, f64, f64, f64, f64);
type Edge = (usize, usize, f64, f64);
type Heater = (usize, f64, f64, f64, bool);
type Surface = (usize, (f64, f64, f64), f64, f64, f64, f64, f64);
type Battery = (Model, Vec<Panel>, (f64, f64), (f64, f64, f64));

#[derive(rustler::NifMap)]
struct Network {
    nodes: Vec<Node>,
    edges: Vec<Edge>,
    limits: Vec<(f64, f64)>,
    heaters: Vec<Heater>,
    surfaces: Vec<Surface>,
    radii: Option<(f64, f64)>,
    tolerance: f64,
    budget: usize,
}
#[derive(rustler::NifMap)]
struct Report {
    temperatures: Vec<f64>,
    lows: Vec<f64>,
    highs: Vec<f64>,
    latches: Vec<bool>,
    joules: f64,
    retries: usize,
    count: usize,
    last: f64,
    battery: Option<Summary>,
}

fn fourth(t: f64) -> f64 {
    t * t * (t * t)
}
fn cube(t: f64) -> f64 {
    t * t * t
}

struct System<'a> {
    nodes: &'a [Node],
    edges: &'a [Edge],
}
impl System<'_> {
    fn rates(&self, t: &Vector) -> Vector {
        let mut w = [0.; MAX];
        for (i, &(_, q, k, s, r)) in self.nodes.iter().enumerate() {
            w[i] = q - (k * (t[i] - s) + r * fourth(t[i]));
        }
        for &(i, j, g, r) in self.edges {
            let f = g * (t[i] - t[j]) + r * (fourth(t[i]) - fourth(t[j]));
            w[i] -= f;
            w[j] += f;
        }
        for (x, node) in w.iter_mut().zip(self.nodes) {
            *x /= node.0;
        }
        w
    }
    fn factor(&self, t: &Vector, d: f64, a: &mut Matrix) {
        let n = self.nodes.len();
        for (i, &(c, _, k, _, r)) in self.nodes.iter().enumerate() {
            a[i][..n].fill(0.);
            a[i][i] = c + d * (k + 4. * r * cube(t[i]));
        }
        for &(i, j, g, r) in self.edges {
            let u = d * (g + 4. * r * cube(t[i]));
            let v = d * (g + 4. * r * cube(t[j]));
            a[i][i] += u;
            a[j][j] += v;
            a[i][j] -= v;
            a[j][i] -= u;
        }
        for i in 0..n {
            for j in i + 1..n {
                a[j][i] /= a[i][i];
                for k in i + 1..n {
                    a[j][k] -= a[j][i] * a[i][k];
                }
            }
        }
    }
    fn stage(&self, base: &Vector, mut x: Vector, d: f64, lu: &Matrix, tol: f64) -> Option<Vector> {
        let n = self.nodes.len();
        for _ in 0..8 {
            let mut b = self.rates(&x);
            for i in 0..n {
                b[i] = self.nodes[i].0 * (base[i] + d * b[i] - x[i]);
                for j in 0..i {
                    b[i] -= lu[i][j] * b[j];
                }
            }
            let mut done = true;
            for i in (0..n).rev() {
                for j in i + 1..n {
                    b[i] -= lu[i][j] * b[j];
                }
                b[i] /= lu[i][i];
                x[i] += b[i];
                if !x[i].is_finite() || x[i] <= 0. {
                    return None;
                }
                done &= b[i].abs() <= tol;
            }
            if done {
                return Some(x);
            }
        }
        None
    }
    fn step(&self, t: Vector, h: f64, tol: f64, cache: &mut Factor) -> Option<Vector> {
        let d = h * G;
        if cache.d != d {
            self.factor(&t, d, &mut cache.lu);
            if cache.linear {
                cache.d = d;
            }
        }
        let p = self.stage(&t, t, d, &cache.lu, tol)?;
        let mut base = self.rates(&p);
        for i in 0..self.nodes.len() {
            base[i] = t[i] + h * (1. - G) * base[i];
        }
        self.stage(&base, p, d, &cache.lu, tol)
    }

    fn solve(
        &self,
        mut t: Vector,
        dt: f64,
        net: &Network,
        cache: &mut [Factor; 2],
    ) -> Option<(Vector, Vector, Vector, usize)> {
        let n = self.nodes.len();
        let rate = self.rates(&t);
        let total: f64 = self
            .nodes
            .iter()
            .zip(rate)
            .map(|(node, v)| node.0 * v.abs())
            .sum();
        for (i, &(lo, hi)) in net.limits.iter().enumerate() {
            let reach = dt * total / self.nodes[i].0;
            if t[i] - lo <= reach || hi - t[i] <= reach {
                return None;
            }
        }
        let mut lo = t;
        let mut hi = t;
        let mut retries = 0;
        let mut h = dt;
        let mut elapsed = 0.;
        let tol = (net.tolerance * 0.001).min(1e-10);
        for _ in 0..net.budget {
            let mut trial = || {
                let full = self.step(t, h, tol, &mut cache[0])?;
                let mid = self.step(t, h / 2., tol, &mut cache[1])?;
                let y = self.step(mid, h / 2., tol, &mut cache[1])?;
                let error = (0..n).map(|i| (y[i] - full[i]).abs()).fold(0., f64::max) / 3.;
                (error <= net.tolerance).then_some((mid, y, error))
            };
            if let Some((mid, y, error)) = trial() {
                for i in 0..n {
                    lo[i] = lo[i].min(mid[i]).min(y[i]);
                    hi[i] = hi[i].max(mid[i]).max(y[i]);
                    if lo[i] < net.limits[i].0 || hi[i] > net.limits[i].1 {
                        return None;
                    }
                }
                t = y;
                if h == dt - elapsed || elapsed + h == dt {
                    return Some((t, lo, hi, retries));
                }
                elapsed += h;
                if error < net.tolerance / 8. {
                    h *= 2.;
                }
                h = h.min(dt - elapsed);
            } else {
                retries += 1;
                h /= 2.;
            }
        }
        None
    }
}
struct Factor {
    linear: bool,
    d: f64,
    lu: Box<Matrix>,
}
fn view(k: f64, u: f64) -> f64 {
    if u >= k {
        return k * k * u.min(1.);
    }
    if u <= -k {
        return 0.;
    }
    let c = (1. - k * k).sqrt();
    let v = (1. - u * u).sqrt();
    let x = (-c * u / (k * v)).clamp(-1., 1.);
    (((c / v).min(1.).acos() - c * (k * k - u * u).sqrt() + k * k * u * x.acos())
        / std::f64::consts::PI)
        .max(0.)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn thermal(
    source: Option<Handle>,
    span: grid::Span,
    boundaries: Binary,
    net: Network,
    command: Option<motion::Command>,
    battery: Option<Battery>,
    state: (Vec<f64>, Vec<bool>, f64),
) -> Option<Report> {
    let (temps, latches, joules) = state;
    let n = net.nodes.len();
    if !(1..=MAX).contains(&n)
        || temps.len() != n
        || net.limits.len() != n
        || latches.len() != net.heaters.len()
        || net.heaters.len() > 16
        || net.edges.len() > 496
        || net.surfaces.len() > 32
        || net.budget > 4096
        || net.edges.iter().any(|e| e.0 >= n || e.1 >= n)
        || net.heaters.iter().any(|h| h.0 >= n)
        || net.surfaces.iter().any(|s| s.0 >= n)
        || battery.as_ref().is_some_and(|b| b.1.len() > 32)
    {
        return None;
    }
    let source = source.map(decode).transpose().ok()?;
    let times = grid::epochs(span, &boundaries)?;
    let mut t = [0.; MAX];
    t[..n].copy_from_slice(&temps);
    let mut out = Report {
        temperatures: temps.clone(),
        lows: temps.clone(),
        highs: temps,
        latches,
        joules,
        retries: 0,
        count: 0,
        last: span.0,
        battery: battery.as_ref().map(|b| Summary::new(b.3, span.0)),
    };
    let linear = net.edges.iter().all(|e| e.3 == 0.)
        && net.surfaces.iter().all(|s| s.5 == 0.)
        && net.nodes.iter().all(|n| n.4 == 0.);
    let mut cache = std::array::from_fn(|_| Factor {
        linear,
        d: 0.,
        lu: Box::new([[0.; MAX]; MAX]),
    });
    let mut nodes = net.nodes.clone();
    let mut flags = out.latches.clone();
    for &end in &times[1..] {
        let Some(epoch) = grid::midpoint(out.last, end) else {
            break;
        };
        let dt = end - out.last;
        nodes.copy_from_slice(&net.nodes);
        let mut load = 0.;
        for (latch, &(i, on, off, p, enabled)) in flags.iter_mut().zip(&net.heaters) {
            if enabled {
                if t[i] <= on {
                    *latch = true;
                } else if t[i] >= off {
                    *latch = false;
                }
                if *latch {
                    load += p;
                    nodes[i].1 += p;
                }
            }
        }
        let mut watts = 0.;
        if let Some(radii) = net.radii {
            let src = source.as_ref()?;
            let r = src.position(epoch)?;
            let g = geometry(r, src.sun_position(epoch)?, radii)?;
            let fraction = g.visible();
            let rotation = if let Some(cmd) = command {
                Some(motion::rotation(cmd, epoch)?)
            } else {
                None
            };
            let d = dot(r, r).sqrt();
            let nadir = r.map(|x| x * (-1. / d));
            let zenith = (-dot(nadir, g.ray)).max(0.);
            for &(i, (x, y, z), w, albedo, ir, emission, space) in &net.surfaces {
                let normal = rotation.map_or([x, y, z], |rows| rows.map(|row| dot(row, [x, y, z])));
                let f = view(radii.1 / d, dot(nadir, normal));
                let direct = w * dot(normal, g.ray).max(0.) * fraction;
                nodes[i].1 += direct + albedo * f * zenith + ir * f + space * (1. - f);
                nodes[i].4 += emission;
            }
            if let Some((m, panels, _, _)) = &battery {
                watts = m.panel_watts(&g, fraction, panels, rotation)?;
            }
        } else if !net.surfaces.is_empty() || battery.is_some() {
            return None;
        }
        let sys = System {
            nodes: &nodes,
            edges: &net.edges,
        };
        let Some((y, lo, hi, retries)) = sys.solve(t, dt, &net, &mut cache) else {
            break;
        };
        if let Some((m, _, (base, phase), _)) = &battery {
            if !out
                .battery
                .as_mut()?
                .advance(m, watts - (base + load) - phase, end)
            {
                break;
            }
        }
        for i in 0..n {
            out.lows[i] = out.lows[i].min(lo[i]);
            out.highs[i] = out.highs[i].max(hi[i]);
        }
        t = y;
        out.latches.copy_from_slice(&flags);
        out.joules += load * dt;
        out.retries += retries;
        out.count += 1;
        out.last = end;
    }
    out.temperatures.copy_from_slice(&t[..n]);
    Some(out)
}
