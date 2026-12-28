//! Paired outage study. Only the scorer sees the trajectory.
use super::*;
use crate::replay;
use Policy::{Body, Reuse, Spatial};

const POLICIES: [Policy; 3] = [Reuse, Body, Spatial];
const SETTLED: usize = 120;

#[test]
fn prediction_bounds() {
    let q = rotation([1., 0., 0.], 1.2);
    let mut worst = 0_f64;
    for policy in [Body, Spatial] {
        for sign in [-1., 1.] {
            for i in 0..=1000 {
                let angle = i as f64 / 10000.;
                let mut e = Estimate {
                    attitude: q.map(|v| sign * v),
                    body_rate: [0., 2. * angle, 0.],
                };
                let mut r = Motion::Constant(0.).at(0);
                r.rate = e.body_rate;
                let delta = rotation([0., 1., 0.], angle);
                let expected = if policy == Body {
                    r.rate = [0.; 3];
                    product(e.attitude, delta)
                } else {
                    e.body_rate = [0.; 3];
                    product(delta, e.attitude)
                };
                let got = policy.predict(&e, &r, 0.5).unwrap();
                assert_eq!(got.body_rate, e.body_rate);
                for (x, y) in got.attitude.into_iter().zip(expected) {
                    assert!((x - y).abs() < 2e-15);
                }
                worst = worst.max((got.attitude.iter().map(|v| v * v).sum::<f64>() - 1.).abs());
            }
        }
    }
    println!("prediction worst squared norm defect {worst:e}");
    assert!(worst < 2e-12);
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    let (_, rows) = run::<false, true>(
        &cfg,
        Scenario {
            ticks: 1,
            ..Scenario::default()
        },
        4,
    );
    let mut input = rows[0].input;
    input.now = T / 2;
    input.reference = rows[1].input.reference;
    let target = input.reference.as_mut().unwrap();
    target.sample = T / 2;
    target.arrival = T / 2;
    for (attitude, cause) in [(q, PREDICTION), ([0.; 4], BAD_ESTIMATE)] {
        let e = &mut input.estimate.as_mut().unwrap().value;
        e.attitude = attitude;
        e.body_rate = [0., 0.201, 0.];
        let mut cmd = rows[0].command;
        let d = Caller::default()
            .tick_with(
                &cfg,
                &input,
                &mut cmd,
                &mut [Staged::default(); N],
                Body,
                2 * T,
            )
            .unwrap();
        assert_eq!(
            (d.mode, d.causes, cmd.limited),
            (Mode::Suppressed, cause, [0.; N])
        );
    }
}

#[derive(Clone, Copy)]
struct Coast {
    axial: f64,
    peak: f64,
    previous: f64,
    fixed: f64,
}

struct Metrics {
    rate_error: f64,
    peak: f64,
    rms: f64,
    margin: f64,
    suppressed: usize,
    age: u64,
    coast: Option<Coast>,
}

fn measure(s: Scenario, score: &Score, rows: &[Row]) -> Metrics {
    assert_eq!((score.stops, score.clips[2]), ([0; N], 0));
    let (start, gap) = s.outage;
    let delay = s.estimate_delay.div_ceil(T) as usize;
    let first = start + (s.window / T) as usize - delay;
    let end = start + gap;
    let mut age = 0;
    let mut sample = 0;
    let mut suppressed = 0;
    for (k, row) in rows.iter().enumerate() {
        let expected = if k < delay {
            (Mode::Suppressed, NO_ESTIMATE)
        } else if (first..end).contains(&k) {
            (Mode::Suppressed, STALE_ESTIMATE)
        } else if first < end && k == end {
            (Mode::Recovering, 0)
        } else {
            (Mode::Active, 0)
        };
        assert_eq!(
            (row.decision.mode, row.decision.causes),
            expected,
            "{s:?} tick {k}"
        );
        if let Some(e) = row.input.estimate {
            sample = e.sample;
        }
        if (SETTLED..s.ticks).contains(&k) {
            if row.decision.mode == Mode::Active {
                age = age.max(row.input.now - sample);
            } else {
                suppressed += 1;
            }
        }
    }
    assert_eq!(age / T, (delay + gap).min((s.window / T) as usize) as u64);
    // Also sample the matched tick in uninterrupted tracking.
    let (q, w, _) = score.trajectory[first];
    let [a, b, c, d] = q;
    let body = |[x, y, z]: Vector| {
        let [_, i, j, k] = product(product([a, -b, -c, -d], [0., x, y, z]), q);
        [i, j, k]
    };
    let [i, j, k] = body(s.motion.at(first as u64 * T).rate);
    let delta = [w[0] - i, w[1] - j, w[2] - k];
    let coast = (first < end).then(|| {
        let resume = end + 1 - SETTLED;
        let peak = |slice: &[f64]| slice.iter().copied().fold(0., f64::max);
        let return_time = |limit: f64| {
            score.errors[resume..]
                .iter()
                .take(121)
                .position(|&e| e <= limit)
                .map_or(f64::INFINITY, |t| t as f64)
        };
        Coast {
            axial: delta.iter().zip(body(AXIS)).map(|(v, x)| v * x).sum(),
            peak: peak(&score.errors[first - SETTLED..=resume]),
            previous: return_time(peak(&score.errors[..start - SETTLED])),
            fixed: return_time(0.01),
        }
    });
    Metrics {
        rate_error: delta.iter().map(|v| v * v).sum::<f64>().sqrt(),
        peak: score.peak,
        rms: score.rms(),
        margin: score.margin,
        suppressed,
        age,
        coast,
    }
}

fn simulate(cfg: &Config, s: Scenario) -> Metrics {
    let (score, rows) = run::<false, true>(cfg, s, 4);
    measure(s, &score, &rows)
}

#[test]
fn controls() {
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    for (gap, peak, rms, return_s) in [
        (6, "0.04882250", "0.011286", 19.),
        (10, "0.07589738", "0.018087", 21.),
    ] {
        let s = Scenario {
            noisy: true,
            outage: (180, gap),
            ..Scenario::default()
        };
        let (score, rows) = run::<false, true>(&cfg, s, 4);
        let (_, legacy) = crate::trial(Scenario {
            outage: (0, 0),
            inject: if gap == 6 {
                crate::gap::<186>
            } else {
                crate::gap::<190>
            },
            ..s
        });
        assert_eq!(replay::capture(&rows), replay::capture(&legacy));
        let m = measure(s, &score, &rows);
        assert_eq!(format!("{:.8}", m.peak), peak);
        assert_eq!(format!("{:.6}", m.rms), rms);
        assert_eq!(m.coast.unwrap().previous, return_s);
        for policy in [Body, Spatial] {
            let candidate = simulate(&cfg, Scenario { policy, ..s });
            assert!(candidate.peak < 0.05);
        }
    }
    for rate in [1e-3, 3e-3] {
        for w in [1, 2, 3, 5] {
            let m = simulate(
                &cfg,
                Scenario {
                    window: w * T,
                    motion: Motion::Constant(rate),
                    outage: (180, 10),
                    ..Scenario::default()
                },
            );
            let axial = m.coast.unwrap().axial;
            let expected = 0.04 * rate * (w * (w + 1)) as f64 / 2.;
            println!("rate {rate} W{w} axial {axial:e} expected {expected:e}");
            assert!((axial / expected - 1.).abs() < 0.05);
            if w == 2 && rate == 1e-3 {
                assert_eq!(format!("{axial:.8}"), "0.00011995");
            }
        }
    }
    for noisy in [false, true] {
        let s = Scenario {
            noisy,
            ..Scenario::default()
        };
        let (_, baseline) = run::<false, true>(&cfg, s, 4);
        for policy in [Body, Spatial] {
            let (_, candidate) = run::<false, true>(&cfg, Scenario { policy, ..s }, 4);
            assert_eq!(replay::capture(&baseline), replay::capture(&candidate));
        }
    }
}

const COUNT: usize = 256;

fn distribution(label: &str, values: impl Iterator<Item = f64>) {
    let mut v: Vec<_> = values.collect();
    assert_eq!(v.len(), COUNT);
    v.sort_by(f64::total_cmp);
    // Invert equal-tailed Binomial(256, p) tests. Infinity denotes >120 s.
    print!(" {label}");
    for i in [128, 112, 145, 244, 236, 251, 256] {
        print!(" {:.8e}", v[i - 1]);
    }
    print!(" {}", v.iter().filter(|x| x.is_infinite()).count());
}

fn report(label: &str, w: u64, gap: usize, policy: Policy, data: &[Metrics], baseline: &[Metrics]) {
    let n = COUNT as f64;
    let passed = data.iter().filter(|m| m.peak <= 0.05).count();
    let p = passed as f64 / n;
    let z = 1.959963984540054;
    let correction = z * z / n;
    let center = p + correction / 2.;
    let half = z * ((p * (1. - p) + correction / 4.) / n).sqrt();
    let lower = (center - half) / (1. + correction);
    let upper = (center + half) / (1. + correction);
    let min_margin = data.iter().map(|m| m.margin).fold(f64::INFINITY, f64::min);
    let first = &data[0];
    assert!(data
        .iter()
        .all(|m| (m.suppressed, m.age) == (first.suppressed, first.age)));
    print!(
        "{label} {w} {gap} {policy:?} {passed} {lower:.6} {upper:.6} {min_margin:.8} {} {}",
        first.suppressed,
        first.age / T
    );
    distribution("peak", data.iter().map(|m| m.peak));
    distribution("rms", data.iter().map(|m| m.rms));
    distribution(
        "paired",
        data.iter().zip(baseline).map(|(m, b)| m.peak - b.peak),
    );
    if first.coast.is_some() {
        let coast = data.iter().map(|m| m.coast.unwrap());
        distribution("excess", data.iter().map(|m| m.rate_error));
        distribution("axial", coast.clone().map(|c| c.axial));
        distribution("coast", coast.clone().map(|c| c.peak));
        distribution("previous", coast.clone().map(|c| c.previous));
        distribution("fixed", coast.map(|c| c.fixed));
    } else if gap == 0 {
        distribution("uninterrupted", data.iter().map(|m| m.rate_error));
    }
    println!();
}

fn cell(cfg: &Config, label: &str, w: u64, gap: usize) {
    let mut seeds = Noise(Scenario::default().seed);
    let mut placements = Noise(0xbb67ae8584caa73b);
    let mut directions = Noise(0x3c6ef372fe94f82b);
    let mut data = POLICIES.map(|_| Vec::with_capacity(COUNT));
    for index in 0..COUNT {
        let seed = if index == 0 { seeds.0 } else { seeds.next() };
        let start = 150 + ((placements.next() as u128 * 81) >> 64) as usize;
        let mut s = Scenario {
            ticks: 400,
            seed,
            noisy: true,
            outage: (start, gap),
            window: w * T,
            ..Scenario::default()
        };
        match label {
            "nominal" => (),
            "clean" => s.noisy = false,
            "triple" => s.rate_noise = 6e-5,
            "small" | "large" => {
                let z = directions.draw(1.);
                let (sin, cos) = directions.draw(std::f64::consts::PI).sin_cos();
                let radius = (1. - z * z).sqrt();
                let magnitude = if label == "small" { 1e-5 } else { 3e-5 };
                s.offset = [radius * cos, radius * sin, z].map(|v| v * magnitude);
            }
            "hold" => s.motion = Motion::Constant(0.),
            "fast" => s.motion = Motion::Constant(3e-3),
            "harmonic" => s.motion = Motion::Harmonic,
            "delay1" => s.estimate_delay = 300_000_000,
            "delay2" => s.estimate_delay = 1_500_000_000,
            _ => unreachable!(),
        }
        for (policy, results) in POLICIES.into_iter().zip(&mut data) {
            results.push(simulate(cfg, Scenario { policy, ..s }));
        }
    }
    for (policy, results) in POLICIES.into_iter().zip(&data) {
        report(label, w, gap, policy, results, &data[0]);
    }
}

#[test]
#[ignore = "release paired study"]
fn study_grid() {
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    println!("factor W gap policy passes Wilson_lo Wilson_hi min_margin suppressed max_age; each metric: median lo hi p95 lo hi max censored");
    for w in [1, 2, 3, 5] {
        for gap in [0, 2, 4, 6, 8, 10, 15, 20] {
            cell(&cfg, "nominal", w, gap);
        }
        if w != 2 {
            cell(&cfg, "nominal", w, w as usize);
        }
    }
    for gap in [10, 20] {
        cell(&cfg, "nominal", 10, gap);
    }
    for label in [
        "clean", "triple", "small", "large", "hold", "fast", "harmonic", "delay1", "delay2",
    ] {
        for gap in [0, 6, 10, 20] {
            cell(&cfg, label, 2, gap);
        }
    }
}
