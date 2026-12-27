// A dedicated single-threaded executable keeps the test runner outside
// the measured region. Only this test binary installs an allocator.
use orbital_attitude_control::*;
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

fn main() {
    let wheels = [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]].map(|axis| Wheel {
        axis,
        allocation: axis,
        capacity_nms: 0.2,
        rated_nm: 0.04,
        rotor_kg_m2: 0.001,
        curve: &[(0., 0.04), (100., 0.04), (200., 0.02)],
    });
    let cfg = Config::new(
        Spec {
            wheels: &wheels,
            inertia_kg_m2: [[2., 0., 0.], [0., 3., 0.], [0., 0., 4.]],
            period_s: 1.,
            gains: Some(Gains {
                omega_n: 0.2,
                zeta: 1.,
            }),
        },
        Capacity {
            wheels: 3,
            curve_points: 3,
        },
    )
    .unwrap();
    let rest = Estimate {
        attitude: [1., 0., 0., 0.],
        body_rate: [0.; 3],
    };
    let tie = Reference::from([0., 0., 0., 1., 0., 0., 0., 0., 0., 0.]);
    let mut stage = [Staged::default(); 3];
    let mut command = [0.; 3];
    let mut reaction = [0.; 3];
    let mut requested = [0.; 3];
    let mut limited = [0.; 3];
    let mut clips = [Clips::default(); 3];
    let mut trace = [None; 3];
    let before = CALLS.load(Relaxed);
    for _ in 0..1024 {
        for (demand, hold_s, estimate, error) in [
            (Demand::Track(&tie), 1., rest, None),
            (Demand::OpenLoop(&[0.03, 0., 0.]), 1., rest, None),
            (Demand::Track(&tie), 0., rest, None),
            (
                Demand::OpenLoop(&[]),
                1.,
                rest,
                Some(TickError::DemandLength),
            ),
            (
                Demand::Track(&tie),
                1.,
                Estimate {
                    body_rate: [1e200, 1e200, 0.],
                    ..rest
                },
                Some(TickError::Command),
            ),
        ] {
            let held = Held {
                command_nm: &mut command,
                predicted_reaction_nm: &mut reaction,
                requested_nm: &mut requested,
                limited_nm: &mut limited,
                clips: &mut clips,
                trace: Some(&mut trace),
            };
            let result = prepare(
                black_box(&cfg),
                black_box(&estimate),
                black_box(demand),
                &[0.14, 0., 0.],
                Interval {
                    elapsed_s: 1.,
                    hold_s,
                },
                black_box(held),
            )
            .and_then(|p| p.evaluate(&mut stage));
            assert_eq!(black_box(result).err(), error);
            black_box((&command, &reaction, &requested, &limited, &clips, &trace));
        }
    }
    assert_eq!(CALLS.load(Relaxed) - before, 0);
}
