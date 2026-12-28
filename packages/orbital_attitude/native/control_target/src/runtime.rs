//! Emulator only. No interrupts, heap, static RAM or operating system.
//! The linker rejects data/bss. No code can access the stack before reset.
use core::arch::{asm, global_asm};

global_asm!(
    r#"
.syntax unified
.thumb
.section .text.reset,"ax"
.global reset
.thumb_func
reset:
    cpsid i
    ldr r0, =0xe000ed88
    ldr r1, =0x00f00000
    str r1, [r0]
    dsb
    isb
    bl paint
    b run

.global paint
.thumb_func
paint:
    mov r0, sp
    ldr r1, =0x20000000
    ldr r2, =0xa55aa55a
1:
    subs r0, #4
    str r2, [r0]
    cmp r0, r1
    bhi 1b
    mov r0, sp
    bx lr

.global low
.thumb_func
low:
    ldr r0, =0x20000000
    ldr r1, =0x20010000
    ldr r2, =0xa55aa55a
2:
    ldr r3, [r0]
    cmp r3, r2
    bne 3f
    adds r0, #4
    cmp r0, r1
    blo 2b
3:
    bx lr
"#
);

extern "C" {
    fn paint() -> u32;
    fn low() -> u32;
    fn panic_in_target() -> !;
}

#[panic_handler]
fn panic(_: &core::panic::PanicInfo) -> ! {
    // Deliberately undefined. A reachable panic must fail the release link.
    unsafe { panic_in_target() }
}

// Leaf routines only touch unused words below the current SP. No interrupts
// or concurrent execution. Paint before each region, scan before repainting.
pub fn mark() -> u32 {
    unsafe { paint() }
}
pub fn bottom() -> u32 {
    unsafe { low() }
}

pub fn init() {
    // System control space on the two emulated boards. No timer interrupts.
    unsafe {
        (0xe000_e014 as *mut u32).write_volatile(0xffffff);
        (0xe000_e018 as *mut u32).write_volatile(0);
        (0xe000_e010 as *mut u32).write_volatile(5);
        let fpscr: u32;
        asm!("vmrs {}, fpscr",out(reg) fpscr);
        report(
            b'F',
            (0xe000_ef40 as *const u32).read_volatile(),
            (0xe000_ef44 as *const u32).read_volatile(),
            fpscr,
        );
        if fpscr & 0x01c00000 != 0 {
            fail(line!())
        }
    }
}

#[inline(always)]
pub fn now() -> u32 {
    // Read the 24-bit down counter. The caller brackets only short regions.
    unsafe { (0xe000_e018 as *const u32).read_volatile() }
}

pub fn calibration() {
    let start = now();
    // Exactly 1024 straight-line instructions between the timer reads,
    // plus the fixed overhead of the reads. No branch timing assumption.
    unsafe {
        asm!(".rept 1024", "nop", ".endr", options(nostack));
    }
    let end = now();
    let next = now();
    report(
        b'C',
        start.wrapping_sub(end) & 0xffffff,
        end.wrapping_sub(next) & 0xffffff,
        0,
    );
}

// Semihosting SYS_WRITEC consumes one byte synchronously. SYS_EXIT_EXTENDED
// reads the two live words below. QEMU is the only supported monitor.
fn call(op: u32, ptr: *const u8) {
    unsafe {
        asm!("bkpt 0xab",inout("r0") op=>_,inout("r1") ptr=>_,options(nostack));
    }
}
pub fn report(tag: u8, a: u32, b: u32, c: u32) {
    call(3, &tag);
    for v in [a, b, c] {
        for shift in (0..8).rev() {
            let x = ((v >> (shift * 4)) & 15) as u8;
            call(3, &(if x < 10 { b'0' + x } else { b'a' + x - 10 }));
        }
    }
    call(3, &b'\n');
}
pub fn exit(code: u32) -> ! {
    call(0x20, [0x20026, code].as_ptr().cast());
    loop {
        core::hint::spin_loop()
    }
}
pub fn fail(line: u32) -> ! {
    report(b'!', line, 0, 0);
    exit(1)
}

// Exported names are reserved by the linker script. Only run is a reset
// destination. The two Rust functions also serve as link audit roots.
#[no_mangle]
pub extern "C" fn run() -> ! {
    super::replay()
}

use orbital_attitude_control::*;
#[no_mangle]
pub fn configure(spec: Spec<'_>, capacity: Capacity) -> Result<Config<'_>, ConfigError> {
    Config::new(spec, capacity)
}

// Also linked alone with this symbol as entry point. External Rust ABI
// arguments keep both demand variants, arbitrary lengths and all results live.
#[no_mangle]
#[inline(never)]
pub fn tick<'a>(
    config: &'a Config<'a>,
    estimate: &'a Estimate,
    demand: Demand<'a>,
    feedback: &'a [f64],
    interval: Interval,
    held: Held<'a>,
    stage: &mut [Staged],
) -> Result<Observation, TickError> {
    prepare(config, estimate, demand, feedback, interval, held)?.evaluate(stage)
}
