// A dedicated single-threaded executable keeps the test runner outside
// the measured region. Only this test binary installs an allocator.
use orbital_resources_energy::*;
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
    let steps = vec![1.; 16384];
    let mut out = vec![Outcome::default(); steps.len()];
    let before = ALLOCATIONS.load(Relaxed);
    let fill = trace(0., 100., &steps, &mut out).unwrap();
    assert_eq!(ALLOCATIONS.load(Relaxed), before);
    assert_eq!(fill, 100.);
}
