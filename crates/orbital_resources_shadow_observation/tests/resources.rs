mod common;
#[path = "common/cost.rs"]
mod cost;
use common::*;
use orbital_resources_shadow_observation::*;
use std::{
    alloc::{GlobalAlloc, Layout, System},
    hint::black_box,
    sync::atomic::{AtomicUsize, Ordering},
    time::Instant,
};

struct Counter;
static ALLOCS: AtomicUsize = AtomicUsize::new(0);
// SAFETY: forward every request and its original layout to the system allocator.
unsafe impl GlobalAlloc for Counter {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 {
        ALLOCS.fetch_add(1, Ordering::Relaxed);
        unsafe { System.alloc(l) }
    }
    unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
        unsafe { System.dealloc(p, l) }
    }
}
#[global_allocator]
static ALLOCATOR: Counter = Counter;

fn measure(mut call: impl FnMut(usize)) -> u128 {
    for i in 0..10_000 {
        call(i);
    }
    let mut samples = Vec::with_capacity(100_000);
    for i in 0..100_000 {
        let start = Instant::now();
        call(i);
        samples.push(start.elapsed().as_nanos());
    }
    samples.sort_unstable();
    println!(
        "ns median {} p99 {} max {}",
        samples[49_999], samples[98_999], samples[99_999]
    );
    samples[98_999]
}

fn main() {
    let sizes = [
        size_of::<Prepared>(),
        size_of::<Decision>(),
        size_of::<Slot>(),
    ];
    println!("prepared / decision / slot {sizes:?}");
    assert!(sizes[0] <= 1024 && sizes[1] <= 512 && sizes[2] <= 128);
    let mut mixed: Vec<_> = records().map(|(_, f, _)| *f).collect();
    let mut rng = SplitMix(998);
    let base = frame("nominal");
    for i in 0..mixed.len() {
        let mut f = base;
        put(&mut f, 424, rng.next() % 40_000);
        if i % 4 == 0 {
            put(&mut f, 520, 0);
        }
        mixed.push(f);
    }
    for i in (1..mixed.len()).rev() {
        mixed.swap(i, rng.next() as usize % (i + 1));
    }
    let before = ALLOCS.load(Ordering::Relaxed);
    for f in &mixed {
        black_box(decide(&prepare(black_box(f))));
    }
    assert_eq!(ALLOCS.load(Ordering::Relaxed), before);
    cost::check(
        &mixed,
        std::env::var_os("SHADOW_TIMING").is_some() && !cfg!(debug_assertions),
    );
    if std::env::var_os("SHADOW_TIMING").is_none() {
        return;
    }
    if cfg!(debug_assertions) {
        panic!("use --release");
    }
    let ready: Vec<_> = mixed.iter().map(|f| prepare(f)).collect();
    println!("timer");
    measure(|_| {
        black_box(());
    });
    for _ in 0..5 {
        println!("prepare + decide");
        let p99 = measure(|i| {
            black_box(decide(&prepare(black_box(&mixed[i % mixed.len()]))));
        });
        assert!(p99 <= 10_000);
        println!("decide");
        measure(|i| {
            black_box(decide(black_box(&ready[i % ready.len()])));
        });
    }
}
