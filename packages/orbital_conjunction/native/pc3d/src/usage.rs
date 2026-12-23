// Hall, Baars & Casali (2023), eq. 16. All distances are in km.
use crate::{orbit::*, rate::overlap, Pair, Stats};
use nalgebra::{DMatrix, DVector};

const TAIL: f64 = 8.304785425194114;
const MAX_LEVEL: usize = 20;
type Failure = &'static str;

#[derive(Default, rustler::NifMap)]
#[rustler(encode)]
pub struct Evidence {
    pub reason: Failure,
    pub extended: Option<f64>,
    pub offset: Option<f64>,
    pub inaccurate: f64,
    pub log_factor: f64,
    pub proxy: f64,
    pub level: usize,
    pub solves: usize,
    pub iterations: usize,
}

impl Evidence {
    fn duration(&mut self, t: f64, sigma: f64, period: f64) {
        let half = TAIL * sigma;
        self.extended = Some((2. * half / period).min(1.));
        self.offset = Some(((t.abs() + half) / period).min(1.));
    }
}

struct Metric {
    inverse: M,
    log_det: f64,
    largest: f64,
}

impl Metric {
    fn new(a: M, radius: f64) -> Result<Self, Failure> {
        let eig = nalgebra::SymmetricEigen::try_new(a, f64::EPSILON, 64).ok_or("invalid_metric")?;
        let w = eig.eigenvalues.map(|x| x.max((1e-4 * radius).powi(2)));
        if w.min() <= 0. || !w.iter().all(|x| x.is_finite()) {
            return Err("invalid_metric");
        }
        Ok(Self {
            inverse: eig.eigenvectors
                * M::from_diagonal(&w.map(|x| 1. / x))
                * eig.eigenvectors.transpose(),
            log_det: w.map(f64::ln).sum(),
            largest: w.max(),
        })
    }
    fn sample(&self, r: V, speed: f64, radius: f64) -> Result<Sample, Failure> {
        let h = self.inverse * r;
        let md = r.dot(&h);
        let q = md + self.log_det;
        let lower_q =
            (md + radius * radius / self.largest - 2. * radius * h.norm()).max(0.) + self.log_det;
        if !q.is_finite() || !lower_q.is_finite() || speed <= 0. || !speed.is_finite() {
            return Err("invalid_metric");
        }
        Ok(Sample { q, speed, lower_q })
    }
}

struct Sample {
    q: f64,
    speed: f64,
    lower_q: f64,
}

#[derive(Debug)]
struct Fit {
    t: f64,
    sigma: f64,
    q: f64,
}
impl Fit {
    fn needs(&self, t: f64, q: f64, sigma: f64) -> bool {
        (self.t - t).abs() >= 2.5 * sigma || (self.q - q).abs() >= 1.
    }
}

struct Quadratic {
    mid: f64,
    scale: f64,
    a: f64,
    b: f64,
    c: f64,
}

impl Quadratic {
    fn value(&self, t: f64) -> f64 {
        let z = (t - self.mid) / self.scale;
        self.c + z * (self.b + z * self.a)
    }
}

fn fit(points: &[(f64, f64)]) -> Result<Fit, Failure> {
    let Quadratic {
        mid,
        scale,
        a,
        b,
        c,
    } = quadratic(points)?;
    if a <= 0. {
        return Err("nonpositive_curvature");
    }
    let t = mid - scale * b / (2. * a);
    let sigma = scale / a.sqrt();
    let q = c - b * b / (4. * a);
    if t.is_finite() && sigma.is_finite() && sigma > 0. && q.is_finite() {
        return Ok(Fit { t, sigma, q });
    }
    Err("invalid_metric")
}

// Lowest three distinct epochs first. Solve the normalized three-point
// interpolation directly, expanding to least squares only for deficient rank.
fn quadratic(points: &[(f64, f64)]) -> Result<Quadratic, Failure> {
    let mut sorted = points.to_vec();
    sorted.sort_by(|a, b| a.0.total_cmp(&b.0));
    sorted.dedup_by(|a, b| a.0 == b.0);
    sorted.sort_by(|a, b| a.1.total_cmp(&b.1));
    for n in 3..=sorted.len() {
        let pts = &sorted[..n];
        let (lo, hi) = range(pts);
        let scale = (hi - lo) * 0.5;
        let mid = lo + scale;
        let z = |i: usize| (pts[i].0 - mid) / scale;
        let base = pts[0].1;
        let y = |i: usize| pts[i].1 - base;
        let (a, b, c) = if n == 3 {
            let (u, v, w) = (z(0), z(1), z(2));
            if (u - v).abs().min((v - w).abs()).min((u - w).abs()) < 1e-11 {
                continue;
            }
            let slope = y(1) / (v - u);
            let a = ((y(2) - y(1)) / (w - v) - slope) / (w - u);
            let b = slope - a * (v + u);
            (a, b, base - u * (b + a * u))
        } else {
            let mat = DMatrix::from_fn(n, 3, |i, j| [z(i) * z(i), z(i), 1.][j]);
            let svd = mat.svd(true, true);
            let tol = 1000. * n as f64 * f64::EPSILON * svd.singular_values.max();
            if svd.rank(tol) < 3 {
                continue;
            }
            let x = svd
                .solve(&DVector::from_fn(n, |i, _| y(i)), tol)
                .map_err(|_| "singular_fit")?;
            (x[0], x[1], base + x[2])
        };
        return Ok(Quadratic {
            mid,
            scale,
            a,
            b,
            c,
        });
    }
    Err("singular_fit")
}

fn range(points: &[(f64, f64)]) -> (f64, f64) {
    points
        .iter()
        .fold((f64::INFINITY, f64::NEG_INFINITY), |(lo, hi), &(t, _)| {
            (lo.min(t), hi.max(t))
        })
}

fn refine(
    rl: &Fit,
    level: &mut usize,
    mut sample: impl FnMut(f64) -> Result<Sample, Failure>,
) -> Result<(Fit, f64, Sample), Failure> {
    let mut points = Vec::with_capacity(3 + MAX_LEVEL);
    let mut speed = 0.;
    for t in [rl.t - rl.sigma, rl.t, rl.t + rl.sigma] {
        let s = sample(t)?;
        if t == rl.t {
            speed = s.speed
        }
        points.push((t, s.q));
    }
    *level = 1;
    let mut peak = fit(&points)?;
    let limit = 21. * rl.sigma;
    let mut more = peak.needs(rl.t, rl.q, rl.sigma.min(peak.sigma));
    peak.t = peak.t.clamp(rl.t - limit, rl.t + limit);
    while more {
        if *level >= MAX_LEVEL {
            return Err("refinement_limit");
        }
        *level += 1;
        let (lo, hi) = range(&points);
        let t = peak.t;
        let outside = t < lo || t > hi;
        let next = match sample(t) {
            Ok(s) => s,
            Err("pop_failed") if outside && points.len() == 3 => {
                peak.t = (t + t.clamp(lo, hi)) * 0.5;
                continue;
            }
            Err(e) => return Err(e),
        };
        points.sort_by(|a, b| a.1.total_cmp(&b.1));
        let (best, q) = points[0];
        let improves = next.q < points[2].1;
        points.push((t, next.q));
        if improves {
            speed = next.speed;
            peak = fit(&points)?;
        } else if outside {
            peak.t = (t + t.clamp(lo, hi)) * 0.5;
            // Bisection needs only a value. Retain the prior width even for a concave fit.
            peak.q = quadratic(&points)?.value(peak.t);
        } else {
            peak.t = best;
            peak.q = q;
        }
        more = peak.needs(best, q, peak.sigma);
    }
    // Only Q and the proxy geometry are refreshed at the final epoch.
    let last = sample(peak.t)?;
    Ok((peak, speed, last))
}

fn evaluate(pair: Pair, r: f64, out: &mut Evidence, stats: &mut Stats) -> Result<(), Failure> {
    if r <= 0. || !r.is_finite() {
        return Err("zero_radius");
    }
    let period = pair.orbits[0].period().min(pair.orbits[1].period());
    let metric = Metric::new(pair.covariance, r)?;
    let (x, v) = (pos(&pair.relative), vel(&pair.relative));
    let h = metric.inverse * v;
    let vv = v.dot(&h);
    if vv <= 0. || !vv.is_finite() {
        return Err("zero_relative_speed");
    }
    let t = -x.dot(&h) / vv;
    let sigma = 1. / vv.sqrt();
    let rl = Fit {
        t,
        sigma,
        q: metric.sample(x + t * v, v.norm(), r)?.q,
    };
    out.duration(t, sigma, period);
    let (peak, speed, last) = refine(&rl, &mut out.level, |time| {
        out.solves += 1;
        let (state, p) = overlap(&pair.orbits, time, r, stats).ok_or("pop_failed")?;
        Metric::new(p.fixed_view::<3, 3>(0, 0).into_owned(), r)?.sample(
            pos(&state),
            vel(&state).norm(),
            r,
        )
    })?;
    let log_factor = (peak.sigma / sigma).ln() + (speed / v.norm()).ln() + (rl.q - last.q) * 0.5;
    let log_proxy =
        2. * r.ln() + speed.ln() + peak.sigma.ln() - std::f64::consts::LN_2 - last.lower_q * 0.5;
    if !log_factor.is_finite() || !log_proxy.is_finite() {
        return Err("invalid_metric");
    }
    out.duration(peak.t, peak.sigma, period);
    out.log_factor = log_factor;
    out.inaccurate = -(-log_factor.abs()).exp_m1();
    out.proxy = log_proxy.min(0.).exp();
    Ok(())
}

pub fn run(pair: Pair, r: f64) -> Evidence {
    let mut out = Evidence::default();
    let mut stats = Stats::default();
    out.reason = evaluate(pair, r, &mut out, &mut stats)
        .err()
        .unwrap_or("converged");
    out.iterations = stats.iterations;
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalized_fit_expands_close_epochs_and_ignores_duplicates() {
        let peak = fit(&[(0., 0.), (1e-14, 1e-28), (1., 1.), (1., 1.), (-2., 4.)]).unwrap();
        assert!(peak.t.abs() < 1e-12 && (peak.sigma - 1.).abs() < 1e-12);
        assert_eq!(
            fit(&[(-1., 0.), (0., 1.), (1., 0.)]).unwrap_err(),
            "nonpositive_curvature"
        );
    }

    #[test]
    fn bisection_can_evaluate_without_a_minimum() {
        let curve = quadratic(&[(2., 3.), (3., 4.), (4., 3.)]).unwrap();
        assert_eq!(curve.value(3.5), 3.75);
        let flat = quadratic(&[(2., 3.), (3., 3.), (4., 3.)]).unwrap();
        assert_eq!(flat.value(3.5), 3.);
    }

    fn sample(q: f64) -> Result<Sample, Failure> {
        Ok(Sample {
            q,
            speed: 1.,
            lower_q: q,
        })
    }

    #[test]
    fn non_decreasing_extrapolation_checks_the_bisected_value() {
        // Vertex at 3. The failed extrapolation at 3 bisects to 2.
        // Q(2)=0.25 is within one of Q(1)=1, so 2 is the final sample.
        let mut times = Vec::new();
        let mut level = 0;
        let rl = Fit {
            t: 0.,
            sigma: 1.,
            q: 5.,
        };
        let (peak, _, _) = refine(&rl, &mut level, |t| {
            times.push(t);
            sample(if t > 2.5 {
                10.
            } else {
                0.25 * (t - 3.).powi(2)
            })
        })
        .unwrap();
        assert_eq!(times, [-1., 0., 1., 3., 2.]);
        assert_eq!(peak.t, 2.);
    }

    #[test]
    fn repeated_failed_extrapolations_exhaust_the_budget() {
        let mut level = 0;
        let rl = Fit {
            t: 0.,
            sigma: 1.,
            q: 0.,
        };
        let res = refine(&rl, &mut level, |t| {
            if t > 1. {
                Err("pop_failed")
            } else {
                sample((t - 30.).powi(2))
            }
        });
        assert!(matches!(res, Err("refinement_limit")));
        assert_eq!(level, MAX_LEVEL);
    }
}
