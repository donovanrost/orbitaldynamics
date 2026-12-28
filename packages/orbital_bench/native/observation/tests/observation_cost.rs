//! Single-threaded host probe. Count allocations only inside the portable walk.
#[allow(dead_code)]
#[path = "../src/tape.rs"]
mod tape;
use orbital_bench_observation::*;
#[path = "support/cost.rs"]
mod cost;
use cost::{CALLS, median};
use std::{hint::black_box, sync::atomic::Ordering::Relaxed};
use tape::*;

fn main() {
    let loaded = std::env::var_os("OBSERVATION_INPUT").map(|p| std::fs::read(p).unwrap());
    let input = loaded
        .as_deref()
        .unwrap_or(include_bytes!("../fixtures/input.bin"));
    let storage = size_of::<Observation<Host>>()
        + size_of::<Tick>()
        + size_of::<nav::Fix>()
        + 2 * size_of::<shadow::Frame>()
        + size_of::<shadow::Prepared>()
        + size_of::<Output>();
    assert!(storage <= 16 * 1024);
    let t = Tape::decode(input, Case::Nominal).unwrap();
    let steps = || {
        black_box(&t)
            .walk(|_, o| {
                black_box(o);
            })
            .unwrap()
    };
    let full = || {
        black_box(replay(
            &Tape::decode(black_box(input), Case::Nominal).unwrap(),
        ));
    };
    let loaded_sensors = std::env::var_os("SENSOR_INPUT").map(|p| std::fs::read(p).unwrap());
    let sensors = Sensors::decode(
        loaded_sensors
            .as_deref()
            .unwrap_or(include_bytes!("../fixtures/nominal-input.bin")),
    )
    .unwrap();
    let candidate = || {
        black_box(&sensors)
            .walk(|s| {
                black_box(s);
            })
            .unwrap()
    };
    let state = size_of::<control::estimator::Filter<Host>>()
        + size_of::<control::estimator::monitor::PairMonitor>();
    let total = size_of::<candidate::Candidate<Host>>()
        + size_of::<candidate::Inbox>()
        + size_of::<candidate::Sample>()
        + size_of::<nav::Fix>()
        + 2 * size_of::<shadow::Frame>()
        + size_of::<shadow::Prepared>();
    println!("estimator and pair {state} B, inclusive {total} B");
    assert!(state <= 1536 && total <= 16384);
    let before = CALLS.load(Relaxed);
    candidate();
    steps();
    assert_eq!(CALLS.load(Relaxed), before);
    println!(
        "caller {} B, with inputs, output and frames {storage} B, zero allocations",
        size_of::<Observation<Host>>()
    );
    if !cfg!(debug_assertions) && std::env::var_os("OBSERVATION_TIME").is_some() {
        if loaded_sensors.is_some() {
            matched(&sensors);
        }
        for _ in 0..100 {
            steps();
            candidate();
            full()
        }
        for round in 0..7 {
            let (ns, measured) = if round % 2 == 0 {
                (median(steps), median(candidate))
            } else {
                let c = median(candidate);
                (median(steps), c)
            };
            println!("paired {:.2} ns/tick", measured as f64 / 371.);
            let complete = median(full);
            println!(
                "steps {ns} ns, {:.2} ns/tick, decode through encode {complete} ns",
                ns as f64 / 371.
            );
            assert!(ns <= 371000 && complete <= 2000000);
        }
    }
}

// Run on a recorded matched input. Time the complete assessment separately
// from the comparison itself and exclude tape decoding from both.
fn matched(sensors: &Sensors) {
    use std::time::Instant;
    let t = &sensors.plan;
    let mut samples = Vec::with_capacity(1400);
    let mut tick = None;
    let mut forecast = candidate::Forecast::default();
    for round in 0..701 {
        let mut walk = candidate::Candidate::<Host>::new(
            t.epoch,
            &t.prior,
            sensors.paired,
            sensors.trial,
            sensors.evidence.as_ref(),
        )
        .unwrap();
        for (k, row) in sensors.rows.iter().enumerate() {
            let fix = t.fix(k);
            let mut frame = match k {
                300 => Some(t.frames[0]),
                360 => Some(t.frames[1]),
                _ => None,
            };
            let start = frame.as_ref().map(|_| Instant::now());
            let s = black_box(walk.step(row, fix.as_ref(), frame.as_mut()).unwrap());
            if let Some(start) = start {
                if round != 0 {
                    samples.push(start.elapsed().as_nanos());
                }
                tick = Some(s.tick);
                forecast = s.forecast;
            }
        }
    }
    samples.sort_unstable();
    println!(
        "assessment median/max {}/{} ns",
        samples[700], samples[1399]
    );
    let tick = tick.unwrap();
    for round in 0..7 {
        for damping in [round % 2 != 0, round % 2 == 0] {
            forecast.trial.damping = damping;
            let before = CALLS.load(Relaxed);
            let ns = median(|| {
                for _ in 0..32 {
                    black_box(
                        tracking::evidence::<Host>(
                            black_box(&tick),
                            tick.now,
                            10 * SECOND,
                            Some(black_box(&forecast)),
                        )
                        .unwrap(),
                    );
                }
            });
            assert_eq!(before, CALLS.load(Relaxed));
            println!("T{} {:.2} ns", damping as u8, ns as f64 / 32.);
        }
    }
}
