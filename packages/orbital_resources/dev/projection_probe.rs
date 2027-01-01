#![no_std]
#![no_main]
use orbital_resources_projection::*;
unsafe extern "C" {
    fn reachable_panic() -> !;
}
#[panic_handler]
fn panic(_: &core::panic::PanicInfo) -> ! {
    unsafe { reachable_panic() }
}
#[unsafe(no_mangle)]
pub extern "C" fn probe(s: f64, c: f64, x: f64, y: f64, delta: f64) {
    let state = core::hint::black_box(Initial {
        storage_used_mb: Some(s),
        storage_capacity_mb: Some(c),
        downlink_capacity_mb: Some(c),
        battery_used_wh: Some(s),
        battery_capacity_wh: Some(c),
    });
    if let Ok(mut p) = Projection::new(state) {
        let _ = core::hint::black_box(p.advance(Step {
            produced_mb: x,
            offered_mb: y,
            battery_delta_wh: delta,
        }));
        core::hint::black_box(p);
    }
}
