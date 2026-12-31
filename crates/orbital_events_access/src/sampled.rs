use super::*;
#[derive(Clone, Copy, Debug)]
pub struct Limits {
    pub tolerance_s: f64,
    pub max_iterations: usize,
}
impl Limits {
    pub(crate) fn validate(self, maximum: usize) -> Result<()> {
        if self.tolerance_s > 0.
            && self.tolerance_s.is_finite()
            && (1..=maximum).contains(&self.max_iterations)
        {
            Ok(())
        } else {
            Err(Error::InvalidInput)
        }
    }
}
#[derive(Clone, Copy, Debug)]
pub enum Refinement {
    Linear,
    Chandrupatla(Limits),
    Bisection(Limits),
}
#[derive(Debug, Clone, Copy)]
pub struct Root {
    pub time_s: f64,
    pub fraction: f64,
    pub bracket_s: [f64; 2],
    pub bracket_fractions: [f64; 2],
    pub margins_deg: [f64; 2],
    pub estimate_margin_deg: Option<f64>,
    pub iterations: usize,
    pub evaluations: usize,
}
#[derive(Debug)]
pub struct Run {
    pub first: usize,
    pub last: usize,
    /// Increasing edge. None clips to the first supplied anchor.
    pub rise: Option<Root>,
    /// Decreasing edge. None clips to the last supplied anchor.
    pub set: Option<Root>,
}
#[derive(Debug)]
pub struct SampleWindows {
    pub model: Model,
    pub elevations_deg: Vec<f64>,
    pub runs: Vec<Run>,
}
type Point = (f64, f64);
fn iqi((x, g): Point, (y, h): Point, (z, k): Point) -> f64 {
    if h != k && g != k {
        let xi = (x - y) / (z - y);
        let phi = (g - h) / (k - h);
        if xi > 0. && xi < 1. && phi > 1. - (1. - xi).sqrt() && phi < xi.sqrt() {
            return g / (g - h) * k / (k - h) + (z - x) / (y - x) * g / (g - k) * h / (h - k);
        }
    }
    0.5
}
impl Access<'_, Anchors<'_>> {
    /// Group consecutive anchors at or above the elevation mask. Excursions
    /// contained entirely between two anchors are not discovered.
    pub fn sample_windows(&self, site: Site, mode: Refinement) -> Result<SampleWindows> {
        if let Refinement::Chandrupatla(l) | Refinement::Bisection(l) = mode {
            l.validate(100)?;
        }
        let elevations_deg = self
            .orbit
            .rows
            .iter()
            .map(|a| site.elevation(self.fixed(a.epoch, a.position_km)?))
            .collect::<Result<Vec<_>>>()?;
        let mut runs = vec![];
        let n = self.orbit.rows.len();
        let edge = |i: usize| {
            self.edge(
                site,
                mode,
                i,
                elevations_deg[i] - site.mask,
                elevations_deg[i + 1] - site.mask,
            )
        };
        let mut i = 0;
        while i < n {
            if elevations_deg[i] < site.mask {
                i += 1;
                continue;
            }
            let first = i;
            while i + 1 < n && elevations_deg[i + 1] >= site.mask {
                i += 1
            }
            runs.push(Run {
                first,
                last: i,
                rise: if first > 0 {
                    Some(edge(first - 1)?)
                } else {
                    None
                },
                set: if i + 1 < n { Some(edge(i)?) } else { None },
            });
            i += 1;
        }
        Ok(SampleWindows {
            model: self.model(),
            elevations_deg,
            runs,
        })
    }
    fn edge(&self, site: Site, mode: Refinement, i: usize, ga: f64, gb: f64) -> Result<Root> {
        let (a, b) = (self.orbit.rows[i], self.orbit.rows[i + 1]);
        let (start, end) = (a.epoch.project(), b.epoch.project());
        let h = end - start;
        let duration = gap(a.epoch, b.epoch).ok_or(Error::Resolution)?;
        let fractional = !matches!(mode, Refinement::Chandrupatla(_));
        let time = |x| if fractional { start + x * h } else { x };
        let fraction = |x| if fractional { x } else { (x - start) / h };
        let finish = |mut l: Point, mut r: Point, x: f64, value, iterations, evaluations| {
            if l.0 > r.0 {
                std::mem::swap(&mut l, &mut r)
            }
            Ok(Root {
                time_s: if fractional {
                    shifted(a.epoch, x * duration)
                        .map_err(|_| Error::Resolution)?
                        .project()
                } else {
                    x
                },
                fraction: fraction(x),
                bracket_s: [time(l.0), time(r.0)],
                bracket_fractions: [fraction(l.0), fraction(r.0)],
                margins_deg: [l.1, r.1],
                estimate_margin_deg: value,
                iterations,
                evaluations,
            })
        };
        let (mut l, mut r) = if fractional {
            ((0., ga), (1., gb))
        } else {
            ((start, ga), (end, gb))
        };
        let controls = match mode {
            Refinement::Linear => return finish(l, r, (-ga / (gb - ga)).clamp(0., 1.), None, 0, 0),
            Refinement::Bisection(c) | Refinement::Chandrupatla(c) => c,
        };
        let initial = if fractional { 2 } else { 0 };
        for p in [l, r] {
            if p.1 == 0. {
                return finish(p, p, p.0, Some(p.1), 0, initial);
            }
        }
        let mut f: f64 = 0.5;
        let mut n = 0;
        loop {
            let ((x, g), (y, _)) = (l, r);
            let width = if fractional {
                (y - x) * h
            } else {
                (y - x).abs()
            };
            let mid = if fractional {
                (x + y) / 2.
            } else {
                x + (y - x) / 2.
            };
            if !fractional && (mid == x || mid == y) {
                return Err(Error::Resolution);
            }
            let done = if fractional {
                width / 2. <= controls.tolerance_s
            } else {
                width <= controls.tolerance_s
            };
            if !done && n >= controls.max_iterations {
                return Err(Error::IterationLimit {
                    width_s: width,
                    iterations: n,
                });
            }
            let trial = if done || fractional {
                mid
            } else {
                let lower = (controls.tolerance_s / (2. * width)).min(0.5);
                let t = x + (y - x) * f.clamp(lower, 1. - lower);
                if t == x || t == y {
                    mid
                } else {
                    t
                }
            };
            let epoch = if fractional {
                shifted(a.epoch, trial * duration)
            } else {
                instant(trial)
            }
            .map_err(|_| Error::Resolution)?;
            let v =
                site.elevation(self.fixed(epoch, hermite(a, b, h, fraction(trial)))?)? - site.mask;
            if done {
                return finish(l, r, trial, Some(v), n, initial + n + 1);
            }
            n += 1;
            let p = (trial, v);
            if v == 0. {
                return finish(p, p, trial, Some(v), n, initial + n);
            }
            let same = (v < 0.) == (g < 0.);
            if fractional {
                if same {
                    l = p
                } else {
                    r = p
                }
            } else {
                let (other, discarded) = if same { (r, l) } else { (l, r) };
                f = iqi(p, other, discarded);
                l = p;
                r = other;
            }
        }
    }
}
