// Shared release harness. Time construction and propagation, optionally requesting terminal partials.
use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
use std::{hint::black_box, time::Instant};

static CALLS: AtomicUsize = AtomicUsize::new(0);
struct Count;
// SAFETY: Forward every request unchanged to System. The counter allocates nothing.
unsafe impl GlobalAlloc for Count {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        CALLS.fetch_add(1, Relaxed);
        unsafe { System.alloc(layout) }
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        unsafe { System.dealloc(ptr, layout) }
    }
}
#[global_allocator]
static ALLOC: Count = Count;

fn main() {
    let r = [6000., 3000., 2000.];
    let s = (398_600.441_8_f64 / 35000.).sqrt();
    let v = [-s, 2. * s, 0.];
    let call = || black_box(run(black_box(r), black_box(v)).unwrap());
    let before = CALLS.load(Relaxed);
    let end = call();
    let count = CALLS.load(Relaxed) - before;
    assert_eq!(count, 0);
    assert!(end.into_iter().all(f64::is_finite));
    let n = (398_600.441_8 / 7000_f64.powi(3)).sqrt();
    let (sin, cos) = (n * 600.).sin_cos();
    let mut dr = 0_f64;
    let mut dv = 0_f64;
    for i in 0..3 {
        dr = dr.max((end[i] - (cos * r[i] + sin / n * v[i])).abs());
        dv = dv.max((end[i + 3] - (cos * v[i] - sin * n * r[i])).abs());
    }
    assert!(dr < 1e-6 && dv < 1e-9);
    println!("state {end:?}");
    report(r, v);
    println!("max_abs_km={dr:e} max_abs_km_s={dv:e} allocations={count}");
    for _ in 0..32 {
        call();
    }
    let mut timings = [0.; 9];
    for ns in &mut timings {
        let t = Instant::now();
        for _ in 0..2048 {
            call();
        }
        *ns = t.elapsed().as_secs_f64() * 1e9 / 2048.;
    }
    timings.sort_by(f64::total_cmp);
    println!(
        "ns/arc {:.1} [{:.1}, {:.1}]",
        timings[4], timings[0], timings[8]
    );
}
