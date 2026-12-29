#![cfg_attr(target_os = "none", no_std)]
#![cfg_attr(target_os = "none", no_main)]

use orbital_attitude_agility::{AxisLimits, Caps, Error, Prepared};
use orbital_foundation_rotation::Vector3 as V;

const DEG: f64 = 180.0 / core::f64::consts::PI;
const AXES: [V; 4] = [
    V([1., 0., 0.]),
    V([-1., 0., 0.]),
    V([0., 0., 1.]),
    V([0., 0., 0.]),
];

fn evaluate(axes: &[V], out: &mut [AxisLimits]) -> Result<(), Error> {
    // Orthogonal triad, zero bias, 0.2 N m s and 0.1 N m per wheel.
    let usable = 0.2 * (1.0 - 0.1);
    let caps = [Caps {
        plus: DEG * usable,
        minus: DEG * usable,
        motor: DEG * 0.1 * (1.0 - 0.2),
    }; 3];
    // Identity allocation times diagonal inertia in kg m².
    let rows = [V([2., 0., 0.]), V([0., 3., 0.]), V([0., 0., 4.])];
    Prepared::new(&caps, &rows, &[], &[])?.evaluate_into(axes, 4., 2., out)
}

#[cfg(not(target_os = "none"))]
fn main() {
    let mut out = [AxisLimits::default(); 4];
    evaluate(&AXES, &mut out).unwrap();
    let declared = AxisLimits {
        rate: 4.,
        accel: 2.,
        ..Default::default()
    };
    let z = AxisLimits {
        rate: DEG * (0.2 * 0.9) / 4.,
        accel: DEG * 0.1 * 0.8 / 4.,
        rate_binding: 3,
        accel_binding: 3,
        leaf: 0,
    };
    assert_eq!(out, [declared, declared, z, declared]);
    assert_eq!(evaluate(&AXES, &mut out[..3]), Err(Error::LengthMismatch));
    assert_eq!(
        evaluate(&[V([f64::MAX, 0., 0.])], &mut out[..1]),
        Err(Error::Arithmetic)
    );
    println!("{out:?}");
}

// Link-only probe. Neither a runtime nor an allocator is provided.
#[cfg(target_os = "none")]
#[unsafe(no_mangle)]
pub extern "C" fn _start() -> ! {
    let mut out = [AxisLimits::default(); 4];
    let result = evaluate(core::hint::black_box(&AXES), &mut out);
    let _ = core::hint::black_box((result, out));
    loop {
        core::hint::spin_loop()
    }
}

#[cfg(target_os = "none")]
#[panic_handler]
fn panic(_: &core::panic::PanicInfo) -> ! {
    // A reachable panic must fail the release link.
    unsafe extern "C" {
        fn unexpected_panic() -> !;
    }
    unsafe { unexpected_panic() }
}
