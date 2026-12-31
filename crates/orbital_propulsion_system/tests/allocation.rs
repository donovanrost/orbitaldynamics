// A dedicated single-threaded executable keeps the test runner outside
// the measured region. Only this test binary installs an allocator.
use orbital_propulsion_system::*;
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
    let units = [Unit::checked(1., 220., Vector3([1., 0., 0.]), f64::sqrt).unwrap(); 256];
    let rows = [Reserve::Kg(0.01); 256];
    let mut masses = [0.; 256];
    let before = ALLOCATIONS.load(Relaxed);
    let point = combine(&units, 1., f64::sqrt).unwrap();
    let pool = Tank {
        max_load_kg: 20.,
        volume: None,
    }
    .load(45., 10., &rows, &mut masses)
    .unwrap();
    assert!(
        !pool
            .balance()
            .charge(point.mass_flow_kg_s())
            .unwrap()
            .exhausted
    );
    assert_eq!(ALLOCATIONS.load(Relaxed), before);
}
