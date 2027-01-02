//! Host experiment only. Evaluate the same gravity expression in three scalar modes
//! and an interval mode. Keep differentiation out of acceptance decisions.
mod gravity;
mod interval;

use gravity::{Jet, MuKm3PerS2, PositionKm, Scalar, acceleration, gravity};
use interval::Interval;
use num_dual::{Dual2_64 as Dual, DualNum};
use std::alloc::{GlobalAlloc, Layout, System};
use std::hint::black_box;
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
use std::time::Instant;

static ALLOCS: AtomicUsize = AtomicUsize::new(0);
struct Count;
#[global_allocator]
static ALLOCATOR: Count = Count;
// SAFETY: the single-threaded probe forwards each request unchanged to System.
unsafe impl GlobalAlloc for Count {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 {
        ALLOCS.fetch_add(1, Relaxed);
        unsafe { System.alloc(l) }
    }
    unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
        unsafe { System.dealloc(p, l) }
    }
}

impl Scalar for Dual {
    fn finite(self) -> bool {
        self.re.is_finite() && self.v1.is_finite() && self.v2.is_finite()
    }
    fn positive(self) -> bool {
        self.re > 0.
    }
    fn negative(self) -> bool {
        self.re < 0.
    }
    fn negative_inverse_sqrt(self) -> Self {
        -self.sqrt().recip()
    }
}
const MU: f64 = 398600.4418;
const R: [f64; 3] = [6000., 3000., 2000.];

#[inline(never)]
fn ordinary(r: [f64; 3]) -> [f64; 3] {
    acceleration(PositionKm(r), MuKm3PerS2(MU)).unwrap().0
}

// One seed gives one Jacobian column and the corresponding second partials.
#[inline(never)]
fn local_jet(r: [f64; 3], seed: [f64; 3]) -> [[f64; 3]; 3] {
    let x = std::array::from_fn(|i| Jet(r[i], seed[i], 0.));
    gravity(PositionKm(x), MuKm3PerS2(Jet(MU, 0., 0.)))
        .unwrap()
        .0
        .map(|Jet(a, b, c)| [a, b, c])
}

#[inline(never)]
fn external_dual(r: [f64; 3], seed: [f64; 3]) -> [[f64; 3]; 3] {
    let x = std::array::from_fn(|i| Dual::new(r[i], seed[i], 0.));
    gravity(PositionKm(x), MuKm3PerS2(Dual::from_re(MU)))
        .unwrap()
        .0
        .map(|a| [a.re, a.v1, a.v2])
}

#[inline(never)]
fn enclosure(r: [Interval; 3]) -> Option<[Interval; 3]> {
    gravity(PositionKm(r), MuKm3PerS2(Interval::point(MU))).map(|a| a.0)
}

// One hour at constant net charge, positive inputs only for this experiment.
fn battery(watts: f64) -> (f64, Option<f64>) {
    let trial = Dual::from_re(90.) + Dual::new(watts, 1., 0.);
    if watts < 10. {
        (trial.re, Some(trial.v1))
    } else if watts > 10. {
        (100., Some(0.))
    } else {
        (100., None)
    }
}

fn benchmark<T>(name: &str, op: impl Fn() -> T) {
    const N: usize = 200_000;
    for _ in 0..1000 {
        black_box(op());
    }
    let mut times = [0.; 9];
    let before = ALLOCS.load(Relaxed);
    for t in &mut times {
        let start = Instant::now();
        for _ in 0..N {
            black_box(op());
        }
        *t = start.elapsed().as_secs_f64() * 1e9 / N as f64;
    }
    let count = ALLOCS.load(Relaxed) - before;
    times.sort_by(f64::total_cmp);
    eprintln!(
        "{name} ns/call min {:.2}, median {:.2}, max {:.2}, output bytes {}, allocations {count}",
        times[0],
        times[4],
        times[8],
        std::mem::size_of::<T>()
    );
    assert_eq!(count, 0);
}

fn main() {
    for (case, r) in [R, [0.006, 0.003, 0.002]].into_iter().enumerate() {
        for j in 0..3 {
            for scale in [1., 0.001] {
                let mut seed = [0.; 3];
                seed[j] = scale;
                for (name, rows) in [
                    ("jet", local_jet(r, seed)),
                    ("dual", external_dual(r, seed)),
                ] {
                    for (i, [a, b, c]) in rows.into_iter().enumerate() {
                        println!("partial {name} {case} {i} {j} {scale} {a:e} {b:e} {c:e}");
                    }
                }
            }
        }
    }
    let cube = R.map(|x| Interval(x - 1., x + 1.));
    for Interval(lo, hi) in enclosure(cube).unwrap() {
        println!("box {lo:e} {hi:e}");
    }
    assert!(enclosure([Interval(-1., 1.); 3]).is_none());
    assert!(
        gravity(
            PositionKm([Dual::from_re(0.); 3]),
            MuKm3PerS2(Dual::from_re(MU))
        )
        .is_none()
    );
    assert_eq!(battery(9.), (99., Some(1.)));
    assert_eq!(battery(10.), (100., None));
    assert_eq!(battery(11.), (100., Some(0.)));
    let trial = Interval::point(90.) + Interval(9., 11.);
    let capped = Interval(trial.0.min(100.), trial.1.min(100.));
    assert!(capped.0 <= 99. && capped.1 == 100.);
    println!("battery {} {}", capped.0, capped.1);
    let seed = [1., 0., 0.];
    benchmark("ordinary", || ordinary(black_box(R)));
    benchmark("local_jet", || local_jet(black_box(R), black_box(seed)));
    benchmark("external_dual", || {
        external_dual(black_box(R), black_box(seed))
    });
    benchmark("enclosure", || enclosure(black_box(cube)));
}
