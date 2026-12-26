// Choose one bounded product rule per sphere. All use the same error
// estimate, activity measure and fixed fallback.
mod cap;
mod local;

use super::*;
use std::f64::consts::TAU;

pub const TOL: f64 = 1e-6;

#[derive(Default, rustler::NifMap)]
#[rustler(encode)]
pub struct Work {
    calls: usize,
    accepted: usize,
    cap: usize,
    band: usize,
    meridian: usize,
    zero_speed: usize,
    density: usize,
    velocity: usize,
    estimate: usize,
    total_nodes: usize,
    max_nodes: usize,
    max_error: f64,
    tolerance: f64,
}

struct Frame {
    axis: V,
    x: V,
    y: V,
    width: f64,
    speed: f64,
}

enum Guard {
    Density,
    Velocity,
}

enum Plan {
    Cap(cap::Cap),
    Band(Frame),
    Local(local::Local),
}

fn perpendicular(axis: V) -> V {
    axis.cross(&if axis.x.abs() < 0.9 { V::x() } else { V::y() })
        .normalize()
}

fn inward(mean: f64, sigma: f64) -> Option<f64> {
    if mean <= -8. * sigma {
        Some(-mean)
    } else if mean >= 38. * sigma {
        None
    } else {
        let z = mean / sigma;
        let speed = sigma * 0.3989422804014327 * (-0.5 * z * z).exp()
            - 0.5 * mean * libm::erfc(z * std::f64::consts::FRAC_1_SQRT_2);
        Some(speed.max(0.))
    }
}

fn relative_change(parts: [f64; 2], last: [f64; 2]) -> f64 {
    ((parts[0] - last[0]).abs() + (parts[1] - last[1]).abs()) / (parts[0] + parts[1])
}

// Compare the two panels separately to avoid cancellation. Positive flux
// makes the first comparison against zero fail.
fn accept(stats: &mut Stats, parts: [f64; 2], last: [f64; 2]) -> Option<(f64, usize)> {
    let rate = parts[0] + parts[1];
    let error = relative_change(parts, last);
    if !rate.is_normal() || !(0. ..=TOL).contains(&error) {
        return None;
    }
    stats.work.accepted += 1;
    stats.work.max_error = stats.work.max_error.max(error);
    // Preserve the fixed warning's area scale under nonuniform spacing.
    let peak = stats.flux.chunks_exact(2).map(|p| p[0]).fold(0., f64::max);
    let area: f64 = stats
        .flux
        .chunks_exact(2)
        .filter(|p| p[0] > peak * 1e-3)
        .map(|p| p[1])
        .sum();
    Some((rate, (area * 5810. / (2. * TAU)).round() as usize))
}

impl Sphere {
    fn plan(&self) -> Result<Plan, Guard> {
        // Removing the isotropic part leaves the eigenvalue spread unchanged.
        // The spectral diameter is at most sqrt(2) times the Frobenius norm.
        let spread = (self.inv - M::identity() * (self.inv.trace() / 3.)).norm();
        let gradient = self.inv * self.r;
        let range = 2. * self.radius * gradient.norm()
            + self.radius.powi(2) * std::f64::consts::FRAC_1_SQRT_2 * spread;
        if !range.is_finite() {
            return Err(Guard::Density);
        }
        // A narrow lobe can lie between velocity-aligned meridians.
        if range > 40. {
            return cap::Cap::new(self, gradient * self.radius)
                .map(Plan::Cap)
                .ok_or(Guard::Density);
        }
        let speed = self.linear_v.norm();
        // Bound |R nᵀβn| and sqrt(nᵀC′n) for every unit direction.
        // Outside this interval the mean has known sign, at least 8σ from zero.
        if speed.is_finite() && speed >= 1e-12 {
            let width =
                (self.radius * self.beta.norm() + 8. * self.conditional.norm().sqrt()) / speed;
            if 0. < width && width < 0.25 && (range <= 20. || width < 0.002) {
                let axis = self.linear_v / speed;
                let x = perpendicular(axis);
                return Ok(Plan::Band(Frame {
                    axis,
                    x,
                    y: axis.cross(&x),
                    width,
                    speed,
                }));
            }
        }
        // With a displaced, thin grazing layer the local trial usually
        // costs more than a direct fixed sum, including failed estimates.
        if self.beta != M::zeros() && self.conditional.norm().sqrt() < 0.03 * speed {
            return Err(if range > 20. {
                Guard::Density
            } else {
                Guard::Velocity
            });
        }
        local::Local::new(self, speed, gradient * self.radius)
            .map(Plan::Local)
            .ok_or(Guard::Velocity)
    }

    // Keep the adaptive trials separate from the vectorized reference loop.
    #[inline(never)]
    fn trial(&self, stats: &mut Stats, cost: &mut usize) -> Option<(f64, usize)> {
        stats.work.tolerance = TOL;
        let start = stats.profile.then(Instant::now);
        let plan = self.plan();
        if let Some(t) = start {
            stats.setup_ns += t.elapsed().as_nanos() as u64;
        }
        let result = match plan {
            Err(Guard::Density) => {
                stats.work.density += 1;
                return None;
            }
            Err(Guard::Velocity) => {
                stats.work.velocity += 1;
                return None;
            }
            Ok(Plan::Cap(frame)) => frame.integrate(self, stats, cost),
            Ok(Plan::Local(frame)) => frame.integrate(self, stats, cost),
            Ok(Plan::Band(frame)) => self.band(&frame, stats, cost),
        };
        if result.is_none() {
            stats.work.estimate += 1;
            if let Some(t) = start {
                stats.failed_ns += t.elapsed().as_nanos() as u64;
            }
        }
        result
    }

    fn band(&self, frame: &Frame, stats: &mut Stats, cost: &mut usize) -> Option<(f64, usize)> {
        let mut last = [0.; 2];
        let rules = products();
        let narrow = frame.width < 0.002;
        for (stage, outer) in rules[3..].iter().enumerate() {
            // The grazing integral scales quadratically with its width.
            let inner = if narrow { &rules[stage] } else { outer };
            *cost += 2 * (inner.size() + outer.size());
            stats.flux.clear();
            let parts = [
                self.panel(frame, inner, true, &mut stats.flux),
                self.panel(frame, outer, false, &mut stats.flux),
            ];
            if let Some(result) = accept(stats, parts, last) {
                stats.work.band += 1;
                return Some(result);
            }
            last = parts;
        }
        None
    }

    #[inline(always)]
    pub(super) fn integrate(&self, nodes: &Nodes, stats: &mut Stats) -> (f64, usize) {
        let mut cost = 0;
        let trial = if stats.adaptive {
            self.trial(stats, &mut cost)
        } else {
            None
        };
        let result = if let Some(result) = trial {
            result
        } else {
            cost += 5810;
            let start = (stats.profile && stats.adaptive).then(Instant::now);
            let result = self.sum(nodes, &mut stats.flux);
            if let Some(t) = start {
                stats.fallback_ns += t.elapsed().as_nanos() as u64;
            }
            result
        };
        let work = &mut stats.work;
        work.calls += 1;
        if stats.profile {
            stats.steps.push(cost);
        }
        work.total_nodes += cost;
        work.max_nodes = work.max_nodes.max(cost);
        result
    }

    fn panel(&self, frame: &Frame, rule: &Product, grazing: bool, flux: &mut Vec<f64>) -> f64 {
        let mut sum = 0.;
        let (lo, length) = if grazing {
            (0., frame.width)
        } else {
            (frame.width, 1. - frame.width)
        };
        let scale = length * TAU / rule.azimuth.len() as f64;
        for &(cos, sin) in &rule.azimuth {
            let transverse = frame.x * cos + frame.y * sin;
            for &(u, w) in rule.polar {
                let z = lo + length * u;
                let n = frame.axis * z + transverse * (1. - z * z).sqrt();
                let weight = w * scale;
                let shift = self.radius * n.dot(&(self.beta * n));
                let projection = frame.speed * z;
                let mut add = |sign: f64, inward: f64| {
                    let d = n * (sign * self.radius) - self.r;
                    let f = inward * (-0.5 * d.dot(&(self.inv * d))).exp();
                    sum += weight * f;
                    flux.extend_from_slice(&[f, weight]);
                };
                if !grazing {
                    // Beyond the grazing interval the opposite tail is below eight sigma.
                    add(-1., projection - shift);
                } else {
                    let sigma = n.dot(&(self.conditional * n)).max(0.).sqrt();
                    for sign in [-1., 1.] {
                        let mean = shift + sign * projection;
                        if let Some(speed) = inward(mean, sigma) {
                            add(sign, speed)
                        }
                    }
                }
            }
        }
        sum
    }
}

// Newton iteration on the Legendre polynomial, mapped to [0,1].
fn gauss(n: usize, i: usize) -> (f64, f64) {
    let mut x = (TAU * (i as f64 + 0.75) / (2 * n + 1) as f64).cos();
    let mut dp = 0.;
    for _ in 0..8 {
        let (mut p, mut q) = (1., 0.);
        for j in 1..=n {
            let j = j as f64;
            (p, q) = (((2. * j - 1.) * x * p - (j - 1.) * q) / j, p);
        }
        dp = n as f64 * (q - x * p) / (1. - x * x);
        x -= p / dp;
    }
    ((1. + x) * 0.5, 1. / ((1. - x * x) * dp * dp))
}

fn polar(n: usize) -> Vec<(f64, f64)> {
    (0..n).map(|i| gauss(n, i)).collect()
}

fn azimuth(m: usize) -> Vec<(f64, f64)> {
    (0..m)
        .map(|i| (TAU * i as f64 / m as f64).sin_cos())
        .collect()
}

struct Product {
    polar: &'static [(f64, f64)],
    azimuth: Vec<(f64, f64)>,
}

impl Product {
    fn size(&self) -> usize {
        self.polar.len() * self.azimuth.len()
    }
}

fn products() -> &'static [Product] {
    static RULES: OnceLock<Vec<Product>> = OnceLock::new();
    RULES.get_or_init(|| {
        [GL2, GL4, GL6, GL4, GL8, GL12]
            .into_iter()
            .map(|polar| {
                let m = polar.len() * 2;
                Product {
                    polar,
                    azimuth: (0..m)
                        .map(|j| {
                            let angle = TAU * j as f64 / m as f64;
                            (angle.cos(), angle.sin())
                        })
                        .collect(),
                }
            })
            .collect()
    })
}

// Gauss–Legendre abscissas and weights mapped to [0,1].
const GL2: &[(f64, f64)] = &[(0.21132486540518708, 0.5), (0.7886751345948129, 0.5)];
const GL6: &[(f64, f64)] = &[
    (0.033765242898423975, 0.08566224618958473),
    (0.16939530676686776, 0.1803807865240696),
    (0.3806904069584015, 0.2339569672863457),
    (0.6193095930415985, 0.2339569672863457),
    (0.8306046932331322, 0.1803807865240696),
    (0.966234757101576, 0.08566224618958473),
];
const GL4: &[(f64, f64)] = &[
    (0.06943184420297371, 0.17392742256872679),
    (0.33000947820757187, 0.3260725774312732),
    (0.6699905217924281, 0.3260725774312732),
    (0.9305681557970262, 0.17392742256872679),
];
const GL8: &[(f64, f64)] = &[
    (0.019855071751231912, 0.05061426814518867),
    (0.10166676129318664, 0.1111905172266872),
    (0.2372337950418355, 0.1568533229389435),
    (0.4082826787521751, 0.1813418916891806),
    (0.5917173212478248, 0.1813418916891806),
    (0.7627662049581645, 0.1568533229389435),
    (0.8983332387068134, 0.1111905172266872),
    (0.9801449282487681, 0.05061426814518867),
];
const GL12: &[(f64, f64)] = &[
    (0.009219682876640323, 0.023587668193255747),
    (0.0479413718147626, 0.05346966299765943),
    (0.11504866290284765, 0.08003916427167314),
    (0.20634102285669126, 0.10158371336153298),
    (0.31608425050090994, 0.11674626826917736),
    (0.43738329574426554, 0.12457352290670136),
    (0.5626167042557345, 0.12457352290670136),
    (0.6839157494990901, 0.11674626826917736),
    (0.7936589771433087, 0.10158371336153298),
    (0.8849513370971523, 0.08003916427167314),
    (0.9520586281852375, 0.05346966299765943),
    (0.9907803171233597, 0.023587668193255747),
];

#[cfg(test)]
mod tests {
    use super::*;

    fn flat(s: f64) -> Sphere {
        Sphere {
            radius: 0.01,
            inv: M::identity(),
            r: V::zeros(),
            linear_v: V::z(),
            beta: M::zeros(),
            conditional: M::identity() * s.powi(2),
        }
    }

    fn run(sphere: Sphere) -> (f64, Work) {
        let mut stats = Stats {
            adaptive: true,
            ..Stats::default()
        };
        let (rate, count) = sphere.integrate(rule(), &mut stats);
        if stats.work.accepted == 0 {
            assert_eq!((rate, count), sphere.sum(rule(), &mut Vec::new()));
        }
        (rate, stats.work)
    }

    #[test]
    fn grazing_layer_and_shift() {
        // Integrate over cosine first, then average the squared displaced
        // interval length over Gaussian noise. Clipping tails are > 90 sigma away.
        for s in [1e-6, 1e-4, 1e-3, 0.01] {
            let mut shifts = vec![0., s * 0.5];
            if s == 1e-4 || s == 1e-3 {
                shifts.extend([5. * s, 30. * s]);
            }
            if s == 1e-6 {
                shifts.push(0.1);
            }
            for shift in shifts {
                let mut sphere = flat(s);
                sphere.beta = M::identity() * (shift / sphere.radius);
                sphere.linear_v = V::new(1., 1., 1.).normalize();
                let expected = std::f64::consts::PI
                    * (-0.5 * sphere.radius.powi(2)).exp()
                    * ((1. - shift).powi(2) + s * s);
                let (rate, w) = run(sphere);
                if w.accepted == 0 {
                    assert_eq!(w.estimate, 1);
                    assert!(shift > s);
                    continue;
                }
                assert!(w.max_error <= TOL);
                assert!(
                    (rate / expected - 1.).abs() < TOL,
                    "{s} {shift} {rate} {expected}"
                );
            }
        }
    }

    #[test]
    fn azimuth_dependent_grazing() {
        let mut sphere = flat(1e-4);
        sphere.beta = M::from_diagonal(&V::new(0.15, -0.1, 0.05));
        let (rate, work) = run(sphere);
        assert_eq!(work.accepted, 1);

        // Integrate signed cosine directly. The mean crosses zero inside
        // [-0.004, 0.004] for every azimuth. Resolve that band with composite
        // Gauss panels and use the full normal expectation on both sides.
        let dense = |panels: usize| {
            let mut total = 0.;
            let sigma = 1e-4;
            let m = panels * 4;
            for j in 0..m {
                let phi = TAU * (j as f64 + 0.5) / m as f64;
                let width = 0.008 / panels as f64;
                for (lo, len) in [(-1., 0.996), (0.004, 0.996)]
                    .into_iter()
                    .chain((0..panels).map(|i| (-0.004 + i as f64 * width, width)))
                {
                    for &(u, w) in GL12 {
                        let z = lo + len * u;
                        let transverse = (1. - z * z).sqrt();
                        let n = V::new(transverse * phi.cos(), transverse * phi.sin(), z);
                        let mean = z + sphere.radius * n.dot(&(sphere.beta * n));
                        let q = mean / sigma;
                        let inward = sigma * (-0.5 * q * q).exp() / TAU.sqrt()
                            - 0.5 * mean * libm::erfc(q * std::f64::consts::FRAC_1_SQRT_2);
                        total += len * w * inward;
                    }
                }
            }
            total * TAU / m as f64 * (-0.5 * sphere.radius.powi(2)).exp()
        };
        let expected = dense(64);
        assert!((dense(32) / expected - 1.).abs() < 1e-11);
        assert!((rate / expected - 1.).abs() < TOL);
    }

    #[test]
    fn antipodes_and_anisotropic_variance() {
        let mut sphere = flat(0.001);
        sphere.conditional[(0, 0)] *= 0.25;
        sphere.conditional[(2, 2)] *= 2.;
        sphere.r = V::new(0.1, 0.3, -0.2);
        let (rate, w) = run(sphere);
        assert_eq!(w.accepted, 1);
        sphere.linear_v = -sphere.linear_v;
        sphere.r = -sphere.r;
        let (opposite, w) = run(sphere);
        assert_eq!(w.accepted, 1);
        assert!((rate / opposite - 1.).abs() < 1e-14);
    }

    #[test]
    fn concentrated_density_and_grazing_peak() {
        let mut s = flat(0.);
        s.radius = 1.;
        s.r = V::x();
        let k: f64 = 16.;
        s.inv = M::identity() * k;
        s.linear_v = V::zeros();
        s.conditional = M::identity() * TAU;
        // The conditional inward speed is identically one.
        let (rate, work) = run(s);
        let exact = TAU * (1. - (-2. * k).exp()) / k;
        assert_eq!(work.zero_speed, 1);
        assert!((rate / exact - 1.).abs() < TOL);

        // Projecting the incoming hemisphere onto the unit disk gives
        // 2 pi exp(-k) I_1(k)/k. Sum the positive Bessel series directly.
        s.linear_v = V::z();
        s.conditional = M::zeros();
        let (rate, work) = run(s);
        let (mut term, mut sum) = (0.5, 0.5);
        for i in 1..60 {
            term *= k * k / (4. * i as f64 * (i + 1) as f64);
            sum += term;
        }
        assert_eq!(work.meridian, 1);
        assert!((rate / (TAU * (-k).exp() * sum) - 1.).abs() < TOL);
    }

    #[test]
    fn stationary_cone_with_girdle_and_two_peaks() {
        for (a, b) in [(2., 8.), (8., 2.)] {
            let mut s = flat(0.02);
            s.radius = 1.;
            s.linear_v = V::zeros();
            s.inv = M::from_diagonal(&V::new(a, a, b));
            s.beta = M::from_diagonal(&V::new(-1., -1., 2.));
            let (rate, work) = run(s);
            // Independent uniform midpoint rule in axial cosine. Both
            // hemispheres have the same density and conditional speed.
            let dense = |n: usize| {
                let mut sum = 0.;
                for j in 0..n {
                    let z = (j as f64 + 0.5) / n as f64;
                    let m = 3. * z * z - 1.;
                    let q = m / 0.02;
                    let g = 0.02 * (-0.5 * q * q).exp() / TAU.sqrt()
                        - 0.5 * m * libm::erfc(q / 2_f64.sqrt());
                    sum += g * (-0.5 * (a + (b - a) * z * z)).exp();
                }
                sum * 2. * TAU / n as f64
            };
            let exact = dense(32768);
            assert!((dense(16384) / exact - 1.).abs() < 1e-10);
            assert_eq!(work.zero_speed, 1);
            assert!((rate / exact - 1.).abs() < TOL);
        }
    }

    #[test]
    fn guards_preserve_fixed_sum_and_activity() {
        let mut sphere = flat(0.001);
        for speed in [1e-15, 1e-13] {
            sphere.linear_v = V::x() * speed;
            assert_eq!(run(sphere).1.velocity, 1);
        }
        sphere.linear_v = V::z();
        sphere.r = V::x() * 21.;
        sphere.inv *= 100.;
        assert_eq!(run(sphere).1.density, 1);

        // An underflowed stage cannot establish relative convergence.
        let mut dark = flat(0.001);
        dark.r = V::x() * 40.;
        let (rate, w) = run(dark);
        assert_eq!(rate, 0.);
        assert_eq!(w.estimate, 1);
        assert_eq!(w.accepted, 0);

        // A failed stationary trial charges both antipodes before restoring
        // the fixed rate and activity count.
        dark.linear_v = V::zeros();
        dark.beta = M::from_diagonal(&V::new(-1., -1., 2.));
        let (rate, w) = run(dark);
        assert_eq!(rate, 0.);
        assert_eq!(w.estimate, 1);
        assert_eq!(w.total_nodes, 3200 + 5810);
    }
}
