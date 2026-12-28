use std::{
    alloc::{GlobalAlloc, Layout, System},
    sync::atomic::{AtomicUsize, Ordering::Relaxed},
    time::Instant,
};

struct Count;
#[global_allocator]
static ALLOCATOR: Count = Count;
pub static CALLS: AtomicUsize = AtomicUsize::new(0);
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

pub fn median(mut f: impl FnMut()) -> u128 {
    let mut times = [0; 1000];
    for t in &mut times {
        let start = Instant::now();
        f();
        *t = start.elapsed().as_nanos();
    }
    times.sort_unstable();
    times[500]
}
