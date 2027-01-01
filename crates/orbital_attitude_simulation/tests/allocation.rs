// A dedicated single-threaded executable keeps the test runner outside
// the measured region. Only this test binary installs an allocator.
use orbital_attitude_simulation::*;
use orbital_foundation_rotation::Quaternion;
use orbital_foundation_rotation::Vector3;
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

fn calls(ticks: usize, measured: bool) -> usize {
    let wheels = [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]].map(|axis| Wheel {
        axis_body: Vector3(axis),
        rated_nm: 0.02,
        capacity_nms: 1.,
        rotor_kg_m2: 0.,
        curve: &[],
    });
    let model = Model {
        vehicle: Vehicle {
            inertia_kg_m2: [[2., 0., 0.], [0., 3., 0.], [0., 0., 4.]],
            wheels: &wheels,
        },
        allocation: Allocation {
            rows_body: &wheels.map(|w| w.axis_body),
        },
    };
    let rows = vec![[1., 0., 0., 0., 0., 0., 0., 0., 0., 0.]; ticks + 1];
    let run: Run = Run {
        epoch_s: 0.,
        duration_s: ticks as f64,
        step_s: 1.,
        initial: Initial {
            attitude: Quaternion([1., 0., 0., 0.]),
            body_rate_rad_s: Vector3::ZERO,
            wheel_momentum_nms: &[0.; 3],
        },
        mode: if measured {
            Mode::Measured {
                tick_ns: 1_000_000_000,
                wheel_max_age_ns: 0,
                references: Some(&rows[..]),
                settle_s: 0.,
            }
        } else {
            Mode::IdealTracking {
                tick_s: 1.,
                gains: Gains {
                    omega_n: 0.2,
                    zeta: 1.,
                },
                settle_s: 0.,
                references: &rows[..],
            }
        },
        orbit: None,
        solver: Solver::default(),
        diagnostics: true,
    };
    let before = CALLS.load(Relaxed);
    let plan = black_box(run).prepare(&model, &NoLoad).unwrap();
    assert_eq!(before, CALLS.load(Relaxed));
    let result = if measured {
        plan.simulate_measured(Empty, Filter::<Empty>::default(), Empty, |record| {
            black_box(record);
            Ok(())
        })
        .unwrap()
    } else {
        plan.simulate(|n, d| {
            black_box((n, d));
            Ok(())
        })
        .unwrap()
    };
    assert_eq!(result.summary.error_samples, ticks + 1);
    drop(result);
    CALLS.load(Relaxed) - before
}

struct Empty;
impl Sensors for Empty {
    fn midpoint(&mut self, _: u64, _: Vector3) -> Result<(), Error> {
        Ok(())
    }
    fn endpoint(&mut self, _: u64, _: SensorSample<'_>) -> Result<Measurements<'_>, Error> {
        Ok(Measurements {
            mid: None,
            end: None,
            tracker: None,
            wheels: None,
        })
    }
}
use orbital_attitude_control::estimator::{Filter, Sqrt};
impl Sqrt for Empty {
    fn sqrt(x: f64) -> f64 {
        x.sqrt()
    }
}
impl Controller for Empty {
    fn tick(&mut self, t: Tick<'_>, u: &mut [f64]) -> Result<Decision, Error> {
        u.fill(0.);
        Ok(if t.hold_ns == 0 {
            Decision::Terminal
        } else {
            Decision::Suppressed
        })
    }
}
fn main() {
    for measured in [false, true] {
        let short = calls(300, measured);
        let long = calls(3000, measured);
        println!("measured={measured} allocator calls for 300 and 3000 holds: {short}, {long}");
        assert_eq!(short, long);
    }
}
