//! Paired phase projections for the offline uplink experiment.
use super::{cis, overlap, parallel, screen::Random, stream, Case, Grid, Paths, Pupil, C};
use std::f64::consts::{PI, SQRT_2};

// Products of normalized probabilists' Hermite polynomials. Under the
// amplitude weight, sqrt(2) x/W and sqrt(2) y/W are standard normal.
fn basis(x: f64, y: f64) -> [f64; 9] {
    let h2 = |t: f64| (t * t - 1.) / SQRT_2;
    let h3 = |t: f64| t * (t * t - 3.) / 6_f64.sqrt();
    [
        x,
        y,
        h2(x),
        x * y,
        h2(y),
        h3(x),
        h2(x) * y,
        x * h2(y),
        h3(y),
    ]
}

struct Residual<'a> {
    grid: &'a Grid,
    paths: &'a Paths,
    pupil: &'a Pupil,
    width: f64,
    ao: bool,
}
impl Residual<'_> {
    fn samples(&self, mut visit: impl FnMut(f64, f64, [f64; 9])) {
        let g = self.grid;
        for (i, &a) in self.pupil.amp.iter().enumerate() {
            if a < 1e-14 {
                continue;
            }
            let (x, y) = (g.x[i % g.n], g.x[i / g.n]);
            let [u, v] = self.pupil.tilts[0];
            let beacon = if self.ao {
                self.paths.phase[0][i]
            } else {
                x * u + y * v
            };
            visit(
                a,
                self.paths.phase[1][i] - beacon,
                basis(SQRT_2 * x / self.width, SQRT_2 * y / self.width),
            );
        }
    }

    fn project(&self) -> (f64, f64, [f64; 9]) {
        let center = self.grid.n * (self.grid.n / 2) + self.grid.n / 2;
        let origin = self.paths.phase[1][center]
            - if self.ao {
                self.paths.phase[0][center]
            } else {
                0.
            };
        let mut sum = 0.;
        let mut piston = 0.;
        let mut square = 0.;
        let mut coeff = [0.; 9];
        let mut means = [0.; 9];
        self.samples(|a, p, b| {
            // Weighted online centering avoids loss to large screen pistons.
            sum += a;
            let delta = p - piston;
            piston += delta * a / sum;
            square += a * delta * (p - piston);
            for ((c, m), h) in coeff.iter_mut().zip(&mut means).zip(b) {
                *m += a * h;
                *c += a * (p - origin) * h;
            }
        });
        // Remove piston leakage from sampling the infinite-pupil basis on a finite grid.
        for (c, m) in coeff.iter_mut().zip(means) {
            *c = (*c - (piston - origin) * m) / sum;
        }
        (piston, square / sum, coeff)
    }

    fn fields(&self, piston: f64, c: [f64; 9], other: [f64; 9], normal: C, rms: f64) -> [C; 7] {
        let mut field = [C::ZERO; 7];
        let mut sum = 0.;
        let rotated = normal / normal.norm() * c[0].hypot(c[1]);
        self.samples(|a, p, b| {
            let l = c[0] * b[0] + c[1] * b[1];
            let q = c[2] * b[2] + c[3] * b[3] + c[4] * b[4];
            let rest = p - piston - l;
            let phases = [
                p - piston,
                rest,
                p - piston - q,
                rest - q,
                rest + other[0] * b[0] + other[1] * b[1],
                rest + rotated.re * b[0] + rotated.im * b[1],
                rest + rms * (normal.re * b[0] + normal.im * b[1]),
            ];
            sum += a;
            for (f, t) in field.iter_mut().zip(phases) {
                *f += cis(t) * a;
            }
        });
        field.map(|z| z / sum)
    }
}

fn pair(case: &Case, g: &mut Grid, seed: u64, first: usize, widths: &[f64], rms: &[f64]) -> String {
    use std::fmt::Write;
    let seeds = [stream(seed, first), stream(seed, first + 1)];
    let paths = seeds.map(|seed| case.paths(g, seed));
    let mut output = String::new();
    for (k, &w) in widths.iter().enumerate() {
        let mut pupils = paths.each_ref().map(|p| Pupil::new(g, w, p));
        for mode in [1, 2, 5] {
            let gain = if mode == 5 { case.tilt_gains[k] } else { 1. };
            if mode == 5 {
                for pupil in &mut pupils {
                    pupil.tilts[4] = pupil.tilts[4].map(|s| s * gain);
                    for t in &mut pupil.tilts[..2] {
                        *t = t.map(|s| s * gain);
                    }
                }
            }
            let residual = [0, 1].map(|i| Residual {
                grid: g,
                paths: &paths[i],
                pupil: &pupils[i],
                width: w,
                ao: mode == 2,
            });
            let projections = residual.each_ref().map(|r| r.project());
            for i in 0..2 {
                let pupil = &pupils[i];
                let p = &paths[i];
                let scale = PI * (case.diameter / 2.).powi(2) * g.dx.powi(2)
                    / pupil.energy
                    / (case.wavelength * case.range).powi(2);
                let control = if mode == 2 { 2 } else { 1 };
                let power = |m, b, target: &[C]| {
                    scale * overlap(&pupil.launch(g, p, m, b), target).norm_sqr()
                };
                let gg = power(control, 0, &p.collapsed);
                let ww = power(control, 1, &p.wave[1]);
                let (piston, v, c) = projections[i];
                let normal = Random(stream(!seeds[i], k)).normal();
                let fields = residual[i].fields(piston, c, projections[1 - i].2, normal, rms[k]);
                let name = match mode {
                    1 => "tt",
                    2 => "ao",
                    _ => "tt_gain",
                };
                write!(output, "{},{w},{name},{gg},{ww},", first + i).unwrap();
                if mode != 2 {
                    let z = power(5, 1, &p.wave[1]);
                    write!(output, "{z}").unwrap();
                }
                for axis in 0..2 {
                    if mode == 2 {
                        write!(output, ",").unwrap();
                        continue;
                    }
                    let delta = (pupil.tilts[1][axis] - pupil.tilts[0][axis]) * w / SQRT_2;
                    write!(output, ",{delta}").unwrap();
                }
                write!(output, ",{v}").unwrap();
                for x in c {
                    write!(output, ",{x}").unwrap();
                }
                for f in fields {
                    write!(output, ",{},{}", f.re, f.im).unwrap();
                }
                writeln!(output).unwrap();
            }
        }
    }
    output
}

pub fn report(
    case: &Case,
    grid: (usize, f64),
    widths: &[f64],
    rms: &[f64],
    seed: u64,
    count: usize,
    workers: usize,
) {
    assert!(count >= 2 && count.is_multiple_of(2));
    assert_eq!(widths.len(), case.tilt_gains.len());
    assert_eq!(widths.len(), rms.len());
    assert!(rms.iter().all(|x| x.is_finite() && *x >= 0.));
    let pairs = parallel(grid.0, grid.1, count / 2, workers, |g, i| {
        pair(case, g, seed, 2 * i, widths, rms)
    });
    println!("draw,w,mode,gg,ww,z,centroid_dx,centroid_dy,v,x,y,xx,xy,yy,xxx,xxy,xyy,yyy,re,im,no_l_re,no_l_im,no_q_re,no_q_im,rest_re,rest_im,swap_re,swap_im,rotate_re,rotate_im,iso_re,iso_im");
    for rows in pairs {
        print!("{rows}");
    }
}

#[test]
fn paired_paths_match_raw() {
    let mut case = Case::leo(45., true);
    case.tilt_gains = vec![0.91];
    let mut g = Grid::new(96, 0.008);
    let widths = [0.07];
    let seeds = [stream(71, 0), stream(71, 1)];
    let rows = pair(&case, &mut g, 71, 0, &widths, &[0.2]);
    let raw = seeds.map(|seed| case.draw(&mut g, seed, &widths));
    assert_eq!(rows.lines().count(), 6);
    for row in rows.lines() {
        let cols: Vec<_> = row.split(',').collect();
        let i = cols[0].parse::<usize>().unwrap();
        let mode = match cols[2] {
            "tt" => 1,
            "ao" => 2,
            "tt_gain" => 5,
            _ => panic!(),
        };
        assert_eq!(cols[3].parse::<f64>().unwrap(), raw[i][mode][0]);
        assert_eq!(cols[4].parse::<f64>().unwrap(), raw[i][mode][3]);
    }
}

#[test]
fn gaussian_modes_and_quadratic_overlap() {
    let mut case = Case::leo(90., false);
    case.layers.clear();
    let mut grid = Grid::new(128, 0.01);
    let mut paths = case.paths(&mut grid, 0);
    let width = 0.1;
    let (b, q) = (0.83, 1.25);
    for (i, p) in paths.phase[1].iter_mut().enumerate() {
        let x = grid.x[i % grid.n] / width;
        *p = 1e4 + b * x + q * x * x;
    }
    let pupil = Pupil::new(&grid, width, &paths);
    let r = Residual {
        grid: &grid,
        paths: &paths,
        pupil: &pupil,
        width,
        ao: true,
    };
    let (piston, v, c) = r.project();
    let expected = [b / SQRT_2, 0., q / SQRT_2, 0., 0., 0., 0., 0., 0.];
    for (a, e) in c.into_iter().zip(expected) {
        assert!((a - e).abs() < 1e-9);
    }
    assert!((v - (b * b + q * q) / 2.).abs() < 1e-9);
    let f = r.fields(piston, c, [0.; 9], C::ONE, 0.);
    let d = 1. + q * q;
    assert!((f[0].norm_sqr() - (-b * b / (2. * d)).exp() / d.sqrt()).abs() < 1e-9);
    assert!((f[1].norm_sqr() - 1. / d.sqrt()).abs() < 1e-9);
    assert!((f[2].norm_sqr() - (-b * b / 2.).exp()).abs() < 1e-9);
    assert!((f[3] - C::ONE).norm() < 1e-9);
    for (actual, expected) in [(4, 1), (5, 0), (6, 1)] {
        assert!((f[actual] - f[expected]).norm() < 1e-9);
    }
}
