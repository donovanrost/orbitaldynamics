# Bounded attitude target trial

The [pilot review](../../../docs/feature_set/shared_rust_pilot_review.md) leaves hardware timing and physical deadline recovery open.

## Choices before measurement

Use one release Rust build per [QEMU board](https://www.qemu.org/docs/master/system/arm/mps2.html).
Both use thumbv7em-none-eabihf, abort on panic and have no allocator.
The primary mps2-an500 profile selects cortex-m7 for hardware binary64
(FPv5-D16). The mps2-an386 contrast uses the default single-precision
target and software binary64 on Cortex-M4. This keeps the same law and
precision while exposing the cost of software arithmetic. Require nearest
ties to even, gradual underflow and separate products and sums. Cortex-R
would require another runtime and is outside this comparison.

Keep recorded intervals (nominally one second). Stress at 100 ms for
ten times the capture rate. Allow eight wheels (twice the capture array)
and sixteen points per wheel to exercise deeper searches than the fixtures.
Reserve 32 KiB for linked control code and constants, 8 KiB for caller data
including the 2 KiB of curve pairs, and 2 KiB incremental stack for preparation
and evaluation. These are research partitions to leave room for other tasks.
Report harness, policy and fixture costs separately.

The hardware goal is 1 ms (1% of a stress frame). Independently test a
synthetic limit of 300,000 instruction equivalents and inject a short deadline.
Publish zero on a miss and resume on the next timely tick. Use
[virtual time](https://www.qemu.org/docs/master/devel/tcg-icount.html)
with shift 5 (32 ns per instruction) and a 25 MHz SysTick. Include read
overhead. No cycle conversion or worst-case guarantee follows.

## Reproduce

From the repository root on the measured arm64 macOS host with Rust 1.100.0,
Python 3.15 and QEMU 11.2.0, install the development tools once and run offline.

```sh
rustup target add thumbv7em-none-eabihf
rustup component add llvm-tools
brew install qemu
cargo tree --locked --offline -e features
cargo test --release --locked --offline
cd packages/orbital_attitude/native/control_target
cargo tree --locked --offline -e features --target thumbv7em-none-eabihf
python3 trial.py
```

The [driver](../native/control_target/trial.py) builds both profiles, each
with and without TICK_PROBE, audits sections, symbols, direct calls and FP
instructions, runs the two replay images and checks sample counts and goals.
It saves disassembly and raw output under the attitude package's
`_build/cargo/target-trial`. Equivalent individual replay commands from the
same directory follow. Substitute m4, mps2-an386 and omit the CPU override
for the contrast. The probe is a link test only and cannot boot.

```sh
target=thumbv7em-none-eabihf
dest=../../_build/cargo/target-trial/m7/replay
RUSTFLAGS="-Ctarget-cpu=cortex-m7" \
  cargo build --release --locked --offline --target "$target" --target-dir "$dest"
qemu-system-arm -M mps2-an500 -nographic -monitor none -serial none \
  -semihosting-config enable=on,target=native -icount shift=5 \
  -kernel "$dest/$target/release/control_target"
```

Run only trusted images with native semihosting. This optional experiment
does not enter the Mix compiler or require QEMU in ordinary tests. The
ground build still names the dynamics manifest explicitly and the portable
host tests run in the [root workspace](../../../docs/rust.md). The Cargo unit
in `tools/test --jobs 1 attitude` runs those tests alongside the Mix suite.

## Host evidence

The [generator](../native/control_target/build.rs) uses the existing fixture
reader and the host controller. It emits immutable models and little-endian
input and expected output words in Cargo's build directory. The
[host replay](../../../crates/orbital_attitude_control/tests/replay.rs) independently checks
the same 51 samples in 15 active short histories and 301 acquisition
samples against ground torque bits, clip decisions and totals. Angle and
rate errors use the existing absolute 1e-8 plus relative 1e-9 tolerance in
degrees and degrees/s. Three passive histories have no ticks. Other
acquisitions lack per-tick history. The host also checks rejected gains
and the allocator counter (zero calls over 5,024 attempts). The separate
81-row [inbox](../../../crates/orbital_attitude_control/tests/data/closed_loop.txt) already contains
raw expectations. Its decoder and caller policy are shared by path.
No dynamics integrator, simulated truth, JSON parser or host allocator
enters the target.

On an M1 Pro, arm64 macOS, Rust 1.100.0, release thin LTO, one codegen
unit, the [isolated comparison](dynamics_baseline.md#isolated-controller-cost)
used the portable half of the original timing driver in two scratch builds.
Identical momentum advance, controller and diagnostic accounting, one warm
pair and seven alternating pairs of about 500,000 samples per cell.
Values are median ns/sample (range). Only the evaluation changes enter
this timed loop. Configuration validation is before the timer.

| Case | Trace | Before | After |
| --- | --- | --- | --- |
| Half turn | off | 56.83 (56.74–57.08) | 55.84 (55.56–56.08) |
| Half turn | on | 58.23 (58.11–58.62) | 57.29 (56.87–57.65) |
| Acquisition | off | 102.39 (102.21–102.53) | 102.66 (102.33–102.92) |
| Acquisition | on | 106.64 (106.45–106.81) | 106.61 (106.49–106.91) |
| Reversal | off | 32.32 (32.03–32.45) | 31.76 (31.67–31.84) |
| Reversal | on | 32.88 (32.53–33.17) | 32.21 (32.07–32.45) |

Largest median increase was 0.27 ns, below the 2% investigation threshold.
These isolated measurements do not predict throughput of a propagation.

### Why the two ground builds differed

Reproduced both archived [distributed trial](../../orbital_bench/dev/attitude_trial.md#linux-bridge)
digest lists exactly, 1,024 of 1,024 each, on macOS and the native Linux
arm64 bridge image. Compared deterministic external terms with timings
removed, using the same seed and zero-based indexes. Three interventions
in disposable builds established where the differences entered.

1. The [scenario generator](../test/support/baseline/scenarios.ex) uses
   integer recurrence, then a rotation-vector norm and platform sine and
   cosine for a constant hold. All half angles matched. Sine differed 38
   times and cosine 55, across 89 indexes. After normalization 87 work
   items differed. At index 6, before tick zero, sin(0.945623938750279)
   was 0.8108622436809699 on macOS and 0.81086224368097 on Linux.
   Substituting just the macOS sine and cosine pairs on Linux reproduced
   all input bytes. The first differing sampled profile row there was 3.
2. Run Linux on those identical inputs. Differences fell from 125 to 47.
   In a scratch [host simulator](../../../crates/orbital_attitude_simulation/src/control.rs) and
   [adaptive stepper](../../../crates/orbital_attitude_simulation/src/step.rs), record the two
   arguments and result bits of each atan2 and powf. Logging reproduced
   the unchanged Linux results. Evaluate those pairs on macOS and replace
   only differing results on Linux by exact argument-bit lookup. At index
   11, tick zero, atan2(0.756991910320037, 0.6534242478742437) returned
   0.8586971783543823 on macOS and 0.8586971783543822 on Linux.
   Replacing atan2 alone left just index 700. Replacing powf alone left
   46 cases, affecting peak angle in 18 and RMS in 29 with one overlap.
3. Index 700 first differed in sampled row 3. The step factor
   powf(2.463361508303744, −0.2) was 0.8350151782148634 on macOS and
   0.8350151782148635 on Linux. With identical inputs this was the sole
   differing profile and final state (maximum wheel momentum delta
   3.61e-16 N m s). Replacing both functions gave byte equality on all
   1,024 results. Matching calls can affect subsequent arguments, so this
   intervention establishes sufficiency on this corpus only.

With native inputs 88 profiles and final states differed, 35 wheel summaries
and 33 integrator summaries. Maximum absolute final component differences
were 3.39e-15 in quaternion, 8.85e-15 deg/s in rate and 1.32e-15 N m s
in momentum. Peak and RMS angle deltas were at most 4.27e-14 and 1.85e-13
degrees. Keep the existing build-identity check. This experiment does
not certify cross-build equivalence or change the fixtures.

Ground norms and normalization use square roots. The fixed hold needs no
slew interpolation. The trajectory dependency supplies basic dot products
here. Its optional illumination geometry also uses sqrt, asin, atan2,
sin and cos and was inactive. Platform transcendentals are not pinned
across these builds. No fused contraction in shared control is needed
to explain the discrepancies. Pinning ground math would require separate
validation of adaptive grids, artifact identity and checkpoint reuse.

## Static target evidence

The [release crate](../native/control_target/Cargo.toml) links only
orbital_attitude_control, also its only build dependency. The default
feature activates nothing. Both support no_std at runtime. The host build
script uses std. No Rustler, operating system, network, simulator, device
crate, global allocator or allocation symbol occurs in either image.
The shared library forbids unsafe code. The harness denies it outside
[runtime](../native/control_target/src/runtime.rs), which owns exported
symbols, reset, coprocessor access, timer registers, stack painting, and
synchronous semihosted byte output and exit. The two-word vector table
assumes no interrupt service. The linker rejects nonempty data or BSS
instead of requiring startup copies or clearing.

The probe retains generic setup and tick roots with externally supplied
Rust arguments and returned results. Both probe and full replay use
abort and a panic handler referring to an undefined symbol. All four
linked. Adding a reachable assertion to the probe in a scratch copy failed
the link at panic_in_target. This covers these optimized images only.
Direct tick graphs contained 6 and 21 functions respectively with no
observed recursion or indirect calls. Stable rustc produced no
.stack_sizes section. The driver instead follows the linked Thumb
instructions from tick in each probe and replay, taking both paths at
conditional branches and checking consistent stack depth at joins.
It counts register saves, immediate stack adjustments and pre-indexed
stores, checks restores and returns, and follows direct calls at the
current depth. Tail transfers require a restored stack. Unrecognized
stack writes or indirect transfers fail the audit. The controller forbids
unsafe code and the tick wrapper contains no assembly.

For these images the maximum call-path depths from tick are 616 bytes
on M7 and 1,000 on M4, matching the painted peaks below. This calculation
assumes normal ABI returns, valid memory and no interrupts. It excludes
the caller, setup and runtime. The checker recognizes the instruction
patterns of these builds and is not a general Thumb verifier.

| Bytes | M7 | M4 |
| --- | ---: | ---: |
| Setup and tick probe text, including helpers | 10,954 | 23,114 |
| Probe read-only data | 0 | 0 |
| Probe ELF on disk | 78,584 | 93,212 |
| Replay text including harness | 35,604 | 49,162 |
| Replay read-only data including fixtures | 227,017 | 227,017 |
| Vectors per image | 8 | 8 |
| Replay ELF on disk | 332,660 | 348,864 |
| Static writable RAM | 0 | 0 |

ELF file sizes include headers, alignment and symbols. Both probes fit
32 KiB. The target layout for eight wheel descriptors, 128 curve pairs,
configuration, scratch, estimate, reference, interval, feedback, open
demand, two output buffers and observation is 4,352 bytes against 8 KiB.
Each output is 392 bytes, staging 384 and the separate inbox caller 160.
The harness puts working storage on its stack. Do not add these sizes to
the total painted depth.

The controller uses binary64 arithmetic, comparisons, finite and normal
tests, sign operations and extrema. Ordered dynamic bounds preserve signed
zero on ties. Positive capacity and accepted inertia scale avoid ambiguous
zero extrema. The M7 disassembly contains hardware double operations
including vdiv.f64. Neither profile showed fused multiply-add/subtract.
Both probes use compiler_builtins memcpy and __aeabi_memcpy4 and
__aeabi_memcpy8 for byte copies. Both replays add __aeabi_memclr8
and __aeabi_ul2d for clearing and nanosecond conversion. Both M4 images
also contain __aeabi_dadd, dsub, dmul, ddiv, dcmpeq, dcmpge, dcmpgt,
dcmple, dcmplt and dcmpun (same prefix), with compiler_builtins
__adddf3, __muldf3 and __divdf3. No target transcendental library.
The replay checks those arithmetic and conversion paths on recorded
values. It cannot establish correct rounding for every software input.

## Emulator evidence

Both builds matched every expected word on all 433 rows, including
tracking components, stored momentum, status, retained terminal outputs,
clips, enabled traces, inbox decisions and suppression. Changing one
input bit in a scratch tape reported case 0, row 0, output word 23 and
both bit patterns. MVFR0/MVFR1 read 10110221/12000011 on M7 and
10110021/11000011 on M4 (hex). Both started at FPSCR zero and returned
the exact subnormal for half the minimum normal binary64.

[Stress checks](../native/control_target/src/stress.rs) reject the 64-wheel
history model and a 17-point curve at setup. Preparation and evaluation
scan at most eight wheels per pass. Each active search halves a span of
at most 16 points (four halvings and a final comparison). Setup alone
scans all curve pairs. Inbox validation can remove at most three invalid
channels before retrying with neutral values. Rejection tests cover every
tick error variant, including nonfinite channels, bad attitudes, lengths,
timing, over-capacity feedback and arithmetic overflow. Seeded held words
including traces, NaNs and negative zero survived every rejection.

The stress array uses all 16 points per wheel. Starting at 14.99 N m s
with a 15 N m s cap, 2 N m rating and 1 N m envelope reaches the last
segment and clips for all three reasons. One wheel uses open loop and
the other arrays track. Each size runs 64 times, including one injected
one-count deadline. The caller stages a candidate, publishes zero on
the miss and checks the next timely output against the uninterrupted
baseline bit for bit. The deliberately shortened threshold triggers
the miss without a processor overrun. Fixed estimates and feedback test
state retention only. The [closed loop](closed_loop.md) separately models
the physical effect of suppression with a plant.
All four injections were detected per profile.
Zero of the other 685 samples per profile missed the synthetic threshold.

### Emulated virtual time in instruction equivalents

SysTick counted 820 for 1,024 straight-line NOPs and one for adjacent
reads on both profiles, consistent with 25 MHz and 32 virtual ns per
instruction. Multiply timer deltas by 1.25. The 24-bit modulo measurement
assumes less than one wrap per region. Includes reads, call and result
handling. Excludes decoding, painting, scanning, reporting and comparison.
Nearest-rank statistics repeated identically. Each stress row excludes
the injected sample. Values are quantized instruction equivalents, not
cycles or measured processor latency.

| Corpus | n | M7 min / median / p99 / max | M4 min / median / p99 / max |
| --- | ---: | --- | --- |
| Short | 51 | 566.25 / 933.75 / 1573.75 / 1573.75 | 1913.75 / 8022.5 / 28271.25 / 28271.25 |
| Acquisition | 301 | 805 / 1925 / 1926.25 / 1926.25 | 10450 / 30698.75 / 31776.25 / 32645 |
| Inbox with caller | 81 | 1302.5 / 2468.75 / 2752.5 / 2752.5 | 4443.75 / 31472.5 / 35525 / 35525 |
| One wheel | 63 | 951.25 / 951.25 / 952.5 / 952.5 | 5257.5 / 5257.5 / 5258.75 / 5258.75 |
| Three | 63 | 1783.75 / 1783.75 / 1785 / 1785 | 23792.5 / 23792.5 / 23792.5 / 23792.5 |
| Four | 63 | 2047.5 / 2047.5 / 2048.75 / 2048.75 | 27411.25 / 27412.5 / 27412.5 / 27412.5 |
| Eight | 63 | 3051.25 / 3052.5 / 3052.5 / 3052.5 | 42000 / 42000 / 42000 / 42000 |
| Injected | 4 | 952.5 / 1783.75 / 3052.5 / 3052.5 | 5257.5 / 23792.5 / 42000 / 42000 |

Worst observed counts were 3,052.5 and 42,000 instruction equivalents.
Software binary64 consumed about 13.8 times the instruction equivalents
for the largest array. The virtual clock scale is arbitrary and cannot
be compared with the 1 ms hardware goal.

Paint unused stack below the current SP with a repeating word before
each region and scan from the low address afterward. Preserve the total
high water before repainting. Maximum incremental tick use was 616 and
1,000 bytes (M7 and M4), within 2 KiB. Including inbox policy the region
peaked at 1,024 and 1,408 bytes. Outer harness frames at measurement
entry reached 4,008 and 4,112 bytes. Total high water including setup,
stress and fault checks was 4,760 and 5,204 bytes. Unwritten reservations
and coincidental matches can evade painting.

## Hardware unresolved

No hardware or offline cycle-approximate M-profile simulator was available.
The 1 ms goal, physical deadline misses, cache and tightly coupled memory
effects, interrupt load, scheduling and worst-case stack and latency remain
open. There is no live command path or flight readiness claim.
