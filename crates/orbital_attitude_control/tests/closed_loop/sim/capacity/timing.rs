use super::*;
use std::{hint::black_box, time::Instant};

fn batch(cfg: &Config, mut raw: Input, candidate: bool) -> f64 {
    let mut caller = Caller::default();
    let mut command = Command::default();
    let mut stage = [Staged::default(); N];
    const SAMPLES: u64 = 500_000;
    let start = Instant::now();
    for k in 0..SAMPLES {
        let now = k * T;
        raw.now = now;
        let e = raw.estimate.as_mut().unwrap();
        let f = raw.feedback.as_mut().unwrap();
        let r = raw.reference.as_mut().unwrap();
        e.sample = now;
        e.arrival = now;
        f.sample = now;
        f.arrival = now;
        r.sample = now;
        r.arrival = now;
        let input = black_box(&raw);
        let copy;
        let delivered = if candidate {
            copy = adapt(input);
            copy.as_ref().unwrap_or(input)
        } else {
            input
        };
        let d = caller
            .tick(cfg, delivered, &mut command, &mut stage)
            .unwrap();
        black_box((&command, d));
    }
    start.elapsed().as_secs_f64() * 1e9 / SAMPLES as f64
}

#[test]
#[ignore = "release host benchmark"]
fn capacity_cost() {
    let model = Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    let input = run::<false, true>(
        &cfg,
        Scenario {
            ticks: 1,
            ..Scenario::default()
        },
        4,
    )
    .1[0]
        .input;
    let mut crossing = input;
    crossing.feedback.as_mut().unwrap().value[0] = CAP + BAND / 2.;
    let mut deltas = Vec::new();
    for round in 0..=7 {
        let a = batch(&cfg, input, false);
        let b = batch(&cfg, input, true);
        let c = batch(&cfg, input, true);
        let d = batch(&cfg, input, false);
        let clamped = batch(&cfg, crossing, true);
        if round > 0 {
            let delta = ((b - a) + (c - d)) / 2.;
            deltas.push(delta);
            println!(
                "ns/tick ABBA {a:.3} {b:.3} {c:.3} {d:.3} delta {delta:.3} clamped {clamped:.3}"
            );
        }
    }
    deltas.sort_by(f64::total_cmp);
    println!("median increment {:.3} ns", deltas[3]);
}
