// A dedicated single-threaded executable keeps the test runner outside
// the measured region. Only this test binary installs an allocator.
use orbital_estimation_navigation::*;
use std::alloc::{GlobalAlloc, Layout, System};
use std::hint::black_box;
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};

struct Counting;
static CALLS: AtomicUsize = AtomicUsize::new(0);
#[global_allocator]
static ALLOCATOR: Counting = Counting;

// SAFETY: forward unchanged layouts and pointers to System. The default
// realloc and alloc_zeroed implementations also use these counted methods.
unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        CALLS.fetch_add(1, Relaxed);
        unsafe { System.alloc(layout) }
    }
    unsafe fn dealloc(&self, p: *mut u8, layout: Layout) {
        CALLS.fetch_add(1, Relaxed);
        unsafe { System.dealloc(p, layout) }
    }
}
mod support;
use correlated::{Augmented, Receiver, Workspace};
use support::*;

fn main() {
    let persistent = size_of::<Nav>();
    let scratch = size_of::<Scratch>();
    let total = persistent
        + scratch
        + size_of::<Fix>()
        + size_of::<Report>()
        + size_of::<Prior>()
        + size_of::<i64>();
    println!("persistent {persistent} scratch {scratch} total {total}");
    assert!(persistent <= 512 && scratch <= 2048 && total <= 8192);
    println!(
        "kinematics {} result {}",
        size_of::<Kinematics>(),
        size_of::<Result<Kinematics, Unusable>>()
    );
    assert!(size_of::<Kinematics>() <= 128);
    let mut s = Scratch::default();
    let mut n = ready();
    let mut arc = vec![];
    for i in 1..=60 {
        let t = i * MINUTE;
        let mut predicted = n;
        predicted.step(t, None, &mut s);
        let mut f = Fix {
            tag: t,
            ..fix(predicted.estimate().unwrap().orbit.state)
        };
        f.value[i as usize % 3] += 0.004;
        arc.push((n, f));
        assert_eq!(n.step(t, Some(&f), &mut s).status, Status::Accepted);
    }
    let mut outlier = fix(coast().state);
    outlier.value[0] += 10.;
    let before = CALLS.load(Relaxed);
    for &(mut nav, f) in &arc {
        for dt in [-1, 0, 1, MINUTE / 2, MINUTE, MINUTE + 1] {
            let _ = black_box(nav.kinematics(black_box(f.tag - MINUTE + dt)));
        }
        black_box(nav.step(f.tag, Some(&f), &mut s));
        black_box(nav.step(f.tag, None, &mut s));
        black_box(nav.step(f.tag + MINUTE, None, &mut s));
    }
    let mut nav = ready();
    for i in 1..=7 {
        outlier.tag = i * MINUTE;
        black_box(nav.step(outlier.tag, Some(&outlier), &mut s));
    }
    assert_eq!(before, CALLS.load(Relaxed));
    let persistent = size_of::<Augmented<Host>>();
    let scratch = size_of::<Workspace>();
    let total = persistent
        + scratch
        + size_of::<State>() * 2
        + size_of::<Report>()
        + size_of::<Receiver>()
        + size_of::<i64>();
    println!("G persistent {persistent} scratch {scratch} total {total}");
    assert!(persistent <= 1024 && scratch <= 4096 && total <= 8192);
    let mut gwork = Workspace::default();
    let mut prepared = Vec::with_capacity(60);
    let mut g = Augmented::<Host>::new(
        0,
        prior().state,
        Receiver {
            white: [0.005, 0.00005],
            stationary: [0.00915, 0.0000915],
            rho: 0.77922,
        },
        true,
    )
    .unwrap();
    let before = CALLS.load(Relaxed);
    for (_, f) in &arc {
        prepared.push((g, *f));
        assert_eq!(
            g.step(f.tag, Some(&f.value), &mut gwork).status,
            Status::Accepted
        );
        let _ = black_box(g.navigator().kinematics(f.tag + MINUTE));
    }
    for i in 61..=67 {
        black_box(g.step(i * MINUTE, Some(&outlier.value), &mut gwork));
    }
    assert_eq!(before, CALLS.load(Relaxed));
    if std::env::var_os("NAV_TIME").is_none() {
        return;
    }
    time(
        &arc,
        &mut s,
        |n, f, present, s| n.step(f.tag, present.then_some(f), s),
        |n, t| n.kinematics(t),
    );
    println!("G");
    time(
        &prepared,
        &mut gwork,
        |n, f, present, s| n.step(f.tag, present.then_some(&f.value), s),
        |n, t| n.navigator().kinematics(t),
    );
}
fn time<N: Copy, W>(
    arc: &[(N, Fix)],
    s: &mut W,
    step: impl Fn(&mut N, &Fix, bool, &mut W) -> Report,
    query: impl Fn(&N, i64) -> Result<Kinematics, Unusable>,
) {
    for mode in ["copy", "predict", "correct"] {
        let mut batches = vec![];
        for run in 0..12 {
            let start = std::time::Instant::now();
            for _ in 0..500 {
                for (prepared, f) in arc {
                    let mut nav = *black_box(prepared);
                    let f = black_box(f);
                    if mode != "copy" {
                        black_box(step(&mut nav, f, mode == "correct", black_box(s)));
                    }
                    black_box(&nav);
                }
            }
            let ns = start.elapsed().as_nanos() as f64 / 30000.;
            if run > 0 {
                batches.push(ns);
            }
        }
        batches.sort_by(f64::total_cmp);
        println!(
            "{mode} ns min/median/max {:.2} {:.2} {:.2}",
            batches[0], batches[5], batches[10]
        );
    }
    for mode in ["mixed", "start", "end"] {
        let mut batches = vec![];
        for run in 0..12 {
            let start = std::time::Instant::now();
            for _ in 0..500 {
                for (index, (prepared, f)) in arc.iter().enumerate() {
                    let dt = match mode {
                        "start" => 0,
                        "end" => MINUTE,
                        _ => index as i64 * 1_000_000_000,
                    };
                    let _ = black_box(query(black_box(prepared), black_box(f.tag - MINUTE + dt)));
                }
            }
            let ns = start.elapsed().as_nanos() as f64 / 30000.;
            if run > 0 {
                batches.push(ns);
            }
        }
        batches.sort_by(f64::total_cmp);
        println!(
            "{mode} ns min/median/max {:.2} {:.2} {:.2}",
            batches[0], batches[5], batches[10]
        );
    }
}
