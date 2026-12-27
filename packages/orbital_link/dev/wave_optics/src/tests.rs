use super::*;

fn stats(x: &[f64]) -> (f64, f64) {
    let n = x.len() as f64;
    let mean = x.iter().sum::<f64>() / n;
    (
        mean,
        (x.iter().map(|v| (v - mean).powi(2)).sum::<f64>() / (n * (n - 1.))).sqrt(),
    )
}

#[test]
fn vacuum_and_reciprocity() {
    let mut c = Case::leo(90., false);
    c.forward = true;
    let mut g = Grid::new(96, 0.012);
    let w = 0.15;
    let mut vacuum = c.clone();
    vacuum.layers.clear();
    let row = vacuum.draw(&mut g, 0, &[w])[0];
    let expected = 2. * (vacuum.diameter / 2.).powi(2)
        / (w * w + (vacuum.range * vacuum.wavelength / (PI * w)).powi(2));
    assert!((10. * (row[4] / expected).log10()).abs() < 0.01);
    // receive() also checks complex equality and Parseval for each mode.
    let r = c.draw(&mut g, 98, &[w]);
    for row in &r[..4] {
        assert!(row[4] <= row[5] && row[5] <= row[6] && row[6] <= row[7]);
    }
}

#[test]
fn repeatable() {
    let c = Case::leo(30., true);
    let run = |threads| ensemble(&c, 32, 0.01, &[0.04], 7, 7, threads);
    assert_eq!(run(1), run(3));
}

#[test]
fn fitted_and_centroid_ramp() {
    let mut g = Grid::new(64, 0.01);
    let mut c = Case::leo(30., false);
    c.layers.clear();
    let mut p = c.paths(&mut g, 1);
    let k = TAU / 0.64;
    for (i, v) in p.phase[0].iter_mut().enumerate() {
        *v = k * (2. * g.x[i % g.n] - g.x[i / g.n]) + 1.5;
        p.wave[0][i] = cis(*v);
    }
    p.current = g.current(&p.wave[0]);
    for [x, y] in Pupil::new(&g, 0.045, &p).tilts {
        assert!((x - 2. * k).abs() < 1e-10 && (y + k).abs() < 1e-10);
    }
}

// Independent radial/angle quadrature of the Gaussian pupil autocorrelation.
fn otf(w: f64, s: f64, r0: f64, ao: bool) -> f64 {
    let d = |r: f64| 6.88 * (r / r0).powf(5. / 3.);
    let mut sum = 0.;
    for i in 0..512 {
        let t = (i as f64 + 0.5) / 64.;
        let r = t * w;
        for j in 0..64 {
            let (y, x) = (PI * (j as f64 + 0.5) / 64.).sin_cos();
            let residual = if ao {
                2. * d(r) + 2. * d(s) - d((r * x + s).hypot(r * y)) - d((r * x - s).hypot(r * y))
            } else {
                d(r)
            };
            sum += t * (-0.5 * (t * t + residual)).exp();
        }
    }
    sum / 4096.
}

fn tilt_variance(w: f64, r0: f64) -> f64 {
    // Integrate (2πfx)^2 Φ(f) exp(−2π²W²f²) in polar coordinates,
    // f=u³/W removes the Kolmogorov endpoint singularity.
    (0..1000)
        .map(|i| {
            let u = (i as f64 + 0.5) / 1000.;
            3. * PI
                * TAU.powi(2)
                * 0.023
                * r0.powf(-5. / 3.)
                * w.powf(-1. / 3.)
                * (-2. * PI * PI * u.powi(6)).exp()
                / 1000.
        })
        .sum::<f64>()
}

#[test]
#[ignore]
fn tilt_precision() {
    let mut g = Grid::new(40, 0.006);
    let w = 0.03;
    let r0: f64 = 0.12;
    let mut c = Case::leo(90., false);
    c.layers = vec![(1000., r0.powf(-5. / 3.) / c.strength(1.))];
    c.angle = 0.018 / 1000.;
    let sample: Vec<_> = (0..50_000)
        .map(|i| {
            let p = c.paths(&mut g, stream(11, i));
            let [x, y] = Pupil::new(&g, w, &p).tilts[0];
            (x * x + y * y) / 2.
        })
        .collect();
    // The innermost unsampled square has half-width h. Integrate f^(-2/3)
    // to h/cos(theta) over one octant. The Gaussian filter differs from
    // unity by less than 5e-11 here, and is negligible at Nyquist.
    let h = 0.5 / (g.n as f64 * g.dx * 3_f64.powi(c.spectrum.depth as i32));
    let missing = 3.
        * PI
        * TAU.powi(2)
        * 0.023
        * r0.powf(-5. / 3.)
        * (0..1000)
            .map(|i| (h / (PI * (i as f64 + 0.5) / 4000.).cos()).cbrt())
            .sum::<f64>()
        / 1000.;
    let (m, se) = stats(&sample);
    let full = tilt_variance(w, r0);
    eprintln!("tilt {m} ± {se}, continuum {full}, missing {missing}");
    assert!((m - (full - missing)).abs() < 2. * se);
}

#[test]
fn collapse_and_tilt_covariance() {
    let mut g = Grid::new(40, 0.006);
    let w = 0.03;
    let r0: f64 = 0.12;
    let mut c = Case::leo(90., false);
    let j = r0.powf(-5. / 3.) / c.strength(1.);
    c.layers = vec![(1000., j)];
    for s in [0.018, 0.085] {
        c.angle = s / 1000.;
        let mut obs: [Vec<f64>; 3] = Default::default();
        for i in 0..1000 {
            let p = c.paths(&mut g, stream(11, i));
            let a = Pupil::new(&g, w, &p);
            let vac = a.amp.iter().sum::<f64>().powi(2);
            for (k, mode) in [0, 2].into_iter().enumerate() {
                obs[k].push(overlap(&a.launch(&g, &p, mode, 0), &p.collapsed).norm_sqr() / vac);
            }
            let [x, y] = a.tilts[0];
            obs[2].push((x * x + y * y) / 2.);
        }
        let tilt = tilt_variance(w, r0);
        for (sample, truth) in obs
            .iter()
            .zip([otf(w, s, r0, false), otf(w, s, r0, true), tilt])
        {
            let (m, se) = stats(sample);
            eprintln!("shift {s}: {m} ± {se}, theory {truth}");
            assert!((m - truth).abs() < 2. * se);
        }
    }
}

#[test]
fn weak_screen() {
    check_weak_screen(768);
}

#[test]
#[ignore]
fn weak_screen_precision() {
    check_weak_screen(16384);
}

fn check_weak_screen(count: usize) {
    let mut g = Grid::new(64, 0.004);
    let mut c = Case::leo(90., false);
    let z: f64 = 700.;
    let j = 1e-16;
    let w = 0.012;
    c.layers = vec![(z, j)];
    c.angle = 0.;
    c.taper = true;
    let mut point = vec![];
    let mut uplink = vec![];
    for i in 0..count {
        let p = c.paths(&mut g, stream(55, i));
        let a = Pupil::new(&g, w, &p);
        point.push(p.wave[0][g.n * (g.n + 1) / 2].norm_sqr());
        uplink.push(overlap(&a.launch(&g, &p, 0, 0), &p.wave[1]).norm_sqr());
    }
    // First-order intensity transfer of a phase ripple at f is
    // 2 sin(πλzf²), weighted on uplink by the Gaussian amplitude transform.
    let filtered = (0..10000)
        .map(|i| {
            let f = (i as f64 + 0.5) * 0.01;
            0.01 * TAU
                * 4.
                * 0.023
                * c.strength(j)
                * f.powf(-8. / 3.)
                * (PI * c.wavelength * z * f * f).sin().powi(2)
                * (-2. * (PI * w * f).powi(2)).exp()
        })
        .sum::<f64>();
    let rytov = 2.25 * (TAU / c.wavelength).powf(7. / 6.) * j * z.powf(5. / 6.);
    for (x, theory) in [(point, rytov), (uplink, filtered)] {
        let (m, se) = stats(&x);
        let si = (se / m).powi(2) * x.len() as f64;
        // Delta method including the sample mean in the denominator.
        let influence: Vec<_> = x
            .iter()
            .map(|v| {
                let d = v / m - 1.;
                d * d - 2. * si * d
            })
            .collect();
        let (_, error) = stats(&influence);
        eprintln!("n={count} SI {si} ± {error} vs {theory}");
        assert!((si - theory).abs() < 2. * error);
    }
}

#[test]
fn structure_function() {
    let mut g = Grid::new(32, 0.01);
    let s = Spectrum::default();
    let r: f64 = 0.12;
    let d = 6.88 * r.powf(5. / 3.);
    let mut pred = vec![];
    let mut obs = vec![];
    for i in 0..1024 {
        let seed = stream(22, i);
        pred.push(s.structure(&g, seed, r));
        let [a, b] = s.pair(&mut g, seed, r, 1.);
        obs.push((a[0] - b[0]).powi(2));
    }
    for v in [pred, obs] {
        let (m, se) = stats(&v);
        eprintln!("D {m} ± {se} vs {d}");
        assert!((m - d).abs() < 3. * se + 0.03 * d);
    }
}

// Extended diagnostics are kept out of the quick physics checks.
#[test]
#[ignore]
fn separation_sweep() {
    let mut g = Grid::new(64, 0.032);
    for (depth, legacy, randomized) in [
        (0, false, false),
        (3, true, false),
        (12, false, false),
        (12, false, true),
    ] {
        let s = Spectrum {
            depth,
            legacy,
            randomized,
            ..Spectrum::default()
        };
        for r in [0.245_f64, 1.10, 2.20, 6.33, 6.575] {
            let mut obs = vec![];
            let mut pred = vec![];
            for i in 0..1024 {
                let seed = stream(33, i);
                let [a, b] = s.pair(&mut g, seed, r, 1.);
                let theory = 6.88 * r.powf(5. / 3.);
                obs.push((a[0] - b[0]).powi(2) / theory);
                pred.push(s.structure(&g, seed, r) / theory);
            }
            let (m, se) = stats(&obs);
            let (expected, _) = stats(&pred);
            println!("{depth} {legacy} {randomized} r={r} expected={expected:.4} sampled={m:.4} se={se:.4}");
            assert!((m - expected).abs() < 4. * se);
        }
    }
}

#[test]
#[ignore]
fn aperture_averaging() {
    let mut g = Grid::new(128, 0.008);
    for (e, strong) in [(30., false), (30., true), (10., false), (90., false)] {
        let mut c = Case::leo(e, strong);
        c.taper = true;
        let mut power: [Vec<f64>; 3] = Default::default();
        for i in 0..512 {
            let p = c.paths(&mut g, stream(818, i));
            for (v, d) in power.iter_mut().zip([0., 0.05, 0.2]) {
                let a = p.wave[0]
                    .iter()
                    .enumerate()
                    .filter(|(j, _)| g.x[j % g.n].hypot(g.x[j / g.n]) <= d / 2.)
                    .map(|(_, u)| u.norm_sqr())
                    .sum();
                v.push(a);
            }
        }
        println!(
            "e={e} strong={strong} SI {:?}",
            power.map(|x| {
                let (m, se) = stats(&x);
                (se / m).powi(2) * x.len() as f64
            })
        );
    }
}

#[test]
fn refining_pitch_preserves_shared_fourier_coefficients() {
    assert_ne!(stream(818, 93), stream(911, 0));
    let spectrum = Spectrum {
        depth: 0,
        randomized: false,
        ..Spectrum::default()
    };
    let coefficients = |n| {
        let mut grid = Grid::new(n, 1. / n as f64);
        let [_, shifted] = spectrum.pair(&mut grid, 212, 0.043, 1.);
        let mut field: Vec<_> = shifted
            .into_iter()
            .map(|p| C::new(p, 0.) / (n * n) as f64)
            .collect();
        grid.transform(&mut field, false);
        field
    };
    let coarse = coefficients(32);
    let fine = coefficients(64);
    // Exclude the one-sided Nyquist lines when checking the real projection.
    for i in -15_i32..=15 {
        for j in -15_i32..=15 {
            let bin = |n| (i.rem_euclid(n) * n + j.rem_euclid(n)) as usize;
            assert!((coarse[bin(32)] - fine[bin(64)]).norm() < 1e-12);
        }
    }
}

#[test]
fn crop_preserves_both_physical_footprints() {
    let mut c = Case::leo(10., false);
    c.taper = true;
    let full = c.paths(&mut Grid::new(64, 0.008), 42);
    c.crop_screens = true;
    let cropped = c.paths(&mut Grid::new(32, 0.008), 42);
    for k in 0..2 {
        for i in 0..32 {
            let start = (16 + i) * 64 + 16;
            assert_eq!(
                cropped.phase[k][i * 32..i * 32 + 32],
                full.phase[k][start..start + 32]
            );
        }
    }
}

#[test]
fn receiver_normalization_counts_guard_losses() {
    let mut g = Grid::new(16, 0.01);
    let mut c = Case::leo(30., false);
    c.layers.clear();
    let mut p = c.paths(&mut g, 1);
    let input = vec![C::ONE; 256];
    let (field, raw) = p.receive(&mut g, input.clone(), 1., 256.);
    p.screens.push((0., vec![C::new(0.5, 0.); 256]));
    let (dimmed, attenuated) = p.receive(&mut g, input, 1., 256.);
    assert!((dimmed / field - C::new(0.5, 0.)).norm() < 1e-12);
    for (a, b) in raw.into_iter().zip(attenuated) {
        assert!((b / a - 0.25).abs() < 1e-12);
    }
}

#[test]
fn fractional_tilt_endpoints_use_the_same_draw() {
    let mut case = Case::leo(45., true);
    let mut grid = Grid::new(64, 0.012);
    case.tilt_gains = vec![0., 1.];
    let rows = case.draw(&mut grid, 812, &[0.05, 0.1]);
    for (i, group) in rows.as_chunks::<{ MODES.len() }>().0.iter().enumerate() {
        assert_eq!(group[5], group[i]);
    }
}
