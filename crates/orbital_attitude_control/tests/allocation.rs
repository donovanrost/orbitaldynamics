// A dedicated single-threaded executable keeps the test runner outside
// the measured region. Only this test binary installs an allocator.
use orbital_attitude_control::*;
use orbital_foundation_rotation::{Quaternion, Vector3};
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
use support::{Case, Output};

fn main() {
    check_filter();
    for name in ["tie", "acquisition_6", "reversal"] {
        let case = Case::load(name);
        let wheels = case.wheels();
        let cfg = case.config(&wheels).unwrap();
        let mut stage = vec![Staged::default(); wheels.len()];
        let mut out = Output::new(wheels.len());
        assert_eq!(case.summary().len(), wheels.len());
        let before = CALLS.load(Relaxed);
        for _ in 0..16 {
            for (i, row) in case.rows.iter().enumerate() {
                let reference = row.reference.map(decode_reference);
                let demand = match &reference {
                    Some(r) => Demand::Track(r),
                    None => Demand::OpenLoop(case.open.as_ref().unwrap()),
                };
                let obs = prepare(
                    black_box(&cfg),
                    &row.estimate,
                    demand,
                    &row.feedback,
                    case.interval(i),
                    out.held(true),
                )
                .unwrap()
                .evaluate(&mut stage)
                .unwrap();
                black_box(obs);
                assert_eq!(out.command, row.command);
                assert_eq!(out.reaction, row.reaction);
                assert_eq!(out.requested, row.requested);
                assert_eq!(out.limited, row.limited);
                if let Some(e) = obs.tracking {
                    let norm = |v: Vector3| v.0.into_iter().map(|x| x * x).sum::<f64>().sqrt();
                    assert!((norm(e.delta_rate).to_degrees() - row.rate).abs() < 1e-8);
                    assert!(
                        (2. * norm(e.vector).atan2(e.abs_scalar).to_degrees() - row.angle).abs()
                            < 1e-8
                    );
                }
                black_box(&out);
            }
            let row = &case.rows[0];
            let invalid = prepare(
                &cfg,
                &row.estimate,
                Demand::OpenLoop(&[]),
                &row.feedback,
                case.interval(0),
                out.held(true),
            );
            assert_eq!(black_box(invalid).unwrap_err(), TickError::DemandLength);
            if let Some(r) = row.reference {
                let spin = Estimate {
                    body_rate: Vector3([1e200, 1e200, 0.]),
                    ..row.estimate
                };
                let reference = decode_reference(r);
                let p = prepare(
                    &cfg,
                    black_box(&spin),
                    Demand::Track(&reference),
                    &row.feedback,
                    case.interval(0),
                    out.held(true),
                )
                .unwrap();
                assert_eq!(
                    black_box(p.evaluate(&mut stage)).unwrap_err(),
                    TickError::Command
                );
            }
        }
        assert_eq!(CALLS.load(Relaxed) - before, 0, "{name}");
    }
}

#[allow(dead_code)]
#[path = "closed_loop/estimator.rs"]
mod estimator;
#[allow(dead_code)]
#[path = "closed_loop/policy.rs"]
mod policy;

fn check_filter() {
    use estimator::monitor::{Monitor, Pair};
    use policy::{Message, T};
    let model = Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    let mut monitors = [Monitor::wheels(&cfg, Vector3([1.; 3])), Monitor::default()];
    let mut filters: [estimator::Filter; 2] = Default::default();
    let mut f = estimator::Filter::default();
    let before = CALLS.load(Relaxed);
    for k in 0..100 {
        let now = k * T;
        let end = Message {
            sample: now,
            arrival: now,
            valid: true,
            value: Vector3::ZERO,
        };
        let tracker = (k >= 2 && k % 7 != 0).then(|| Message {
            sample: now - 2 * T,
            arrival: now,
            valid: true,
            value: Quaternion([1., 0., 0., 0.]),
        });
        let p = estimator::Packet {
            now,
            mid: Some(Message {
                sample: now.saturating_sub(T / 2),
                ..end
            }),
            end: Some(end),
            tracker,
        };
        black_box(f.tick(black_box(p)));
        let pair = Pair {
            mid: p.mid,
            end: p.end,
        };
        let feedback = Some(Message {
            sample: now,
            arrival: now,
            valid: true,
            value: [0.; 4],
        });
        let mut primary = p;
        if k == 10 {
            primary.end.as_mut().unwrap().value.0[0] = 0.001;
        }
        for (m, filter) in monitors.iter_mut().zip(&mut filters) {
            let (_, e) = black_box(m.tick(filter, black_box(primary), pair, feedback));
            assert_eq!(e.alarm, k == 10);
        }
    }
    assert_eq!(before, CALLS.load(Relaxed));
}
