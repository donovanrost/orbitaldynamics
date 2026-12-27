use crate::grid::{cis, Grid, C};
use std::f64::consts::TAU;

// SplitMix64. Hash the seed before combining it with a draw or layer
// index so increments to the seed do not just skip the first draw.
pub(crate) struct Random(pub(crate) u64);
impl Random {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E3779B97F4A7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D049BB133111EB);
        z ^ (z >> 31)
    }
    fn uniform(&mut self) -> f64 {
        ((self.next() >> 12) as f64 + 0.5) / (1u64 << 52) as f64
    }
    pub(crate) fn normal(&mut self) -> C {
        C::from_polar((-2. * self.uniform().ln()).sqrt(), TAU * self.uniform())
    }
}
pub fn stream(seed: u64, index: usize) -> u64 {
    Random(Random(seed).next() ^ (index as u64).wrapping_mul(0xD1342543DE82EF95)).next()
}

#[derive(Clone, Copy, Debug)]
pub struct Spectrum {
    pub depth: usize,
    pub legacy: bool,
    pub outer: f64,
    pub randomized: bool,
}
impl Default for Spectrum {
    fn default() -> Self {
        Self {
            depth: 10,
            legacy: false,
            outer: f64::INFINITY,
            randomized: true,
        }
    }
}

impl Spectrum {
    // Samples per cell of the two-sided spectrum in cycles/m. Taking the
    // real part gives variance PSD*df², with no Hermitian or factor-two scaling.
    fn modes(&self, g: &Grid, seed: u64, mut add: impl FnMut(bool, f64, f64, f64)) -> (f64, f64) {
        let mut rng = Random(seed);
        let mut df = 1. / (g.n as f64 * g.dx);
        let offset = |r: &mut Random| {
            if self.randomized {
                r.uniform() - 0.5
            } else {
                0.
            }
        };
        let (u, v) = (offset(&mut rng) * df, offset(&mut rng) * df);
        let f0 = 1. / self.outer;
        let amp = |x: f64, y: f64, d: f64| {
            (0.023_f64).sqrt() * d * (x * x + y * y + f0 * f0).powf(-11. / 12.)
        };
        for &y in &g.f {
            for &x in &g.f {
                let a = if x == 0. && y == 0. {
                    0.
                } else {
                    amp(x + u, y + v, df)
                };
                add(false, x + u, y + v, a);
            }
        }
        for _ in 0..self.depth {
            df /= 3.;
            for j in -1..=1 {
                for i in -1..=1 {
                    if i == 0 && j == 0 {
                        continue;
                    }
                    let x = (i as f64 + offset(&mut rng)) * df;
                    let y = (j as f64 + offset(&mut rng)) * df;
                    let a = if self.legacy && (i > 0 || j > 0) {
                        0.
                    } else {
                        amp(x, y, df)
                    };
                    add(true, x, y, a);
                }
            }
        }
        (u, v)
    }
    pub fn structure(&self, g: &Grid, seed: u64, r: f64) -> f64 {
        let mut d = 0.;
        self.modes(g, seed, |_, x, _, a| {
            d += 4. * (a * (TAU * x * r / 2.).sin()).powi(2)
        });
        d
    }
    // Draw both footprints from one spectrum. Translate *all* frequencies,
    // including the nonperiodic ones. Piston is immaterial to power.
    pub fn pair(&self, g: &mut Grid, seed: u64, shift: f64, strength: f64) -> [Vec<f64>; 2] {
        self.fields(g, seed, shift, strength)
    }
    /// Draw one footprint without constructing the displaced field.
    pub fn single(&self, g: &mut Grid, seed: u64, strength: f64) -> Vec<f64> {
        let [field] = self.fields(g, seed, 0., strength);
        field
    }
    fn fields<const N: usize>(
        &self,
        g: &mut Grid,
        seed: u64,
        shift: f64,
        strength: f64,
    ) -> [Vec<f64>; N] {
        let mut low_rng = Random(stream(seed, 1));
        let high_seed = stream(seed, 2);
        let n = g.n;
        // Signed FFT indices keep every coefficient at its physical frequency
        // when refining the pitch at fixed extent, including the old Nyquist bin.
        let signed = |i: usize| ((i + n / 2) % n).wrapping_sub(n / 2) as u32 as u64;
        let mut hi = Vec::with_capacity(g.n * g.n);
        let mut lo = Vec::new();
        let (u, v) = self.modes(g, seed, |low, x, y, a| {
            let scale = a * strength.sqrt();
            if low {
                lo.push((x, y, low_rng.normal() * scale));
            } else {
                let index = signed(hi.len() / n) << 32 | signed(hi.len() % n);
                let mut rng = Random(Random(high_seed ^ index).next());
                hi.push(rng.normal() * scale);
            }
        });
        let ramp: Vec<_> = g.f.iter().map(|f| cis(TAU * (f + u) * shift)).collect();
        let mut fields: [Vec<C>; N] = std::array::from_fn(|_| Vec::new());
        if N == 2 {
            fields[1] = hi
                .iter()
                .enumerate()
                .map(|(i, c)| c * ramp[i % n])
                .collect();
        }
        fields[0] = hi;
        let rx: Vec<_> = g.x.iter().map(|x| cis(TAU * u * x)).collect();
        let ry: Vec<_> = g.x.iter().map(|y| cis(TAU * v * y)).collect();
        std::array::from_fn(|k| {
            let field = &mut fields[k];
            g.transform(field, true);
            let mut p = Vec::with_capacity(n * n);
            for (row, y) in field.chunks_exact(n).zip(&ry) {
                p.extend(row.iter().zip(&rx).map(|(z, x)| (z * x * y).re));
            }
            for &(fx, fy, c) in &lo {
                if c == C::ZERO {
                    continue;
                }
                let dx = shift * k as f64;
                let xs: Vec<_> = g.x.iter().map(|x| cis(TAU * fx * (x + dx))).collect();
                for (row, y) in p.chunks_exact_mut(n).zip(&g.x) {
                    let b = c * cis(TAU * fy * y);
                    for (z, x) in row.iter_mut().zip(&xs) {
                        *z += b.re * x.re - b.im * x.im;
                    }
                }
            }
            p
        })
    }
}
