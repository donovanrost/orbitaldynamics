use std::time::Instant;
use wave_optics::{
    ensemble,
    grid::{Grid, C},
    Case, COLUMNS, MODES,
};
fn main() {
    let args: Vec<_> = std::env::args().skip(1).collect();
    assert!(
        args.len() >= 8,
        "panel (10|30|90|strong) n dx count workers seed depth variant [width ...]"
    );
    let strong = args[0] == "strong" || args[7].split(',').any(|s| s == "strong");
    let mut case = Case::leo(
        if args[0] == "strong" {
            30.
        } else {
            args[0].parse().unwrap()
        },
        strong,
    );
    let sine = 500e3 / case.range;
    let n = args[1].parse().unwrap();
    let dx = args[2].parse().unwrap();
    let count = args[3].parse().unwrap();
    let workers = args[4].parse().unwrap();
    let seed = args[5].parse().unwrap();
    case.spectrum.depth = args[6].parse().unwrap();
    let mut raw = false;
    let mut modal = None;
    for flag in args[7].split(',') {
        match flag {
            "base" | "strong" => (),
            _ if flag.starts_with("tilt=") => {
                case.tilt_gains = flag[5..].split(':').map(|s| s.parse().unwrap()).collect();
                assert!(case.tilt_gains.iter().all(|g| (0.0..=1.0).contains(g)));
            }
            "geo" => {
                case.angle = (3.7_f64 / 3600.).to_radians();
                case.range = 36e6 / sine;
                case.diameter = 0.25;
            }
            "screen" => {
                case.layers = vec![(9000. / sine, 1e-12 / sine)];
                case.angle = 50e-6;
            }
            "hv" => {
                case.hv57(sine.asin().to_degrees());
                case.angle = 50e-6;
            }
            _ if flag.starts_with("nm=") => {
                case.wavelength = flag[3..].parse::<f64>().unwrap() * 1e-9;
                assert!(case.wavelength > 0.);
            }
            "fixed" => case.spectrum.randomized = false,
            "legacy" => {
                case.spectrum.randomized = false;
                case.spectrum.legacy = true;
                case.spectrum.depth = 3;
            }
            "taper" => case.taper = true,
            "crop" => case.crop_screens = true,
            "round" => case.rounded = true,
            "finite" => case.finite = true,
            "forward" => case.forward = true,
            _ if flag.starts_with("modal=") => {
                modal = Some(
                    flag[6..]
                        .split(':')
                        .map(|s| s.parse::<f64>().unwrap())
                        .collect::<Vec<_>>(),
                );
            }
            "raw" => raw = true,
            "pilot" => {
                let mut g = Grid::new(n, dx);
                let mut a = vec![C::ONE; n * n];
                let t = Instant::now();
                for _ in 0..32 {
                    g.transform(&mut a, false);
                }
                eprintln!("FFT {:.3} ms", t.elapsed().as_secs_f64() * 1000. / 32.);
            }
            _ if flag.starts_with("outer=") => {
                case.spectrum.outer = flag[6..].parse().unwrap();
                assert!(case.spectrum.outer > 0.);
            }
            _ => panic!("unknown flag {flag}"),
        }
    }
    let widths = if args.len() > 8 {
        args[8..].iter().map(|s| s.parse().unwrap()).collect()
    } else {
        vec![
            0.025, 0.045, 0.070, 0.095, 0.120, 0.145, 0.170, 0.195, 0.220, 0.245,
        ]
    };
    eprintln!(
        "{}; extent {} m, max shift {} m, receiver pitch {} m",
        args.join(" "),
        dx * n as f64,
        case.angle * case.layers.last().unwrap().0,
        (case.range - case.layers.last().unwrap().0) * case.wavelength / (dx * n as f64)
    );
    let t = Instant::now();
    let mut modes = MODES;
    if !case.tilt_gains.is_empty() {
        assert_eq!(case.tilt_gains.len(), widths.len());
        modes[5] = "tt_gain";
    }
    if let Some(rms) = modal {
        assert!(!case.forward && !case.finite && !raw);
        println!("# {}", args.join(" "));
        wave_optics::diagnostics::report(&case, (n, dx), &widths, &rms, seed, count, workers);
        return;
    }
    let draws = ensemble(&case, n, dx, &widths, seed, count, workers);
    eprintln!(
        "{:.3} s, {:.2} ms/draw",
        t.elapsed().as_secs_f64(),
        t.elapsed().as_secs_f64() * 1000. / count as f64
    );
    let extent = dx * n as f64 * if case.crop_screens { 2. } else { 1. };
    let shifts = case
        .layers
        .iter()
        .map(|(z, _)| {
            let s = z * case.angle;
            let s = if case.rounded {
                (s / dx).round() * dx
            } else {
                s
            };
            if !case.spectrum.randomized && s > extent / 2. {
                eprintln!("warning: fixed FFT band wraps at shift {s} m");
            }
            let folded = if case.spectrum.randomized {
                s
            } else {
                (s - (s / extent).round() * extent).abs()
            };
            format!("{s}/{folded}")
        })
        .collect::<Vec<_>>();
    println!(
        "# {} shifts_m/fft_separation_m {}",
        args.join(" "),
        shifts.join(" ")
    );
    if raw {
        println!("draw,w,mode,{}", COLUMNS.join(","));
        for (i, d) in draws.iter().enumerate() {
            for (k, row) in d.iter().enumerate() {
                println!(
                    "{i},{},{},{}",
                    widths[k / MODES.len()],
                    modes[k % MODES.len()],
                    row.iter()
                        .map(|v| if *v > 0. {
                            v.to_string()
                        } else {
                            String::new()
                        })
                        .collect::<Vec<_>>()
                        .join(",")
                );
            }
        }
    } else {
        println!("w,mode,path,mean,se,si,p01_over_mean,p001_over_mean");
        for k in 0..draws[0].len() {
            for (j, name) in COLUMNS.iter().enumerate() {
                let mut a: Vec<_> = draws.iter().map(|d| d[k][j]).collect();
                let m = count as f64;
                let mean = a.iter().sum::<f64>() / m;
                if mean == 0. {
                    continue;
                }
                let var = a.iter().map(|v| (v - mean).powi(2)).sum::<f64>() / (m - 1.);
                a.sort_by(f64::total_cmp);
                println!(
                    "{},{},{name},{mean},{},{},{},{}",
                    widths[k / MODES.len()],
                    modes[k % MODES.len()],
                    (var / m).sqrt(),
                    var / mean.powi(2),
                    a[(count - 1) / 100] / mean,
                    a[(count - 1) / 1000] / mean
                );
            }
        }
    }
}
