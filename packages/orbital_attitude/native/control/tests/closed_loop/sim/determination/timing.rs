use super::*;
use std::{hint::black_box, time::Instant};
#[test]
#[ignore = "release time per packet"]
fn filter_cost() {
    let mut timings: [Vec<f64>; 3] = Default::default();
    const N: u64 = 200_000;
    for round in 0..8 {
        for j in 0..3 {
            let variant = if round % 2 == 0 { j } else { 2 - j };
            let mut f = Filter::default();
            let start = Instant::now();
            for k in 0..N {
                let now = k * T;
                let end = message(now, [0.00001, 0., 0.]);
                let delay = if variant == 2 { 2 * T } else { 0 };
                let tracker = (now >= delay && (variant != 0 || k < 2)).then(|| Message {
                    arrival: now,
                    ..message(now - delay, [1., 0., 0., 0.])
                });
                black_box(f.tick(black_box(Packet {
                    now,
                    mid: Some(Message {
                        sample: now.saturating_sub(T / 2),
                        ..end
                    }),
                    end: Some(end),
                    tracker,
                })));
            }
            let ns = start.elapsed().as_secs_f64() * 1e9 / N as f64;
            if round > 0 {
                timings[variant].push(ns);
            }
        }
    }
    println!("state {} B", size_of::<Filter>());
    for mut v in timings {
        v.sort_by(f64::total_cmp);
        println!("ns {v:?}");
    }
}
