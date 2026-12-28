//! Single-threaded host probe. Count allocations only inside the portable walk.
#[allow(dead_code)]
#[path = "../src/tape.rs"]
mod tape;
use orbital_bench_observation::*;
use std::{
    alloc::{GlobalAlloc, Layout, System},
    hint::black_box,
    sync::atomic::{AtomicUsize, Ordering::Relaxed},
    time::Instant,
};
use tape::*;

struct Count;
#[global_allocator]
static ALLOCATOR: Count = Count;
static CALLS: AtomicUsize = AtomicUsize::new(0);
// SAFETY: Forward all pointers and layouts unchanged to the system allocator.
unsafe impl GlobalAlloc for Count {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 {
        CALLS.fetch_add(1, Relaxed);
        unsafe { System.alloc(l) }
    }
    unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
        CALLS.fetch_add(1, Relaxed);
        unsafe { System.dealloc(p, l) }
    }
}

fn median(mut f: impl FnMut()) -> u128 {
    let mut times = [0; 1000];
    for t in &mut times {
        let start = Instant::now();
        f();
        *t = start.elapsed().as_nanos();
    }
    times.sort_unstable();
    times[500]
}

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
    let sensors = Sensors::decode(include_bytes!("../fixtures/nominal-pair-input.bin")).unwrap();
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
