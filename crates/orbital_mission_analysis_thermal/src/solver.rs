//! Alexander SDIRK2 with step doubling and a frozen Jacobian per step.
use super::*;
const G: f64 = 0.2928932188134524;
type Matrix = [Vector; MAX];
pub(crate) struct Controls<'a> {
    pub bounds: &'a [Vec<Bound>],
    pub tolerance: f64,
    pub budget: usize,
    pub compact: bool,
}
fn fourth(t: f64) -> f64 {
    t * t * (t * t)
}
fn cube(t: f64) -> f64 {
    t * t * t
}

struct System<'a> {
    nodes: &'a [Coefficients],
    edges: &'a [Coupling],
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
    fn stage(
        &self,
        base: &Vector,
        mut x: Vector,
        mut b: Vector,
        d: f64,
        lu: &Matrix,
        tol: f64,
    ) -> Option<Vector> {
        let n = self.nodes.len();
        for iteration in 0..8 {
            if iteration != 0 {
                b = self.rates(&x);
            }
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
    fn step<const COMPACT: bool>(
        &self,
        t: Vector,
        h: f64,
        tol: f64,
        cache: &mut Factor,
        initial_rate: Vector,
    ) -> Option<(Vector, f64)> {
        let d = h * G;
        if !cache.linear || cache.d != d {
            self.factor(&t, d, &mut cache.lu);
            if cache.linear {
                cache.d = d;
            }
        }
        let p = self.stage(&t, t, initial_rate, d, &cache.lu, tol)?;
        // The first Newton iterate is p, whose rates also form the stage base.
        let rate = self.rates(&p);
        let mut base = [0.; MAX];
        for i in 0..self.nodes.len() {
            base[i] = t[i] + h * (1. - G) * rate[i];
        }
        let y = self.stage(&base, p, rate, d, &cache.lu, tol)?;
        if COMPACT {
            return Some((y, 0.));
        }
        let loss = |v: &Vector| {
            self.nodes
                .iter()
                .zip(v)
                .map(|(&(_, _, k, s, r), &x)| k * (x - s) + r * fourth(x))
                .sum::<f64>()
        };
        let rejected = h * ((1. - G) * loss(&p) + G * loss(&y));
        rejected.is_finite().then_some((y, rejected))
    }

    #[inline]
    fn solve<const COMPACT: bool>(
        &self,
        mut t: Vector,
        dt: f64,
        net: &Controls,
        cache: &mut [Factor; 2],
        forced: &[bool; MAX],
    ) -> Result<Scan, Failure> {
        let n = self.nodes.len();
        let rate = self.rates(&t);
        let total: f64 = self
            .nodes
            .iter()
            .zip(rate)
            .map(|(node, v)| node.0 * v.abs())
            .sum();
        let mut scan = Scan::new(t, net, self.nodes, dt * total, forced);
        if n == 1 && self.nodes[0].4 == 0. {
            scan.analytic(self.nodes[0], dt, net)?;
            return Ok(scan);
        }
        if dt == 0. {
            return Ok(scan);
        }
        let mut f0 = rate;
        let mut retries = 0;
        let mut h = dt;
        let mut elapsed = 0.;
        let tol = (net.tolerance * 0.001).min(1e-10);
        for _ in 0..net.budget {
            let mut trial = || {
                let (full, _) = self.step::<COMPACT>(t, h, tol, &mut cache[0], f0)?;
                let (mid, l1) = self.step::<COMPACT>(t, h / 2., tol, &mut cache[1], f0)?;
                let fm = self.rates(&mid);
                let (y, l2) = self.step::<COMPACT>(mid, h / 2., tol, &mut cache[1], fm)?;
                let error = (0..n).map(|i| (y[i] - full[i]).abs()).fold(0., f64::max) / 3.;
                (error <= net.tolerance).then_some((mid, y, error, l1, l2, fm))
            };
            if let Some((mid, y, error, l1, l2, fm)) = trial() {
                scan.endpoints(&mid, &y, net)?;
                if let Some(loss) = &mut scan.rejected_j {
                    *loss = *loss + l1 + l2;
                }
                scan.accepted += 2;
                if scan.any {
                    let f1 = self.rates(&y);
                    scan.piece((elapsed, h / 2.), (&t, &f0), (&mid, &fm), net)?;
                    scan.piece((elapsed + h / 2., h / 2.), (&mid, &fm), (&y, &f1), net)?;
                    f0 = f1;
                }
                t = y;
                if h == dt - elapsed || elapsed + h == dt {
                    scan.temperatures = t;
                    scan.retries = retries;
                    return Ok(scan);
                }
                if !scan.any {
                    f0 = self.rates(&y);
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
        Err(Failure::Integration {
            trials: net.budget,
            retries,
        })
    }
}
struct Factor {
    linear: bool,
    d: f64,
    lu: Box<Matrix>,
}
pub fn earth_view_factor(k: f64, u: f64) -> f64 {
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

/// Direct, albedo, Earth IR and background input in watts. Inputs are
/// projected direct power before shadowing, visible fraction, Earth view
/// factor, nonnegative solar zenith cosine and three unprojected powers.
pub fn diffuse_flux(
    direct: f64,
    visible: f64,
    view: f64,
    zenith: f64,
    albedo: f64,
    ir: f64,
    space: f64,
) -> f64 {
    direct * visible + albedo * view * zenith + ir * view + space * (1. - view)
}

/// Exact linear singleton, with the ground series for weak rejection.
/// Returns (final kelvin, rejected joules).
pub fn evolve(t: f64, q: f64, k: f64, c: f64, sink: f64, dt: f64) -> (f64, f64) {
    let x = k * dt / c;
    let y = if k == 0. {
        t + q * dt / c
    } else if x < 1e-4 {
        let phi = 1. - x / 2. + x * x / 6. - x * x * x / 24. + x * x * x * x / 120.;
        t + (q - k * (t - sink)) * dt / c * phi
    } else {
        let decay = (-x).exp();
        t * decay + (sink + q / k) * (1. - decay)
    };
    (y, q * dt - c * (y - t))
}

/// Scratch storage for repeated solves with fixed ordered couplings.
/// The only cached quantity is the linear LU, keyed by capacities,
/// conductances and step length. No physical state lives here.
pub struct Integrator {
    edges: Vec<Coupling>,
    key: Vec<(f64, f64)>,
    cache: [Factor; 2],
    tolerance: f64,
    budget: usize,
}
impl Integrator {
    pub fn new(
        n: usize,
        edges: Vec<Coupling>,
        tolerance: f64,
        budget: usize,
    ) -> Result<Self, Failure> {
        if !(1..=MAX).contains(&n)
            || edges.len() > 496
            || !(1e-12..=1.).contains(&tolerance)
            || !(1..=4096).contains(&budget)
        {
            return Err(Failure::Invalid);
        }
        let mut seen = [0u32; MAX];
        for &(i, j, g, r) in &edges {
            if i >= j || j >= n || !nonnegative(g) || !nonnegative(r) || seen[i] & (1 << j) != 0 {
                return Err(Failure::Invalid);
            }
            seen[i] |= 1 << j;
        }
        Ok(Self {
            edges,
            key: vec![(0., 0.); n],
            cache: std::array::from_fn(|_| Factor {
                linear: false,
                d: -1.,
                lu: Box::new([[0.; MAX]; MAX]),
            }),
            tolerance,
            budget,
        })
    }

    /// Integrate one held row. Supply survival cold/hot bounds, then
    /// operating cold/hot if active. Compact screening returns DenseLimit
    /// on a new violation so a caller can replay for complete evidence.
    /// It omits energy and first crossings and only returns outside times
    /// when at least one node needed dense output.
    #[inline]
    pub fn solve(
        &mut self,
        nodes: &[Coefficients],
        temperatures: &[f64],
        dt: f64,
        bounds: &[Vec<Bound>],
        compact: bool,
    ) -> Result<Scan, Failure> {
        self.prepare(nodes, bounds)?;
        self.integrate(nodes, temperatures, dt, bounds, compact)
    }

    fn prepare(&mut self, nodes: &[Coefficients], bounds: &[Vec<Bound>]) -> Result<(), Failure> {
        let n = self.key.len();
        if nodes.len() != n
            || bounds.len() != n
            || nodes.iter().any(|&(c, q, k, s, r)| {
                !positive(c)
                    || !q.is_finite()
                    || !nonnegative(k)
                    || !nonnegative(s)
                    || !nonnegative(r)
            })
            || bounds.iter().any(|row| {
                !matches!(row.len(), 2 | 4)
                    || row.iter().enumerate().any(|(j, &(sign, v, out, _))| {
                        sign != if j % 2 == 0 { 1. } else { -1. }
                            || !positive(v)
                            || !nonnegative(out)
                    })
                    || row[0].1 > row[1].1
                    || (row.len() == 4
                        && (row[2].1 < row[0].1 || row[3].1 > row[1].1 || row[2].1 > row[3].1))
            })
        {
            return Err(Failure::Invalid);
        }
        let linear = self.edges.iter().all(|e| e.3 == 0.) && nodes.iter().all(|v| v.4 == 0.);
        let mut changed = false;
        for (key, &(c, _, k, _, _)) in self.key.iter_mut().zip(nodes) {
            changed |= *key != (c, k);
            *key = (c, k);
        }
        for f in &mut self.cache {
            if changed || !f.linear {
                f.d = -1.;
            }
            f.linear = linear;
        }
        Ok(())
    }

    /// Bind coefficients and active bands once for repeated compact
    /// screening. Only input power and interval duration can change.
    pub fn screen(
        mut self,
        nodes: Vec<Coefficients>,
        bounds: Vec<Vec<Bound>>,
    ) -> Result<Screen, Failure> {
        self.prepare(&nodes, &bounds)?;
        Ok(Screen {
            solver: self,
            nodes,
            bounds,
        })
    }

    #[inline]
    fn integrate(
        &mut self,
        nodes: &[Coefficients],
        temperatures: &[f64],
        dt: f64,
        bounds: &[Vec<Bound>],
        compact: bool,
    ) -> Result<Scan, Failure> {
        let n = nodes.len();
        if temperatures.len() != n || !nonnegative(dt) || temperatures.iter().any(|&t| !positive(t))
        {
            return Err(Failure::Invalid);
        }
        let sys = System {
            nodes,
            edges: &self.edges,
        };
        let controls = Controls {
            bounds,
            tolerance: self.tolerance,
            budget: self.budget,
            compact,
        };
        let mut t = [0.; MAX];
        t[..n].copy_from_slice(temperatures);
        if compact {
            return sys.solve::<true>(t, dt, &controls, &mut self.cache, &[false; MAX]);
        }
        let mut scan = sys.solve::<false>(t, dt, &controls, &mut self.cache, &[false; MAX])?;
        // Numerical endpoints can escape the exact-flow reach bound by
        // rounding. Repeat with just these extra nodes resolved from t=0.
        if scan.missed.contains(&true) {
            scan = sys.solve::<false>(t, dt, &controls, &mut self.cache, &scan.missed)?;
        }
        Ok(scan)
    }
}

/// Fixed thermal coefficients, active limits and accumulated outside times.
/// Start a fresh screen when the mode, phase or any coefficient changes.
pub struct Screen {
    solver: Integrator,
    nodes: Vec<Coefficients>,
    bounds: Vec<Vec<Bound>>,
}
impl Screen {
    /// Replace the complete heat vector in watts. Advance outside times
    /// only on success. On DenseLimit, resolve this row with full evidence.
    #[inline]
    pub fn advance(
        &mut self,
        temperatures: &[f64],
        dt: f64,
        heat: &[f64],
    ) -> Result<Scan, Failure> {
        if heat.len() != self.nodes.len() {
            return Err(Failure::Invalid);
        }
        for (node, &q) in self.nodes.iter_mut().zip(heat) {
            if !q.is_finite() {
                return Err(Failure::Invalid);
            }
            node.1 = q;
        }
        let scan = self
            .solver
            .integrate(&self.nodes, temperatures, dt, &self.bounds, true)?;
        if scan.any {
            for (bounds, totals) in self.bounds.iter_mut().zip(&scan.outside) {
                for (bound, &total) in bounds.iter_mut().zip(totals) {
                    bound.2 = total;
                }
            }
        }
        Ok(scan)
    }
}
