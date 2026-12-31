// A dedicated single-threaded executable keeps the test runner outside
// the measured region. Only this test binary installs an allocator.
use orbital_data_storage_recorder::*;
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
    let step = Interval {
        duration_s: 1.,
        flow: Flow {
            generated: 2.,
            write_limit: 2.,
            offer: 1.,
            tx_cap: 1.,
            read_limit: 1.,
        },
    };
    let steps = vec![step; 16384];
    let mut out = vec![Balance::default(); steps.len()];
    let before = ALLOCATIONS.load(Relaxed);
    let fill = intervals(0., 100., &steps, &mut out).unwrap();
    let mut mb = RecorderMb::new(0., 100.).unwrap();
    for b in &out {
        std::hint::black_box(
            mb.advance(Change {
                produced_bit: b.written,
                offered_bit: b.delivered,
            })
            .unwrap(),
        );
    }
    assert_eq!(ALLOCATIONS.load(Relaxed), before);
    assert_eq!(fill, 100.);
}
