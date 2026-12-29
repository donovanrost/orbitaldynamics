use super::*;
use orbital_foundation_rotation::{Quaternion, Vector3};
use std::{hint::black_box, time::Instant};
#[test]
#[ignore = "release time per packet"]
fn filter_cost() {
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    let mut timings: [Vec<f64>; 9] = Default::default();

    for round in 0..8 {
        for j in 0..9 {
            let index = if round % 2 == 0 { j } else { 8 - j };
            let variant = index % 3;
            let ns = match index / 3 {
                0 => batch::<0>(&cfg, variant),
                1 => batch::<1>(&cfg, variant),
                _ => batch::<2>(&cfg, variant),
            };
            if round > 0 {
                timings[index].push(ns);
            }
        }
    }
    println!(
        "state {} B + monitor {} B",
        size_of::<Filter>(),
        size_of::<Monitor>()
    );
    for (i, mut v) in timings.into_iter().enumerate() {
        v.sort_by(f64::total_cmp);
        println!(
            "{} {} ns {v:?}",
            ["M0", "M2", "M3"][i / 3],
            ["propagate", "update", "replay"][i % 3]
        );
    }
}

fn batch<const CHECK: usize>(cfg: &Config, variant: usize) -> f64 {
    const N: u64 = 200_000;

    let mut monitor = match CHECK {
        0 => None,
        1 => Some(Monitor::wheels(cfg, Vector3([1.; 3]))),
        _ => Some(Monitor::default()),
    };
    let mut f = Filter::default();
    let start = Instant::now();
    for k in 0..N {
        let now = k * T;
        let end = message(now, Vector3([0.00001, 0., 0.]));
        let delay = if variant == 2 { 2 * T } else { 0 };
        let tracker = (now >= delay && (variant != 0 || k < 2)).then(|| Message {
            arrival: now,
            ..message(now - delay, Quaternion([1., 0., 0., 0.]))
        });
        let packet = black_box(Packet {
            now,
            mid: Some(Message {
                sample: now.saturating_sub(T / 2),
                ..end
            }),
            end: Some(end),
            tracker,
        });
        if let Some(m) = &mut monitor {
            let pair = if CHECK == 2 {
                black_box(Pair {
                    mid: packet.mid,
                    end: packet.end,
                })
            } else {
                Pair::default()
            };
            let feedback = if CHECK == 1 {
                black_box(Some(message(now, [0.; 4])))
            } else {
                None
            };
            black_box(m.tick(&mut f, packet, pair, feedback));
        } else {
            black_box(f.tick(packet));
        }
    }
    start.elapsed().as_secs_f64() * 1e9 / N as f64
}
