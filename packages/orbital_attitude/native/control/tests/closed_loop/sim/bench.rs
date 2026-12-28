//! Host timing only. Keep capture, assertions and scoring out of timed loops.
use super::*;
use std::{hint::black_box, time::Instant};

fn compare<const M: usize>(label: &str, count: usize, mut run: impl FnMut(usize)) {
    let mut values: [Vec<f64>; M] = std::array::from_fn(|_| Vec::new());
    for round in 0..=7 {
        for j in 0..M {
            let i = if round % 2 == 0 { M - 1 - j } else { j };
            let start = Instant::now();
            run(i);
            let ns = start.elapsed().as_secs_f64() * 1e9 / count as f64;
            if round != 0 {
                values[i].push(ns);
            }
        }
    }
    print!("{label} ns/sample");
    for mut v in values {
        v.sort_by(f64::total_cmp);
        print!("  {:.2} ({:.2}–{:.2})", v[3], v[0], v[6]);
    }
    println!();
}

#[test]
#[ignore = "release host benchmark"]
fn timing() {
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    let s = Scenario::default();
    let p = start(s);
    let r = reference(0);
    let base = Input {
        now: 0,
        hold: T,
        estimate: None,
        feedback: None,
        reference: Some(Message {
            sample: 0,
            arrival: 0,
            valid: true,
            value: r,
        }),
    };
    const COUNT: usize = 500_000;
    compare::<3>("direct / active / suppressed", COUNT, |variant| {
        let mut caller = Caller::default();
        let mut cmd = Command::default();
        let mut stage = [Staged::default(); N];
        let mut input = Sensors::new(s.seed).deliver(s, &p, 0, base);
        for k in 0..COUNT {
            let now = k as u64 * T;
            input.now = now;
            let est = input.estimate.as_mut().unwrap();
            est.valid = variant != 2;
            est.sample = now;
            est.arrival = now;
            let f = input.feedback.as_mut().unwrap();
            f.sample = now;
            f.arrival = now;
            let reference = input.reference.as_mut().unwrap();
            reference.sample = now;
            reference.arrival = now;
            let sample = black_box(&input);
            let d = if variant == 0 {
                direct(
                    &cfg,
                    &sample.estimate.as_ref().unwrap().value,
                    &sample.feedback.as_ref().unwrap().value,
                    &sample.reference.as_ref().unwrap().value,
                    Interval {
                        elapsed_s: if k == 0 { 0. } else { 1. },
                        hold_s: seconds(sample.hold),
                    },
                    &mut cmd,
                    &mut stage,
                )
            } else {
                caller.tick(&cfg, sample, &mut cmd, &mut stage).unwrap()
            };
            black_box((&cmd, &d));
        }
    });
    compare::<2>("sensors ideal / noisy", COUNT, |variant| {
        let mut sensors = Sensors::new(s.seed);
        let case = Scenario {
            noisy: variant == 1,
            ..s
        };
        for k in 0..COUNT {
            let input = Input {
                now: k as u64 * T,
                ..base
            };
            black_box(sensors.deliver(case, black_box(&p), k, input));
        }
    });
    for (label, ticks, runs) in [("day", 86400, 1), ("acquisitions", 300, 1024)] {
        compare::<3>(label, runs * (ticks + 1), |variant| {
            for index in 0..runs {
                let seed = s.seed.wrapping_add(index as u64);
                let angle = if runs == 1 {
                    2.
                } else {
                    10. + Noise(seed).draw(8.)
                };
                let case = Scenario {
                    ticks,
                    seed,
                    angle,
                    noisy: variant == 2,
                    ..s
                };
                let result = if variant == 0 {
                    run::<true, false>(&cfg, case, 4)
                } else {
                    run::<false, false>(&cfg, case, 4)
                };
                black_box(result.0.endpoint);
            }
        });
    }
}
