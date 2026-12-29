#![no_std]
#![no_main]

use orbital_data_storage_recorder::*;

unsafe extern "C" {
    fn reachable_panic() -> !;
}

#[panic_handler]
fn panic(_: &core::panic::PanicInfo) -> ! {
    // Deliberately undefined. Any reachable panic must fail the link.
    unsafe { reachable_panic() }
}

#[unsafe(no_mangle)]
pub extern "C" fn probe(generated: f64, offer: f64, dt: f64) -> f64 {
    let step = Interval {
        duration_s: dt,
        flow: Flow {
            generated,
            write_limit: 4.,
            offer,
            tx_cap: 6.,
            read_limit: 5.,
        },
    };
    let mut out = [Balance::default(); 3];
    let fill = intervals(0., 10., &[step; 3], &mut out).unwrap_or(-1.);
    core::hint::black_box(out);
    let _ = core::hint::black_box(pieces(fill, 10., generated, offer, dt));
    let change = instant_mb(fill, 10., generated, offer);
    let _ = core::hint::black_box(change);
    fill
}
