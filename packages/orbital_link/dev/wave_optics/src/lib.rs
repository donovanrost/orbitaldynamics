//! Offline, scalar paraxial reference. All lengths in metres, angles in radians.
pub mod diagnostics;
pub mod grid;
mod profiles;
pub mod screen;
use grid::{cis, Grid, C};
use screen::{stream, Spectrum};
use std::f64::consts::{PI, TAU};

#[derive(Clone, Debug)]
pub struct Case {
    pub layers: Vec<(f64, f64)>, // ascending slant distance, integrated Cn²
    pub wavelength: f64,
    pub angle: f64,
    pub range: f64,
    pub diameter: f64,
    pub spectrum: Spectrum,
    pub tilt_gains: Vec<f64>,
    pub rounded: bool,
    pub finite: bool,
    pub forward: bool,
    pub taper: bool,
    /// Propagate the central half-width of a double-width screen realization.
    pub crop_screens: bool,
}
impl Case {
    pub fn leo(elevation: f64, strong: bool) -> Self {
        assert!(elevation > 0. && elevation <= 90.);
        let s = elevation.to_radians().sin();
        let layers = [
            (198., if strong { 1.73e-11 } else { 2.06e-12 }),
            (5188., 4.80e-14),
            (9050., 5.49e-14),
            (12321., 4.42e-14),
            (15707., 1.63e-14),
            (19165., 3.61e-15),
            (22662., 5.65e-16),
        ]
        .map(|(h, j)| (h / s, j / s))
        .to_vec();
        Self {
            layers,
            wavelength: 1.55e-6,
            angle: (10_f64 / 3600.).to_radians(),
            range: 500e3 / s,
            diameter: 0.05,
            spectrum: Spectrum::default(),
            tilt_gains: vec![],
            rounded: false,
            finite: false,
            forward: false,
            taper: false,
            crop_screens: false,
        }
    }
    pub fn strength(&self, j: f64) -> f64 {
        0.423 * (TAU / self.wavelength).powi(2) * j
    }
    fn top(&self) -> f64 {
        self.layers.last().map_or(0., |l| l.0)
    }
    fn last(&self) -> f64 {
        self.wavelength * (self.range - self.top())
    }
    fn paths(&self, g: &mut Grid, seed: u64) -> Paths {
        let size = g.n * g.n;
        let mut wave = [vec![C::ONE; size], vec![C::ONE; size]];
        let mut phase = [vec![0.; size], vec![0.; size]];
        let mut target = if self.finite || self.forward {
            g.chirp(self.last())
        } else {
            vec![]
        };
        let mut screens = Vec::new();
        let mut parent = self.crop_screens.then(|| Grid::new(2 * g.n, g.dx));
        // Raised-cosine guard over the outer eighth on each side.
        let edge: Vec<_> =
            g.x.iter()
                .map(|x| {
                    let t = (8. * x.abs() / (g.n as f64 * g.dx) - 3.).clamp(0., 1.);
                    (1. + (PI * t).cos()) * 0.5
                })
                .collect();
        for (i, &(z, j)) in self.layers.iter().enumerate().rev() {
            let s = z * self.angle;
            let shift = if self.rounded {
                (s / g.dx).round() * g.dx
            } else {
                s
            };
            let sample = |grid: &mut Grid| {
                self.spectrum
                    .pair(grid, stream(seed, i), shift, self.strength(j))
            };
            // Crop before applying any guard. This preserves the realization
            // while moving the propagation boundary, including on the beacon.
            let pair = match &mut parent {
                None => sample(g),
                Some(grid) => sample(grid).map(|field| {
                    let start = g.n / 2;
                    field
                        .chunks_exact(grid.n)
                        .skip(start)
                        .take(g.n)
                        .flat_map(|row| row[start..start + g.n].iter().copied())
                        .collect()
                }),
            };
            let dz = z - if i == 0 { 0. } else { self.layers[i - 1].0 };
            assert!(dz >= 0. && z < self.range);
            for (k, p) in pair.into_iter().enumerate() {
                let mut screen: Vec<_> = p.iter().copied().map(cis).collect();
                if self.taper {
                    for (index, v) in screen.iter_mut().enumerate() {
                        *v *= edge[index / g.n] * edge[index % g.n];
                    }
                }
                for (sum, d) in phase[k].iter_mut().zip(p) {
                    *sum += d;
                }
                apply(&mut wave[k], &screen);
                g.propagate(&mut wave[k], dz * self.wavelength);
                if k == 1 {
                    if !target.is_empty() {
                        apply(&mut target, &screen);
                        g.propagate(&mut target, dz * self.wavelength);
                    }
                    if self.forward {
                        screens.push((dz * self.wavelength, screen));
                    }
                }
            }
        }
        let current = g.current(&wave[0]);
        let collapsed = phase[1].iter().copied().map(cis).collect();
        Paths {
            wave,
            phase,
            current,
            collapsed,
            target,
            screens,
        }
    }
    // Each row contains the four target/beacon combinations. The final
    // columns are optional finite-distance and receiver-window diagnostics.
    pub fn draw(&self, g: &mut Grid, seed: u64, widths: &[f64]) -> Vec<Row> {
        let paths = self.paths(g, seed);
        let mut rows = vec![];
        for (index, &w) in widths.iter().enumerate() {
            let mut pupil = Pupil::new(g, w, &paths);
            let scale = PI * (self.diameter / 2.).powi(2) * g.dx.powi(2) / pupil.energy;
            let far = scale / (self.wavelength * self.range).powi(2);
            let near = scale / self.last().powi(2);
            for mode in 0..MODES.len() {
                let mut row = [0.; 8];
                if mode == 5 && !self.tilt_gains.is_empty() {
                    for tilt in &mut pupil.tilts[..2] {
                        *tilt = tilt.map(|x| x * self.tilt_gains[index]);
                    }
                }
                for b in 0..2 {
                    let control = if mode == 5 && !self.tilt_gains.is_empty() {
                        1
                    } else {
                        mode
                    };
                    let launch = pupil.launch(g, &paths, control, b);
                    row[b] = far * overlap(&launch, &paths.collapsed).norm_sqr();
                    row[b + 2] = far * overlap(&launch, &paths.wave[1]).norm_sqr();
                    if b == 1 && !paths.target.is_empty() {
                        let point = overlap(&launch, &paths.target);
                        row[4] = near * point.norm_sqr();
                        if self.forward && mode < 4 {
                            let (f, crops) = paths.receive(g, launch, self.last(), pupil.energy);
                            assert!((f - point).norm() < 1e-8 * pupil.energy.max(1.));
                            for (r, c) in row[5..].iter_mut().zip(crops) {
                                *r = near * point.norm_sqr() / c;
                            }
                        }
                    }
                }
                rows.push(row);
            }
        }
        rows
    }
}
pub type Row = [f64; 8];
pub const MODES: [&str; 6] = ["free", "tt", "ao", "perfect", "disk", "z"];
pub const COLUMNS: [&str; 8] = [
    "gg", "gw", "wg", "ww", "finite", "half", "quarter", "eighth",
];
fn overlap(a: &[C], b: &[C]) -> C {
    a.iter().zip(b).map(|(x, y)| x * y).sum()
}
fn apply(a: &mut [C], b: &[C]) {
    for (x, y) in a.iter_mut().zip(b) {
        *x *= y;
    }
}
struct Paths {
    wave: [Vec<C>; 2],
    phase: [Vec<f64>; 2],
    current: Vec<[f64; 2]>,
    collapsed: Vec<C>,
    target: Vec<C>,
    screens: Vec<(f64, Vec<C>)>,
}
impl Paths {
    fn receive(&self, g: &mut Grid, mut a: Vec<C>, last: f64, launch_energy: f64) -> (C, [f64; 3]) {
        for (lz, screen) in self.screens.iter().rev() {
            g.propagate(&mut a, *lz);
            apply(&mut a, screen);
        }
        let power = a.iter().map(C::norm_sqr).sum::<f64>() * a.len() as f64;
        apply(&mut a, &g.chirp(last));
        g.transform(&mut a, false);
        let mut sums = [0.; 4];
        for (i, c) in a.iter().enumerate() {
            let x = i % g.n;
            let y = i / g.n;
            let radius = x.min(g.n - x).max(y.min(g.n - y));
            for (k, sum) in sums.iter_mut().enumerate() {
                if radius < g.n >> (k + 1) || k == 0 {
                    *sum += c.norm_sqr();
                }
            }
        }
        assert!((sums[0] / power - 1.).abs() < 1e-9);
        // The guard may have removed light before the last FFT. Express
        // retained energy relative to the same launch as the point fraction.
        let launched = launch_energy * a.len() as f64;
        (a[0], std::array::from_fn(|i| sums[i + 1] / launched))
    }
}

#[derive(Default)]
struct Fit {
    moment: [f64; 2],
    weight: f64,
}
impl Fit {
    fn add(&mut self, x: f64, y: f64, p: f64, w: f64) {
        self.moment[0] += x * p * w;
        self.moment[1] += y * p * w;
        self.weight += x * x * w;
    }
    fn slope(&self) -> [f64; 2] {
        self.moment.map(|v| v / self.weight)
    }
}
struct Pupil {
    amp: Vec<f64>,
    energy: f64,
    tilts: [[f64; 2]; 5],
}
impl Pupil {
    fn new(g: &Grid, w: f64, p: &Paths) -> Self {
        assert!(w >= g.dx && 6. * w < g.dx * g.n as f64);
        let mut amp = Vec::with_capacity(g.n * g.n);
        let mut fits: [Fit; 5] = Default::default();
        let mut energy = 0.;
        for (i, &phase) in p.phase[0].iter().enumerate() {
            let (x, y) = (g.x[i % g.n], g.x[i / g.n]);
            let r = (x * x + y * y) / (w * w);
            let a = (-r).exp();
            amp.push(a);
            energy += a * a;
            if r > 36. {
                continue;
            }
            let u = p.wave[0][i];
            let corrected = phase + (u * cis(-phase)).arg();
            fits[0].add(x, y, phase, a);
            fits[1].weight += a * u.norm_sqr();
            for axis in 0..2 {
                fits[1].moment[axis] += a * p.current[i][axis];
            }
            if r <= 1. {
                fits[2].add(x, y, phase, 1.);
                fits[3].add(x, y, corrected, 1.);
            }
            fits[4].add(x, y, corrected, a);
        }
        Self {
            amp,
            energy,
            tilts: fits.map(|fit| fit.slope()),
        }
    }
    fn launch(&self, g: &Grid, p: &Paths, mode: usize, b: usize) -> Vec<C> {
        let t = self.tilts[match mode {
            1 => b,
            4 => 2 + b,
            5 if b == 1 => 4,
            _ => 0,
        }];
        let ramps = t.map(|s| g.x.iter().map(|x| cis(-s * x)).collect::<Vec<_>>());
        self.amp
            .iter()
            .enumerate()
            .map(|(i, &a)| {
                if a < 1e-16 {
                    return C::ZERO;
                }
                let c = match mode {
                    0 => C::ONE,
                    2 | 3 => {
                        let k = mode - 2;
                        if b == 0 {
                            cis(-p.phase[k][i])
                        } else {
                            let u = p.wave[k][i];
                            if u == C::ZERO {
                                C::ONE
                            } else {
                                u.conj() / u.norm()
                            }
                        }
                    }
                    _ => ramps[0][i % g.n] * ramps[1][i / g.n],
                };
                c * a
            })
            .collect()
    }
}

pub fn ensemble(
    case: &Case,
    n: usize,
    dx: f64,
    widths: &[f64],
    seed: u64,
    count: usize,
    workers: usize,
) -> Vec<Vec<Row>> {
    assert!(count >= 2);
    parallel(n, dx, count, workers, |g, i| {
        case.draw(g, stream(seed, i), widths)
    })
}

fn parallel<T: Send + Default>(
    n: usize,
    dx: f64,
    count: usize,
    workers: usize,
    draw: impl Fn(&mut Grid, usize) -> T + Sync,
) -> Vec<T> {
    assert!(workers > 0);
    let draw = &draw;
    let mut draws: Vec<T> = (0..count).map(|_| T::default()).collect();
    std::thread::scope(|scope| {
        for (k, chunk) in draws.chunks_mut(count.div_ceil(workers)).enumerate() {
            scope.spawn(move || {
                let mut g = Grid::new(n, dx);
                for (i, out) in chunk.iter_mut().enumerate() {
                    *out = draw(&mut g, k * count.div_ceil(workers) + i);
                }
            });
        }
    });
    draws
}

#[cfg(test)]
mod tests;
