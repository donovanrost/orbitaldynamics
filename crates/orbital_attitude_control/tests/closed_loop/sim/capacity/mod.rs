//! Acquisition at true wheel stops. Keep measurements separate from the adapter.
use orbital_foundation_rotation::Vector3;
mod metrics;
mod timing;
use super::{stats::*, *};
use crate::{replay, support::Case};
use metrics::*;
use std::array::from_fn;

const CAP: f64 = 0.2;
const BAND: f64 = 1e-4;

fn in_band(h: f64) -> bool {
    h.abs() > CAP && h.abs() <= CAP + BAND
}

fn adapt(raw: &Input) -> Option<Input> {
    let mut f = raw.feedback?;
    if !f.value.into_iter().any(in_band) {
        return None;
    }
    for h in &mut f.value {
        if in_band(*h) {
            *h = CAP.copysign(*h);
        }
    }
    Some(Input {
        feedback: Some(f),
        ..*raw
    })
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum Factor {
    Uniform(f64),
    Axis,
    Zero,
    Biased,
    Rating,
    Skew,
    Gaussian,
    Clean,
    WheelsOnly,
    Large,
}

fn configure(wheels: &mut [Wheel], rows: &mut [Vector3], factor: Factor) {
    if factor == Factor::Large {
        for w in wheels {
            w.capacity_nms = 2.;
            w.curve = &[(0., 0.04), (400., 0.02), (4000., 0.02)];
        }
    } else if factor == Factor::Skew {
        // W = [I v], (W Wᵀ)⁻¹ = I − vvᵀ/2.
        for (i, w) in wheels.iter_mut().enumerate() {
            if i == 3 {
                w.axis_body = Vector3([1. / 3_f64.sqrt(); 3]);
                rows[i] = Vector3(w.axis_body.0.map(|x| x / 2.));
            } else {
                w.axis_body = Vector3::ZERO;
                w.axis_body.0[i] = 1.;
                rows[i] = Vector3(w.axis_body.0.map(|x| x - 1. / 6.));
            }
        }
        for i in 0..3 {
            for j in 0..3 {
                let product: f64 = wheels
                    .iter()
                    .zip(rows.iter())
                    .map(|(w, row)| w.axis_body.0[i] * row.0[j])
                    .sum();
                assert!((product - f64::from(i == j)).abs() < 1e-14);
            }
        }
    }
}

fn acquisition(
    cfg: &Config,
    s: Scenario,
    factor: Factor,
    candidate: bool,
    steps: usize,
) -> (Score, Vec<Row>) {
    let mut plant = start(s);
    match factor {
        Factor::Axis => {
            let mut axis = Noise(s.seed ^ 0x3c6ef372fe94f82b);
            let z = axis.draw(1.);
            let (sin, cos) = axis.draw(std::f64::consts::PI).sin_cos();
            let r = (1. - z * z).sqrt();
            plant.q = rotation(Vector3([r * cos, r * sin, z]), s.angle.to_radians());
        }
        Factor::Zero => plant.h = [0.; N],
        Factor::Biased => plant.h = plant.h.map(|h| 4. * h),
        _ => (),
    }
    let mut uniform = Noise(!s.seed);
    let mut gaussian = Noise(s.seed ^ 0xbb67ae8584caa73b);
    let sense = |p: &Plant, input: &mut Input| {
        let h = &mut input.feedback.as_mut().unwrap().value;
        match factor {
            Factor::Uniform(b) => *h = p.h.map(|v| v + uniform.draw(b)),
            Factor::WheelsOnly => *h = p.h.map(|v| v + uniform.draw(BAND)),
            Factor::Gaussian => {
                for pair in h.as_chunks_mut::<2>().0 {
                    let r = (-2. * (0.5 - gaussian.draw(0.5)).ln()).sqrt() * BAND / 3.;
                    let (sin, cos) = gaussian.draw(std::f64::consts::PI).sin_cos();
                    pair.copy_from_slice(&[r * cos, r * sin]);
                }
                for (v, true_h) in h.iter_mut().zip(p.h) {
                    *v += true_h;
                }
            }
            _ => (),
        }
    };
    simulate::<false, true>(cfg, s, steps, plant, sense, |raw| {
        if candidate {
            adapt(raw)
        } else {
            None
        }
    })
}

#[test]
fn controls() {
    let model = Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    for (angle, rating, bad, stops, clips) in [
        (20., f64::INFINITY, 5, [0, 0, 1, 1], [11, 13, 2]),
        (20., 0.025, 1, [0, 0, 0, 1], [11, 15, 1]),
        (65., f64::INFINITY, 240, [3, 0, 4, 4], [69, 57, 14]),
    ] {
        let s = Scenario {
            angle,
            rating,
            noisy: true,
            ..Scenario::default()
        };
        let (short, rows) = run::<false, true>(&cfg, s, 4);
        assert_eq!(short.stops, stops);
        assert_eq!(short.clips, clips);
        assert_eq!(
            rows.iter()
                .filter(|r| r.decision.causes == BAD_FEEDBACK)
                .count(),
            bad
        );
        if angle == 65. {
            assert_eq!(format!("{:.2}", short.peak), "177.92");
        }
        let (long, tape) = acquisition(
            &cfg,
            Scenario { ticks: 600, ..s },
            Factor::Uniform(BAND),
            false,
            4,
        );
        assert_eq!(short.trajectory, long.trajectory[..301]);
        assert_eq!(replay::capture(&rows[..300]), replay::capture(&tape[..300]));
    }
}

#[test]
fn band_edges_and_faults() {
    let model = Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    let raw = run::<false, true>(
        &cfg,
        Scenario {
            ticks: 1,
            ..Scenario::default()
        },
        4,
    )
    .1[0]
        .input;
    let check = |input: Input, expected| {
        let mut cmd = Command::default();
        let d = Caller::default()
            .tick(
                &cfg,
                adapt(&input).as_ref().unwrap_or(&input),
                &mut cmd,
                &mut [Staged::default(); N],
            )
            .unwrap();
        assert_eq!(d.causes, expected);
        assert_eq!(d.mode == Mode::Active, expected == 0);
        if expected != 0 {
            assert_eq!(cmd.limited, [0.; N]);
        }
    };
    for sign in [-1., 1.] {
        let mut input = raw;
        input.feedback.as_mut().unwrap().value[0] = sign * (CAP + BAND);
        assert_eq!(
            adapt(&input).unwrap().feedback.unwrap().value[0],
            sign * CAP
        );
        check(input, 0);
        input.feedback.as_mut().unwrap().valid = false;
        check(input, BAD_FEEDBACK);
        for h in [(CAP + BAND).next_up(), 0.201, f64::INFINITY, f64::NAN] {
            let mut input = raw;
            input.feedback.as_mut().unwrap().value[0] = sign * h;
            check(input, BAD_FEEDBACK);
            input.estimate.as_mut().unwrap().valid = false;
            check(input, BAD_FEEDBACK | BAD_ESTIMATE);
        }
    }
}

// Double the smaller tail of Binomial(gains + losses, 1/2).
fn mcnemar(gains: usize, losses: usize) -> f64 {
    let n = gains + losses;
    let mut term = 0.5_f64.powi(n as i32);
    let mut sum = term;
    for i in 1..=gains.min(losses) {
        term *= (n + 1 - i) as f64 / i as f64;
        sum += term;
    }
    (2. * sum).min(1.)
}

#[test]
fn exact_pairs() {
    assert_eq!(mcnemar(0, 0), 1.);
    assert_eq!(mcnemar(8, 0), 1. / 128.);
    assert_eq!(mcnemar(1, 7), 18. / 256.);
}

fn cell(model: &Case, angle: usize, factor: Factor, strata: &mut Strata) {
    use Factor::*;
    let mut wheels = model.wheels();
    let mut rows = model.allocation.clone();
    configure(&mut wheels, &mut rows, factor);
    let cfg = model.config_with_rows(&wheels, &rows).unwrap();
    // Long oblique coasts require finer integration for the momentum check.
    let steps = if factor == Axis { 8 } else { 4 };
    let paired = !matches!(factor, Clean | WheelsOnly | Large);
    let in_spec = !matches!(factor, Gaussian) && !matches!(factor, Uniform(b) if b > BAND);
    let mut baseline = Vec::new();
    let mut candidate = Vec::new();
    let mut gains = 0;
    let mut losses = 0;
    let mut unchanged = 0;
    println!("cell {angle} {factor:?}");
    for seed in seeds() {
        let s = Scenario {
            ticks: 600,
            seed,
            angle: angle as f64,
            noisy: !matches!(factor, Clean | WheelsOnly),
            rating: if factor == Rating {
                0.025
            } else {
                f64::INFINITY
            },
            ..Scenario::default()
        };
        let (score, rows) = acquisition(&cfg, s, factor, false, steps);
        if factor == Large {
            assert_eq!(score.stops, [0; N]);
            assert_eq!(score.clips[2], 0);
        }
        let nominal = factor == Uniform(BAND);
        let trace = baseline.is_empty() && nominal;
        if trace {
            println!("baseline trace");
        }
        let b = measure(&cfg, &score, &rows, nominal.then_some(&mut *strata), trace);
        if matches!(factor, Clean | Uniform(0.)) {
            assert!(rows.iter().all(|r| r.decision.mode == Mode::Active));
        }
        if paired {
            let (other, tape) = acquisition(&cfg, s, factor, true, steps);
            if trace {
                println!("V1 trace");
            }
            let v = measure(&cfg, &other, &tape, None, trace);
            if !b.intervention {
                unchanged += 1;
                for (a, z) in rows.iter().zip(&tape) {
                    assert_eq!(replay::fields(a), replay::fields(z));
                }
                assert_eq!(score.trajectory, other.trajectory);
            }
            if in_spec {
                assert!(tape.iter().all(|r| r.decision.mode == Mode::Active));
            }
            gains += usize::from(b.settle.is_infinite() && v.settle.is_finite());
            losses += usize::from(b.settle.is_finite() && v.settle.is_infinite());
            candidate.push(v);
        }
        baseline.push(b);
    }
    let base_pass = report("baseline", &baseline);
    if paired {
        let v1_pass = report("V1", &candidate);
        println!(
            "pairs {gains} {losses} {:.6e} {unchanged}",
            mcnemar(gains, losses)
        );
        assert!(losses <= 2, "{angle} {factor:?} regressions");
        if in_spec && base_pass * 100 < 95 * COUNT {
            assert!(
                gains > losses && mcnemar(gains, losses) < 0.01,
                "{angle} {factor:?} gain"
            );
        }
        if in_spec && matches!(factor, Uniform(_)) {
            assert!(v1_pass * 100 >= 95 * COUNT, "{angle} {factor:?} recovery");
        }
    }
}

#[test]
#[ignore = "release paired acquisition study"]
fn capacity_grid() {
    use Factor::*;
    let model = Case::load("acquisition_6");
    let mut strata = Strata::default();
    for angle in (15..=90).step_by(5).chain([120, 170]) {
        for b in [0., BAND / 4., BAND, 4. * BAND] {
            cell(&model, angle, Uniform(b), &mut strata);
        }
    }
    for angle in [20, 35, 50, 65, 90] {
        for factor in [Axis, Zero, Biased, Rating, Skew, Gaussian] {
            cell(&model, angle, factor, &mut strata);
        }
        if angle != 90 {
            for factor in [Clean, WheelsOnly, Large] {
                cell(&model, angle, factor, &mut strata);
            }
        }
    }
    for (k, [parked, all]) in strata.into_iter().enumerate() {
        parked.verify(k, "parked");
        all.verify(k, "all");
    }
}

#[test]
#[ignore = "release integration sensitivity"]
fn capacity_refinement() {
    let model = Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    for candidate in [false, true] {
        let mut drift = [0_f64; 2];
        let mut shifts = Vec::new();
        let mut flips = 0;
        for seed in seeds() {
            let s = Scenario {
                seed,
                angle: 65.,
                ticks: 600,
                noisy: true,
                ..Scenario::default()
            };
            let [a, b] = [4, 8].map(|steps| {
                let (score, rows) = acquisition(&cfg, s, Factor::Uniform(BAND), candidate, steps);
                let index = usize::from(steps == 8);
                drift[index] = drift[index].max(score.residual);
                measure(&cfg, &score, &rows, None, false).settle
            });
            if seed == Scenario::default().seed {
                println!("first seed {a} {b}");
            }
            flips += usize::from(a.is_finite() != b.is_finite());
            if a.is_finite() && b.is_finite() {
                shifts.push((a - b).abs());
            }
        }
        shifts.sort_by(f64::total_cmp);
        println!(
            "V1={candidate} drift={drift:?} flips={flips} recovered={} median={} max={}",
            shifts.len(),
            shifts[(shifts.len() - 1) / 2],
            shifts.last().unwrap()
        );
    }
}
