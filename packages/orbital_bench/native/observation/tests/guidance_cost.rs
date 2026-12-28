#[allow(dead_code)]
#[path = "guidance/evaluator.rs"]
mod evaluator;
#[allow(dead_code)]
#[path = "guidance/fixture.rs"]
mod fixture;
use evaluator::*;
use fixture::*;
use std::{
    alloc::{GlobalAlloc, Layout, System},
    hint::black_box,
    sync::atomic::{AtomicUsize, Ordering::Relaxed},
    time::Instant,
};

struct Counter;
#[global_allocator]
static COUNTER: Counter = Counter;
static CALLS: AtomicUsize = AtomicUsize::new(0);
// SAFETY: pointers and layouts pass through to the system allocator unchanged.
unsafe impl GlobalAlloc for Counter {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 {
        CALLS.fetch_add(1, Relaxed);
        unsafe { System.alloc(l) }
    }
    unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
        CALLS.fetch_add(1, Relaxed);
        unsafe { System.dealloc(p, l) }
    }
}

fn main() {
    println!(
        "table {} B, result {} B",
        size_of::<Table>(),
        size_of::<Sample>()
    );
    assert!(size_of::<Table>() <= 4096 && size_of::<Sample>() <= 128);
    let [main, half] = cases();
    let faults = main.faults();
    let table = main.table();
    let axial = half.table();
    let mut grant = main.header;
    grant.clearance[1] = 29 * SECOND;
    let restricted = Table::load(grant, &main.commands).unwrap();
    let before = CALLS.load(Relaxed);
    for (plan, c) in [(&table, &main), (&axial, &half)] {
        for r in c.rows.iter().chain(&c.stress) {
            black_box(plan.sample(r.time, r.orbit.as_ref()))
                .row
                .unwrap();
        }
    }
    for (t, o, expected) in faults.iter() {
        assert_eq!(
            black_box(table.sample(*t, o.as_ref())).row.unwrap_err(),
            *expected
        );
    }
    assert_eq!(
        restricted
            .sample(tag::Scenario(30 * SECOND), None)
            .row
            .unwrap_err(),
        Invalid::Uncovered
    );
    assert_eq!(CALLS.load(Relaxed), before);
    println!("zero allocator calls");
    if cfg!(debug_assertions) || std::env::var_os("GUIDANCE_TIME").is_none() {
        return;
    }
    let [_, from, to, _] = main.header.times;
    let (holds, rest) = main
        .rows
        .split_at(main.rows.partition_point(|r| r.time.0 < from));
    let (motion, nadir) = rest.split_at(rest.partition_point(|r| r.time.0 < to));
    for (kind, rows) in [("hold", holds), ("motion", motion), ("nadir", nadir)] {
        let walk = || {
            for row in black_box(rows) {
                black_box(table.sample(row.time, row.orbit.as_ref()));
            }
        };
        for _ in 0..100 {
            walk();
        }
        for _ in 0..5 {
            let mut times = [0; 1000];
            for t in &mut times {
                let start = Instant::now();
                walk();
                *t = start.elapsed().as_nanos();
            }
            times.sort_unstable();
            let ns = times[500] as f64 / rows.len() as f64;
            println!("{kind} {} rows {ns:.2} ns/sample", rows.len());
            assert!(ns <= 250.);
        }
    }
}
