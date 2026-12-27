//! Plane-wave propagation and paired pupil powers. See the wave optics README.
use std::f64::consts::TAU;
use wave_optics::{
    grid::{cis, Grid, C},
    screen::stream,
    Case,
};

struct Mask {
    weights: Vec<(usize, f64)>,
    radius: f64,
}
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
        Self {
            weights,
            radius: d / 2.,
        }
    }
    fn power(&self, w: &[C], offset: isize) -> f64 {
        self.weights
            .iter()
            .map(|&(i, a)| a * w[i.checked_add_signed(offset).unwrap()].norm_sqr())
            .sum()
    }
}

// One row per independent realization. Use the same physical footprints
// at each resolution and pool moments before forming any ratios.
fn moments(g: &Grid, w: &[C], masks: &[Mask]) -> Vec<f64> {
    let step = (0.128 / g.dx).round() as isize;
    assert!(step > 0 && (step as f64 * g.dx - 0.128).abs() < 1e-10);
    assert!(masks
        .iter()
        .all(|mask| 0.384 + mask.radius + g.dx < 0.375 * g.n as f64 * g.dx));
    let n = g.n as isize;
    let centre = (n + 1) * (n / 2);
    let mut out = vec![];
    for m in [3, 1] {
        for mask in std::iter::once(None).chain(masks.iter().map(Some)) {
            let (mut sum, mut square, mut count) = (0., 0., 0.);
            let stride = if mask.is_some() { step } else { 1 };
            let end = m * step;
            for y in (-end..=end).step_by(stride as usize) {
                for x in (-end..=end).step_by(stride as usize) {
                    let offset = y * n + x;
                    let v = match mask {
                        Some(b) => b.power(w, offset),
                        None => w[(centre + offset) as usize].norm_sqr(),
                    };
                    sum += v;
                    square += v * v;
                    count += 1.;
                }
            }
            out.extend([sum / count, square / count]);
        }
    }
    out
}
#[derive(Default)]
struct Options {
    spatial: bool,
    half_steps: bool,
    children: Vec<(f64, f64)>,
}
fn draw(c: &Case, g: &mut Grid, seed: u64, masks: &[Mask], options: &Options) -> Vec<f64> {
    let mut wave = vec![C::ONE; g.n * g.n];
    let edge: Vec<_> =
        g.x.iter()
            .map(|x| {
                let t = (8. * x.abs() / (g.n as f64 * g.dx) - 3.).clamp(0., 1.);
                (1. + (TAU / 2. * t).cos()) / 2.
            })
            .collect();
    for (i, &(z, j)) in c.layers.iter().enumerate().rev() {
        let phase = if options.children.is_empty() {
            c.spectrum.single(g, stream(seed, i), c.strength(j))
        } else {
            let mut field = c.spectrum.single(
                g,
                stream(seed, 2 * i),
                c.strength(options.children[2 * i].1),
            );
            let other = c.spectrum.single(
                g,
                stream(seed, 2 * i + 1),
                c.strength(options.children[2 * i + 1].1),
            );
            for (v, u) in field.iter_mut().zip(other) {
                *v += u
            }
            field
        };
        for (k, (a, p)) in wave.iter_mut().zip(phase).enumerate() {
            *a *= cis(p) * (edge[k / g.n] * edge[k % g.n]);
        }
        let dz = z - if i == 0 { 0. } else { c.layers[i - 1].0 };
        if options.half_steps {
            for _ in 0..2 {
                g.propagate(&mut wave, dz * c.wavelength / 2.);
            }
        } else {
            g.propagate(&mut wave, dz * c.wavelength);
        }
    }
    if options.spatial {
        return moments(g, &wave, masks);
    }
    std::iter::once(wave[(g.n + 1) * (g.n / 2)].norm_sqr())
        .chain(masks.iter().map(|m| m.power(&wave, 0)))
        .collect()
}
fn main() {
    let args: Vec<_> = std::env::args().skip(1).collect();
    assert!(
        (7..=8).contains(&args.len()),
        "profile elevation n pitch draws workers seed [moments,half,depth=N]"
    );
    let el: f64 = args[1].parse().unwrap();
    let mut c = Case::leo(el, matches!(args[0].as_str(), "strong" | "ground"));
    let mut options = Options::default();
    if let Some(flags) = args.get(7) {
        for flag in flags.split(',') {
            match flag {
                "moments" => options.spatial = true,
                "half" => options.half_steps = true,
                _ => c.spectrum.depth = flag.strip_prefix("depth=").unwrap().parse().unwrap(),
            }
        }
    }
    let high = args[0] == "high";
    match args[0].as_str() {
        "weak" | "strong" => (),
        "ground" => c.layers.truncate(1),
        "hv" | "hvlow" | "hvupper" | "paired" | "refined" => {
            c.hv57(el);
            match args[0].as_str() {
                "hvlow" => c.layers.truncate(5),
                "hvupper" => {
                    c.layers.drain(..5);
                }
                "refined" => c.slabs(el, 0., true),
                "paired" => {
                    let mut child = c.clone();
                    child.slabs(el, 0., true);
                    options.children = child.layers;
                }
                _ => (),
            }
        }
        "upper" | "double" | "day" => {
            c.layers = Case::leo(el, true).layers;
            match args[0].as_str() {
                "upper" => {
                    c.layers.remove(0);
                }
                "double" => {
                    c.layers = vec![c.layers[0], c.layers[2]];
                }
                _ => c.layers[0].1 *= 0.5,
            }
        }
        profile if profile.starts_with("thin:") || profile.starts_with("uniform:") => {
            let (kind, r) = profile.split_once(':').unwrap();
            let count = if kind == "thin" { 1 } else { 16 };
            let length = if count == 1 {
                2. * c.layers[0].0
            } else {
                30000.
            };
            let z: Vec<_> = (0..count)
                .map(|i| length * (i as f64 + 0.5) / count as f64)
                .collect();
            let j = r.parse::<f64>().unwrap()
                / (2.25
                    * (TAU / c.wavelength).powf(7. / 6.)
                    * z.iter().map(|x| x.powf(5. / 6.)).sum::<f64>());
            c.layers = z.into_iter().map(|h| (h, j)).collect();
        }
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
    assert!(count > 0 && workers > 0);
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
            let (c, masks, options) = (&c, &masks, &options);
            s.spawn(move || {
                let mut g = Grid::new(n, dx);
                for (j, row) in chunk.iter_mut().enumerate() {
                    *row = draw(
                        c,
                        &mut g,
                        stream(seed, i * count.div_ceil(workers) + j),
                        masks,
                        options,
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn translated_annuli_preserve_uniform_irradiance() {
        let g = Grid::new(128, 0.016);
        let masks = [Mask::new(&g, 0.4, 0.3)];
        let w = vec![C::new(0., 2.); g.n * g.n];
        let row = moments(&g, &w, &masks);
        assert_eq!(row.len(), 8);
        for pair in row.chunks_exact(2) {
            assert!((pair[0] - 4.).abs() < 1e-11 && (pair[1] - 16.).abs() < 1e-10);
        }
    }

    #[test]
    fn bisection_preserves_strength_and_centroid() {
        let mut c = Case::leo(10., false);
        c.hv57(10.);
        let coarse = c.layers.clone();
        c.slabs(10., 0., true);
        assert_eq!(c.layers.len(), coarse.len() * 2);
        for ((z, j), pair) in coarse.into_iter().zip(c.layers.chunks_exact(2)) {
            assert!(((pair[0].1 + pair[1].1) / j - 1.).abs() < 1e-12);
            assert!(((pair[0].0 * pair[0].1 + pair[1].0 * pair[1].1) / (z * j) - 1.).abs() < 1e-12);
        }
    }
}
