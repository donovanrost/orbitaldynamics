//! Link only. The host hardware instruction implements the Sqrt contract.
#![no_std]
use orbital_estimation_navigation::*;
pub struct Host;
impl Sqrt for Host {
    fn sqrt(mut x: f64) -> f64 {
        // SAFETY: scalar FP register only, no memory or stack access.
        unsafe {
            core::arch::asm!("fsqrt {x:d}, {x:d}", x=inout(vreg)x,options(pure,nomem,nostack))
        }
        x
    }
}
#[panic_handler]
fn panic(_: &core::panic::PanicInfo) -> ! {
    unsafe extern "C" {
        fn panic_in_navigation() -> !;
    }
    unsafe { panic_in_navigation() }
}
#[cfg(not(augmented))]
#[unsafe(no_mangle)]
pub fn start(nav: &mut Navigator<Host>, p: &Prior, edit: bool) -> bool {
    #[cfg(trap)]
    panic!();
    *nav = if edit {
        Navigator::gnss_minute()
    } else {
        Navigator::gnss_minute_unedited()
    };
    nav.initialize(p).is_ok()
}
#[cfg(not(augmented))]
#[unsafe(no_mangle)]
pub fn tick(nav: &mut Navigator<Host>, tag: i64, f: Option<&Fix>, s: &mut Scratch) -> Report {
    nav.step(tag, f, s)
}

// Close the image over compiler-generated memory calls. Volatile accesses
// prevent the optimizer converting these loops back to library calls.
// SAFETY: the compiler supplies valid, non-overlapping byte ranges.
#[unsafe(no_mangle)]
unsafe extern "C" fn memcpy(
    dst: *mut core::ffi::c_void,
    src: *const core::ffi::c_void,
    n: usize,
) -> *mut core::ffi::c_void {
    let (dst, src) = (dst.cast::<u8>(), src.cast::<u8>());
    for i in 0..n {
        unsafe { dst.add(i).write_volatile(src.add(i).read_volatile()) }
    }
    dst.cast()
}
#[unsafe(no_mangle)]
unsafe extern "C" fn bzero(dst: *mut u8, n: usize) {
    for i in 0..n {
        unsafe { dst.add(i).write_volatile(0) }
    }
}

#[cfg(not(augmented))]
#[unsafe(no_mangle)]
pub fn query(nav: &Navigator<Host>, now: i64) -> Result<Kinematics, Unusable> {
    nav.kinematics(now)
}

#[cfg(augmented)]
use correlated::{Augmented, Receiver, Workspace};
#[cfg(augmented)]
#[unsafe(no_mangle)]
pub fn start(p: &Prior, model: Receiver, edit: bool) -> Result<Augmented<Host>, Status> {
    #[cfg(trap)]
    panic!();
    Augmented::new(p.tag, p.state, model, edit)
}
#[cfg(augmented)]
#[unsafe(no_mangle)]
pub fn tick(nav: &mut Augmented<Host>, tag: i64, fix: Option<&State>, s: &mut Workspace) -> Report {
    nav.step(tag, fix, s)
}
#[cfg(augmented)]
#[unsafe(no_mangle)]
pub fn query(nav: &Augmented<Host>, now: i64) -> Result<Kinematics, Unusable> {
    nav.navigator().kinematics(now)
}
