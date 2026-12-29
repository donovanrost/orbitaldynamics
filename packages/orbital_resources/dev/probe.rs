#![no_std]
#![no_main]

use orbital_resources_energy::*;

unsafe extern "C" {
    fn reachable_panic() -> !;
}

#[panic_handler]
fn panic(_: &core::panic::PanicInfo) -> ! {
    // Deliberately undefined. Any reachable panic must fail the link.
    unsafe { reachable_panic() }
}

#[unsafe(no_mangle)]
pub extern "C" fn probe(initial: f64, capacity: f64, delta: f64) -> f64 {
    let mut rows = [Outcome::default(); 3];
    let remaining = trace(initial, capacity, &[delta; 3], &mut rows).unwrap_or(-1.);
    core::hint::black_box(rows);
    remaining
}
