//! Single-threaded host probe. Nothing here is linked into standalone replay.
use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
use std::time::{Duration, Instant};

#[cfg(not(all(
    target_pointer_width = "64",
    any(
        target_os = "macos",
        all(
            target_os = "linux",
            any(target_arch = "x86_64", target_arch = "aarch64")
        )
    )
)))]
compile_error!("recording-latency requires LP64 macOS or x86-64/aarch64 Linux");

struct Count;
#[global_allocator]
static ALLOCATOR: Count = Count;
static CALLS: AtomicUsize = AtomicUsize::new(0);
static BYTES: AtomicUsize = AtomicUsize::new(0);

fn count(size: usize) {
    CALLS.fetch_add(1, Relaxed);
    BYTES.fetch_add(size, Relaxed);
}

// SAFETY: Only nonallocating atomic increments precede forwarding the exact
// caller-supplied pointers, layouts and sizes to the system allocator.
unsafe impl GlobalAlloc for Count {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 {
        count(l.size());
        unsafe { System.alloc(l) }
    }
    unsafe fn alloc_zeroed(&self, l: Layout) -> *mut u8 {
        count(l.size());
        unsafe { System.alloc_zeroed(l) }
    }
    unsafe fn realloc(&self, p: *mut u8, l: Layout, n: usize) -> *mut u8 {
        count(n);
        unsafe { System.realloc(p, l, n) }
    }
    unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
        unsafe { System.dealloc(p, l) }
    }
}

#[repr(C)]
#[derive(Default)]
struct Timeval {
    sec: i64,
    #[cfg(target_os = "macos")]
    micros: i32,
    #[cfg(target_os = "linux")]
    micros: i64,
}

impl Timeval {
    fn us(&self) -> i64 {
        #[cfg(target_os = "macos")]
        let micros = i64::from(self.micros);
        #[cfg(target_os = "linux")]
        let micros = self.micros;
        self.sec * 1_000_000 + micros
    }
}

// sys/resource.h: two timeval fields followed by fourteen longs.
#[repr(C)]
#[derive(Default)]
struct Usage {
    user: Timeval,
    system: Timeval,
    rss: [i64; 4],
    minor: i64,
    major: i64,
    other: [i64; 6],
    voluntary: i64,
    involuntary: i64,
}

unsafe extern "C" {
    fn getrusage(who: i32, usage: *mut Usage) -> i32;
}

fn usage() -> Usage {
    let mut value = Usage::default();
    // SAFETY: RUSAGE_SELF is zero on both ABIs. The pointer covers one
    // writable, aligned struct rusage for the duration of the syscall.
    assert_eq!(unsafe { getrusage(0, &mut value) }, 0);
    value
}

pub struct Sample {
    pub wall: Duration,
    counters: [i64; 6],
    calls: usize,
    bytes: usize,
}

impl Sample {
    pub fn report(&self, arm: &str, id: &str, seed: u64) {
        let [user, sys, minor, major, voluntary, involuntary] = self.counters;
        eprintln!(
            "{arm} {id} {seed} {} {user} {sys} {minor} {major} {voluntary} {involuntary} {} {}",
            self.wall.as_nanos(),
            self.calls,
            self.bytes
        );
        if arm == "warm" {
            assert_eq!(self.calls, 0);
        }
    }
}

pub fn measure<T>(f: impl FnOnce() -> T) -> (T, Sample) {
    let calls = CALLS.load(Relaxed);
    let bytes = BYTES.load(Relaxed);
    let a = usage();
    let start = Instant::now();
    let result = f();
    let wall = start.elapsed();
    let b = usage();
    (
        result,
        Sample {
            wall,
            counters: [
                b.user.us() - a.user.us(),
                b.system.us() - a.system.us(),
                b.minor - a.minor,
                b.major - a.major,
                b.voluntary - a.voluntary,
                b.involuntary - a.involuntary,
            ],
            calls: CALLS.load(Relaxed) - calls,
            bytes: BYTES.load(Relaxed) - bytes,
        },
    )
}

pub fn check() {
    for i in 0..5 {
        measure(|| ()).1.report("check", "empty", i);
    }
    let mut pages = vec![0u8; 32 << 20];
    measure(|| {
        for byte in pages.iter_mut().step_by(4096) {
            *byte = 1;
        }
        std::hint::black_box(&pages);
    })
    .1
    .report("check", "pages", 0);
    measure(|| std::thread::sleep(Duration::from_millis(10)))
        .1
        .report("check", "sleep", 0);
    measure(|| {
        let start = Instant::now();
        while start.elapsed() < Duration::from_millis(300) {
            std::hint::spin_loop();
        }
    })
    .1
    .report("check", "busy", 0);
}
