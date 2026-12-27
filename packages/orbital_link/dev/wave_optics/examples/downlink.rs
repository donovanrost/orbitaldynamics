//! Plane-wave propagation and paired pupil powers. See the wave optics README.
use std::f64::consts::TAU;
use wave_optics::{
    grid::{cis, Grid, C},
    screen::stream,
    Case,
};

struct Mask(Vec<(usize, f64)>);
impl Mask {
    fn new(g: &Grid, d: f64, e: f64) -> Self {
        let mut weights = vec![];
        let r = d / (2. * g.dx);
        for i in 0..g.n * g.n {
            let x = g.x[i % g.n] / g.dx;
            let y = g.x[i / g.n] / g.dx;
            let a = x.hypot(y);
            if a > r + 1. || a + 1. < r * e {
                continue;
            }
            let w = if a < r - 1. && a > r * e + 1. {
                1.
            } else {
                let mut area = 0;
                for u in 0..32 {
                    for v in 0..32 {
                        let rho = (x + (u as f64 - 15.5) / 32.).hypot(y + (v as f64 - 15.5) / 32.);
                        area += usize::from(rho <= r && rho >= r * e);
                    }
                }
                area as f64 / 1024.
            };
            if w > 0. {
                weights.push((i, w))
            }
        }
        let sum: f64 = weights.iter().map(|p| p.1).sum();
        assert!(sum > 0. && r < g.n as f64 * 0.375);
        for p in &mut weights {
            p.1 /= sum
        }
        Self(weights)
    }
    fn power(&self, w: &[C]) -> f64 {
        self.0.iter().map(|&(i, a)| a * w[i].norm_sqr()).sum()
    }
}

fn draw(c: &Case, g: &mut Grid, seed: u64, masks: &[Mask]) -> Vec<f64> {
    let mut wave = vec![C::ONE; g.n * g.n];
    let edge: Vec<_> =
        g.x.iter()
            .map(|x| {
                let t = (8. * x.abs() / (g.n as f64 * g.dx) - 3.).clamp(0., 1.);
                (1. + (TAU / 2. * t).cos()) / 2.
            })
            .collect();
    for (i, &(z, j)) in c.layers.iter().enumerate().rev() {
        let phase = c.spectrum.single(g, stream(seed, i), c.strength(j));
        for (k, (a, p)) in wave.iter_mut().zip(phase).enumerate() {
            *a *= cis(p) * (edge[k / g.n] * edge[k % g.n]);
        }
        let dz = z - if i == 0 { 0. } else { c.layers[i - 1].0 };
        g.propagate(&mut wave, dz * c.wavelength);
    }
    std::iter::once(wave[(g.n + 1) * (g.n / 2)].norm_sqr())
        .chain(masks.iter().map(|m| m.power(&wave)))
        .collect()
}
fn main() {
    let args: Vec<_> = std::env::args().skip(1).collect();
    assert_eq!(
        args.len(),
        7,
        "profile elevation n pitch draws workers seed"
    );
    let el: f64 = args[1].parse().unwrap();
    let mut c = Case::leo(el, matches!(args[0].as_str(), "strong" | "ground"));
    let high = args[0] == "high";
    match args[0].as_str() {
        "weak" | "strong" => (),
        "ground" => c.layers.truncate(1),
        "hv" => c.hv57(el),
        "high" => {
            c.site(el, 2400.);
            c.wavelength = 819e-9;
        }
        "850" => c.wavelength = 850e-9,
        "screen" => {
            let s = el.to_radians().sin();
            c.layers = vec![(9000. / s, 1e-12 / s)]
        }
        "linear" => {
            for (_, j) in &mut c.layers {
                *j *= 0.1
            }
        }
        _ => panic!("unknown profile"),
    }
    let n = args[2].parse().unwrap();
    let dx = args[3].parse().unwrap();
    let count: usize = args[4].parse().unwrap();
    let workers: usize = args[5].parse().unwrap();
    let seed = args[6].parse().unwrap();
    let g = Grid::new(n, dx);
    let mut pupils = vec![];
    for d in [0.05, 0.2, 0.4] {
        for e in [0., 0.3, 0.5] {
            pupils.push((d, e))
        }
    }
    if high {
        pupils.extend([(1.016, 0.), (1.016, 0.33 / 1.016)])
    }
    eprintln!("{} {:?} {:?}", c.wavelength, c.layers, pupils);
    let masks: Vec<_> = pupils.iter().map(|&(d, e)| Mask::new(&g, d, e)).collect();
    let mut rows = vec![vec![]; count];
    std::thread::scope(|s| {
        for (i, chunk) in rows.chunks_mut(count.div_ceil(workers)).enumerate() {
            let (c, masks) = (&c, &masks);
            s.spawn(move || {
                let mut g = Grid::new(n, dx);
                for (j, row) in chunk.iter_mut().enumerate() {
                    *row = draw(
                        c,
                        &mut g,
                        stream(seed, i * count.div_ceil(workers) + j),
                        masks,
                    );
                }
            });
        }
    });
    for row in rows {
        println!(
            "{}",
            row.iter().map(f64::to_string).collect::<Vec<_>>().join(",")
        );
    }
}
