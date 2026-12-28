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

use std::time::Instant;

fn main() {
    let base = Tape::decode(include_bytes!("../fixtures/input.bin"), Case::Nominal).unwrap();
    let mut t = Tape::decode(include_bytes!("../fixtures/input.bin"), Case::Nominal).unwrap();
    let plan = include_bytes!("../fixtures/nadir_plan.bin");
    t.frames = [
        plan[8..8 + shadow::SIZE].try_into().unwrap(),
        plan[8 + shadow::SIZE..].try_into().unwrap(),
    ];
    let mut late = None;
    if let Some(path) = std::env::var_os("NADIR_INPUT") {
        let path = std::path::PathBuf::from(path);
        let bytes = std::fs::read(path.with_file_name("nadir-7.in")).unwrap();
        assert!(bytes.starts_with(MOVING) && bytes[MOVING.len()] == moving::Case::Late as u8);
        late = Some(Tape::decode(&bytes[MOVING.len() + 1..], Case::Nominal).unwrap());
        let bytes = std::fs::read(path).unwrap();
        assert!(bytes.starts_with(MOVING) && bytes[MOVING.len()] == 0);
        t = Tape::decode(&bytes[MOVING.len() + 1..], Case::Nominal).unwrap();
    }
    nadir(&t, late.as_ref().unwrap_or(&t), || {
        black_box(&base)
            .walk(|_, o| {
                black_box(o);
            })
            .unwrap()
    });
}

fn nadir(early: &Tape, t: &Tape, baseline: impl Fn() + Copy) {
    let control = || {
        moving_walk(black_box(early), moving::Case::Nominal, |s| {
            black_box(s);
        })
        .unwrap()
    };
    let walk = || {
        moving_walk(black_box(t), moving::Case::Late, |s| {
            black_box(s);
        })
        .unwrap()
    };
    let storage = size_of::<moving::Walk<Host>>()
        + 2 * size_of::<Tick>()
        + size_of::<nav::Fix>()
        + 2 * size_of::<shadow::Frame>()
        + size_of::<shadow::Prepared>()
        + size_of::<moving::Sample>();
    let before = CALLS.load(Relaxed);
    walk();
    assert_eq!(before, CALLS.load(Relaxed));
    assert!(storage <= 16384);
    println!(
        "moving state {}, inclusive {storage}, zero allocations",
        size_of::<moving::Walk<Host>>()
    );
    let mut sim = moving::Walk::<Host>::new(&t.prior, moving::Case::Late).unwrap();
    for k in 0..=360 {
        sim.step(&t.ticks[k], t.fix(k).as_ref(), None).unwrap();
    }
    let nav = sim.navigator();
    let query = || {
        for k in 1..=10 {
            black_box(
                nav.kinematics(black_box(t.prior.tag + ((360 + k) * SECOND) as i64))
                    .unwrap(),
            );
        }
    };
    let reference = || {
        for k in 1..=10 {
            black_box(
                sim.plan()
                    .reference(nav, black_box((360 + k) * SECOND))
                    .unwrap(),
            );
        }
    };
    if cfg!(debug_assertions) || std::env::var_os("NADIR_INPUT").is_none() {
        return;
    }
    for _ in 0..100 {
        walk();
        control();
        baseline();
        query();
        reference();
    }
    for round in 0..7 {
        let (fixed, early_ns, moving) = if round % 2 == 0 {
            (median(baseline), median(control), median(walk))
        } else {
            let m = median(walk);
            let e = median(control);
            (median(baseline), e, m)
        };
        let mut times = [0; 128];
        for ns in &mut times {
            let mut w = moving::Walk::<Host>::new(&t.prior, moving::Case::Late).unwrap();
            for k in 0..360 {
                w.step(&t.ticks[k], t.fix(k).as_ref(), None).unwrap();
            }
            let mut f = t.frames[1];
            let fix = t.fix(360);
            let start = Instant::now();
            let s = black_box(w.step(&t.ticks[360], fix.as_ref(), Some(&mut f)).unwrap());
            *ns = start.elapsed().as_nanos();
            assert!(s.evidence.is_some());
        }
        times.sort_unstable();
        println!(
            "moving fixed/early/late {:.2}/{:.2}/{:.2} ns/tick, query/query+guidance {:.2}/{:.2} ns, assessment tick {} ns",
            fixed as f64 / 371.,
            early_ns as f64 / 371.,
            moving as f64 / 371.,
            median(query) as f64 / 10.,
            median(reference) as f64 / 10.,
            times[64]
        );
        assert!(moving <= fixed + 500 * 371);
    }
}
