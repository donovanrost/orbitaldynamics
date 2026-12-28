//! LP64 process counters for single-threaded host probes.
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
pub struct Usage {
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

pub fn usage() -> Usage {
    let mut value = Usage::default();
    // SAFETY: RUSAGE_SELF is zero on both ABIs. The pointer covers one
    // writable, aligned struct rusage for the duration of the syscall.
    assert_eq!(unsafe { getrusage(0, &mut value) }, 0);
    value
}

pub fn delta(a: Usage, b: Usage) -> [i64; 6] {
    [
        b.user.us() - a.user.us(),
        b.system.us() - a.system.us(),
        b.minor - a.minor,
        b.major - a.major,
        b.voluntary - a.voluntary,
        b.involuntary - a.involuntary,
    ]
}
