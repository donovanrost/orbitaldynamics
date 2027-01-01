// A dedicated single-threaded executable keeps the test runner outside
// the measured region. Only this test binary installs an allocator.
use orbital_resources_projection::*;
use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};

struct Count;
static ALLOCATIONS: AtomicUsize = AtomicUsize::new(0);
#[global_allocator]
static ALLOCATOR: Count = Count;
// SAFETY: forward every allocation and deallocation unchanged to System.
unsafe impl GlobalAlloc for Count {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOCATIONS.fetch_add(1, Relaxed);
        unsafe { System.alloc(layout) }
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        unsafe { System.dealloc(ptr, layout) }
    }
}

fn main() {
    let before = ALLOCATIONS.load(Relaxed);
    let mut p = Projection::new(Initial {
        storage_used_mb: Some(0.),
        storage_capacity_mb: Some(5.),
        battery_used_wh: Some(0.),
        battery_capacity_wh: Some(8.),
        downlink_capacity_mb: Some(1.),
    })
    .unwrap();
    for _ in 0..16384 {
        std::hint::black_box(
            p.advance(Step {
                produced_mb: 1.,
                offered_mb: 0.,
                battery_delta_wh: 1.,
            })
            .unwrap(),
        );
    }
    assert_eq!(ALLOCATIONS.load(Relaxed), before);
    assert_eq!(p.storage_used_mb(), Some(5.));
}
