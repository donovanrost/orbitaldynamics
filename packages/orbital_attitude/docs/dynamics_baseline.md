# Attitude tracking baseline

The [pilot review](../../../docs/feature_set/shared_rust_pilot_review.md) applies these budgets and repeats the ground rollback.

Use this reference before changing the controller or its adapter. It covers the public
[ground propagation path](../DYNAMICS.md) through the dirty-CPU NIF. No target timing,
fault recovery or flight suitability follows from a loopback run.

## Reproduce the traces

The [corpus](../test/fixtures/dynamics_baseline/) contains 51 JSON files (245,103 bytes).
[Case definitions](../test/support/dynamics_corpus.ex) prepare the model, including wheel
axes and allocation rows. The [shared generator](../test/support/baseline/scenarios.ex)
defines the 7,000 km circular source and 16 independent 300 s acquisitions with diagnostics
off. For index i, start at 7301927 + i, iterate x = 48271 x mod 2147483647 ten times
and map to (−1,1). The first three values set the target rotation vector (120° scale),
the next three set spatial rate (1°/s), and four set wheel momentum (0.1 N m s).
The generated parameters, final states, summaries and fingerprints are committed.

From the repository root, after fetching package dependencies, run

```sh
tools/test --jobs 1 --only-changed orbital_attitude -- test/dynamics_baseline_test.exs test/dynamics_oracle_test.exs test/dynamics_test.exs test/disturbances_test.exs
tools/test --jobs 1 --only-changed orbital_bench -- --include integration test/attitude_baseline_test.exs
```

Use `ATTITUDE_EXACT=1` for comparison to the recorded binary fingerprints on the pinned
build. Set `ATTITUDE_RESIDUALS=1` to print analytic maxima in the attitude test log.
To regenerate intentionally at the reference revision, run
`(cd packages/orbital_attitude && MIX_ENV=test mix run -e 'Orbital.Attitude.Baseline.Corpus.write()')`.
Review the diff before replacing a reference. Preserve the seed, index and first differing row.

### Replay contract

Epochs are UTC seconds from J2000 in Earth inertial J2000 axes. Short successes use
1 s output and control grids, default solver settings and diagnostics on. The scalar-first
active Hamilton quaternion rotates body to inertial. Profile rates are spatial degrees/s.
Guidance records the actual packed reference in spatial rad/s and rad/s². Tracking defaults
to 0.2 rad/s natural frequency and unit damping. Unspecified initial wheel momenta are zero.

Use the row's body rate, quaternion and wheel momenta in declared order. Momentum has
already advanced and been clamped for the previous hold. Compute stored momentum as
A h. Compute elapsed time and hold length from consecutive relative grid offsets,
including the exact duration at the end. Elapsed starts at zero. The terminal row has
zero hold, recomputes tracking errors and retains the preceding command, request,
applied torque and reaction without incrementing clip counters. Passive rows have no
controller calls. The half-turn tie selects the first nonzero component positive.
Both reference signs and an initial sign flip are recorded. Near ties use π ± 10⁻⁶ rad.
Rating, envelope, momentum and sampled gain cases straddle their limits. Gain equality
raises. The tiny final hold clips momentum over approximately one microsecond.

Failures distinguish exceptions (module and message), returned error atoms and provider
unknowns. Examples include invalid wheel inputs, orbit rows, solar geometry, a leap
second, ambiguous attitude spacing, exhausted steps, underflow and the history byte guard
before allocation. Allocation failure and numerical overflow are unsafe or nonportable
to provoke. Internal invalid-grid and raw NIF input guards are outside the public contract.
BEAM floats cannot directly supply NaN or infinity. Standalone validation needs separate tests.

### Comparisons

Require exact indexes, shapes, order, epochs, error outcomes, sample counts, half-turn
branch, clip decisions, counts and clipped durations. Same-build repetitions and placements
must match bitwise, including integrator counts. SHA-256 covers deterministic external term
encoding of the result with timings removed. Scientific output excludes placement and
attempt metadata. Across math profiles, treat adaptive step counts and hashes as information.

For controller-only replay require bitwise command, requested and applied wheel torque
and reaction given identical inputs (including prepared allocation), operation order,
binary64 round-to-nearest-even, gradual underflow and no fast math or contraction.
The torque computation uses basic arithmetic. See [Rust floating point](https://doc.rust-lang.org/std/primitive.f64.html)
and [LLVM contraction flags](https://llvm.org/docs/LangRef.html#fast-math-flags).
Establish these conditions on each new target or document differences and use the
continuous bounds below with all discrete decisions exact. Angle and rate diagnostics
use atan2 and square root. No cross-host bitwise plant agreement is assumed.

For each continuous component require |actual − reference| ≤ floor + 10⁻⁹ |reference|.
For rotations check both squared norms within 2 × 10⁻¹² of unity and require
2 atan2(‖vector(d)‖, |scalar(d)|) ≤ 10⁻¹⁰ rad for relative quaternion d. This handles
opposite output signs and small angles. Preserve input signs in the tie tests.

| Observable | Absolute floor |
| --- | ---: |
| Body and reference rates, reference acceleration | 10⁻¹⁰ rad/s or rad/s² |
| Spatial profile rate, tracking angle and rate error, including summary | 10⁻⁸ deg/s or deg |
| Body and wheel torques, including disturbance and peak | 10⁻¹¹ N m |
| Momentum, margins, residual and impulse | 10⁻¹⁰ N m s |
| Locked energy | 10⁻¹⁰ J |
| Wheel speed | 10⁻⁷ rad/s |
| Norm defect | 10⁻¹² |
| Other continuous durations | 10⁻¹² s |

### Independent checks

The [analytic tests](../test/dynamics_oracle_test.exs) recompute reaction as −A u and
allocation as −A⁺τ, with identity for orthogonal axes and A⁺ = ¾ Aᵀ for the unit
tetrahedron. The limiter checks rated magnitude, speed envelope at demand-limited reach
and remaining capacity over the entire hold. For example, starting at 0.14 N m s,
0.03 N m for one second reaches 170 rad/s before curve limiting, giving 0.026 N m.
Reconstruct inertial momentum R(q)(Jω + A h), the axial bias impulse and constant-h
torque-free energy ½ωᵀJω. Existing coning, triaxial and libration tests remain independent anchors.

For principal-axis spin-up and tracking, use the known open-loop request or
τ = J[2ωn² sin((target − θ)/2) − 2ζωn ω] with the positive half-turn tie.
Apply the wheel limits to −τ. With applied rotor torque u, advance
θ by ω dt − u dt²/(2J), ω by −u dt/J and h by u dt. This checks both saturated and
unsaturated tracking without a numerical integrator. Measured maximum absolute residuals
were 5.56 × 10⁻¹⁷ N m, 1.26 × 10⁻¹² N m s, 9.36 × 10⁻¹⁵ J,
2.48 × 10⁻¹⁵ rad and 3.47 × 10⁻¹⁸ rad/s (rounded up).

Clip causes per tick are inferred and checked against aggregate counts and durations.
The portable step exposes flags, sign choice, error vector,
reach speed, envelope bound and diagnostic increments. A solver trace would be needed
for in-hold stored momentum, step sizes, accept/reject sequence and per-step defect.

### Isolated controller cost

The historical release comparison at `26772b2d4` alternated the
original ground update and tick with portable preparation and evaluation.
Both advance momentum and accumulate diagnostics against recorded states.
After one warm pair, each of seven pairs processes about 500,000 samples per
implementation including terminal observations. Setup, parsing, plant
integration, packing and the NIF boundary are excluded. At that revision run
`cargo test --release --locked --offline controller_cost -- --ignored --nocapture`
from `native/dynamics`. Median ns/sample with
minimum and maximum on an Apple M1 Pro, Rust 1.93.1, aarch64-apple-darwin,
thin LTO and one codegen unit follow. Trace applies only to the portable step.

| Input | Trace | Original | Portable |
| --- | --- | --- | --- |
| Three-wheel half turn | off | 41.35 (41.12–41.53) | 58.58 (58.50–59.02) |
| Three-wheel half turn | on | 41.37 (41.22–41.84) | 60.10 (59.81–60.41) |
| Four-wheel acquisition | off | 87.13 (85.37–90.31) | 103.98 (103.71–104.50) |
| Four-wheel acquisition | on | 86.76 (86.41–87.44) | 107.52 (107.35–108.31) |
| One-wheel reversal | off | 16.25 (16.14–16.39) | 32.35 (32.18–32.71) |
| One-wheel reversal | on | 16.26 (16.14–16.55) | 32.84 (32.77–33.43) |

Median overhead without trace was 16.1–17.3 ns, about 1.8–1.9% of a
900 ns ground kernel sample if the difference carries over. With trace the
largest difference was 20.76 ns (2.3%). The ground verdict requires the
end-to-end measurements below.

Two temporary builds isolated costs on the same host. Relative to a fresh
portable control run, bypassing preparation checks reduced untraced medians
by 4.78, 3.98 and 1.96 ns for the half turn, acquisition and reversal.
Writing directly into held buffers instead reduced those medians by 2.40,
7.35 and 1.32 ns. With trace the direct-write reductions were 4.47, 8.78
and 1.68 ns. These effects include compiler changes and need not add.
Neither variant meets the input rejection and atomicity contract. Inlining
preparation alone reduced all three untraced medians compared to the
original portable build. Also inlining evaluation raised the acquisition
median from 103.98 to 120.14 ns, so only preparation has the hint.

## Distributed trial

The [distributed harness and evidence](../../orbital_bench/dev/attitude_trial.md)
cover ordered results, injected failures, explicit reruns, resource limits and
same-host bridge measurements. The following ground reference describes the
original harness before parallel verification.

## Ground performance reference

The numerical source revision was 3e68c29b26d80658c85986c51905c548d6323214,
the measured harness 50670eb08a63e7ea83e276732d2bec8ceb7bb848 and the corpus
01592cb6804ea31faf299c42e839e4afd6bb34f0. The controller and plant are identical
in these revisions. The host was an M1 Pro, eight physical and logical cores,
16 GiB RAM, macOS 26.6.2 arm64. OTP 29.0.5, Elixir 1.20.4, rustc 1.100.0
(0ef1bc386) and cargo 1.100.0 (3acc79c0c) were used. Rust versions are observations,
not target pins. Release NIF builds used thin LTO and one codegen unit.

| SHA-256 | Value |
| --- | --- |
| Dynamics Cargo.lock | `755211134dcb3cbd8ca54729edd66c8fa88f7117ef33d1b9125aa00ddb06b0f7` |
| Attitude test dynamics.so | `2cb88b0cb0deb6f02b99fdd35da8eeadb56729f0b2f06c27ecbb6735165d66fe` |
| Benchmark dynamics.so | `7f1baf19d6e2f0a0dc3770f94de54fcf43bedf266ce53eecc71cfa04c057b666` |

The SHA identifies one built artifact. Mach-O inspection with `otool -l` showed different
absolute build paths in LC_ID_DYLIB and different LC_UUID values. Rebuilding the same
source need not reproduce the hash. The harness conservatively requires one shared
artifact across workers. All 34 scientific fingerprints (including the 16 acquisitions) and
17 failure outcomes matched between the two builds on this host. Prefix the benchmark integration test command with `ATTITUDE_EXACT=1`
to check the local benchmark against the committed acquisition fingerprints.

Run each measurement serially from the benchmark package. Use a fresh output directory.

```sh
cd packages/orbital_bench
export MIX_ENV=test ERL_FLAGS='+S 8:8 +SDcpu 8'
mix compile
out=$(mktemp -d)
for r in 1 2 3; do
  for w in W1 W2 W3 W4; do
    for mode in local peers; do
      if [ "$mode" = peers ] && [ "$w" = W1 ]; then continue; fi
      mix run --no-compile dev/benchmark_attitude.exs "$mode" "$w" "$out/$w-$mode-$r.json" || exit 1
    done
  done
done
elixir dev/summarize_attitude.exs "$out"/*.json
```

W1 is one disturbed nadir day with diagnostics off. W2 uses 64 such days at uniformly
spaced orbital phases. W3 uses 1,024 seeded 300 s acquisitions. W4 returns full
diagnostics for eight disturbed days. All day runs use the [moving reference model](../bench/dynamics.exs)
and 86,400 one-second holds. Each worker builds its inputs from the work item.
The original harness checked revision,
generator and NIF identity up front and used supervised tasks, eight fixed lanes locally
or four per loopback peer. The coordinator has eight normal and eight dirty CPU
schedulers. The peer arguments request four of each. The distributed trial
records the actual counts with inherited runtime flags. Each active job makes one coarse dirty call.
One job per lane can be in flight. Full results are retained until ordered verification.
There are no retries. A failed task, mismatched index, missing result or bad digest
invalidates the batch. The distributed trial adds worker loss and incompatible-build injection.

Before every batch, collect garbage in every process on the coordinator and workers
outside the timer, then sample RSS. This releases unreachable binaries from earlier
batches. The RSS gate uses the sampled peak of each batch. The last column gives the
median of the three VM high-water marks over all four batches for context.

Each fresh VM runs the first batch cold after application and pool startup, followed by
three warm batches. Report the median of three VM warm medians and their range.
Cold wall is the median of the three first batches. Latency spans dispatch through receipt,
excluding time waiting for a lane. p99 is nearest rank (maximum for fewer than 100 jobs).
Every ordered scientific digest matched across all 84 batches within its workload.
Both peers returned equal shares of each distributed batch.

| Workload | Cold wall ms (range) | Warm wall ms (range) | Scenarios/s | p99 ms | Peak RSS MiB, coordinator / peers | Simultaneous MiB | VM high-water MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| W1 local | 205 (204–210) | 202 (199–204) | 4.95 | 199 | 199 | 199 | 200 |
| W2 local | 2672 (2670–2683) | 2659 (2612–2703) | 24.07 | 323 | 651 | 651 | 660 |
| W2 peers | 2805 (2792–2852) | 2786 (2784–2808) | 22.97 | 344 | 575 / 213 / 214 | 957 | 981 |
| W3 local | 105 (102–106) | 90.81 (87.37–91.81) | 11276 | 0.86 | 230 | 230 | 236 |
| W3 peers | 180 (172–180) | 140 (140–142) | 7313 | 1.36 | 213 / 96 / 95 | 401 | 405 |
| W4 local | 690 (682–692) | 677 (673–685) | 11.81 | 374 | 952 | 952 | 962 |
| W4 peers | 824 (819–828) | 751 (732–780) | 10.65 | 436 | 700 / 534 / 520 | 1690 | 1751 |

Warm stage totals below are milliseconds summed across jobs, except aggregation, which is
coordinator wall time for ordering and digest verification. Concurrent times overlap.
Tape and guidance include source evaluation and packing. Kernel includes scheduling,
Rustler conversion and integration. Assembly constructs the public result. Residual is
dispatch round trip less worker elapsed time (including scenario construction and hashing).
It includes scheduling and transfer and cannot isolate pure network time. External term
format (ETF) sizes cover work items and indexed scientific results with digests, excluding
timing, placement and distribution framing. Local sizes describe equivalent payloads.

| Workload | Tape | Guidance | Kernel | Assembly | Residual | Aggregation | Input / result bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| W1 local | 3.05 | 111 | 79.01 | 0.038 | 0.05 | 3.86 | 17 / 5531323 |
| W2 local | 304 | 11527 | 5924 | 4.44 | 8.09 | 246 | 1088 / 354004672 |
| W2 peers | 249 | 12239 | 5968 | 5.76 | 299 | 249 | 1088 / 354004672 |
| W3 local | 0 | 130 | 265 | 0.802 | 75.04 | 21.3 | 24832 / 21429532 |
| W3 peers | 0.004 | 183 | 266 | 1.25 | 382 | 23.22 | 24832 / 21429532 |
| W4 local | 36.84 | 1381 | 981 | 2.68 | 1.51 | 301 | 168 / 282026136 |
| W4 peers | 32.08 | 1451 | 999 | 1.78 | 412 | 319 | 168 / 282026136 |

Guidance took about twice the summed NIF time on W2. W3 paid a larger fraction of wall
time for distribution. W4 spent 301–319 ms verifying the returned data on the coordinator.
These loopback results do not predict a cross-host speedup. RSS comes from one ps call
over all BEAM PIDs before each batch and then after each 20 ms wait plus sampling overhead.
Shared pages count repeatedly and short spikes can be missed, especially on W3.

## Candidate verdict

Remeasure the reference and candidate on the same host with matching workload, build
profile and concurrency. Alternate their order in fresh VM pairs. Compare warm medians
within each pair and first calls separately. Apply each gate by workload and placement.

* Kernel µs/scenario and wall time/scenario must each be ≤ 1.10 times baseline.
* p99 and cold batch wall must each be ≤ 1.25 times baseline.
* Per-process and simultaneous peak RSS must each be ≤ 1.10 times baseline plus 32 MiB.
* Require identical ETF sizes or an explanation of each change.

At five pairs pass a metric if every pair is within budget. Fail if the median ratio
exceeds budget. Otherwise extend to ten pairs and require both a passing median and at
least eight passing pairs. For RSS subtract the allowance from candidate bytes before
forming the ratio. A noisy reference overrides the verdict. Leave the gate open if the
sample standard deviation of repeat VM medians divided by their mean exceeds half the
fractional margin (5% for kernel, wall and RSS, 12.5% for latency and cold wall).
In this sample the W3 local kernel (7.8%) exceeded that rule. So did local RSS for
W1 and W3 (both 5.2%), the W3 peer topology coordinator (5.3%) and all three
individual processes on W4 with peers (8.4%, 7.1%, 8.5%). Recheck these on the
paired host. These measurements establish a baseline only.

## Ground adapter

The [host extraction measurements](../../../docs/rust.md#host-attitude-simulation)
compare the current [binary adapter](../native/dynamics/src/lib.rs) with the
previous integrated NIF. The controller switch below predates that extraction.

The [host simulator](../../../crates/orbital_attitude_simulation/src/control.rs) and standalone replay now call
the same checked controller. The simulator keeps the time grid, wheel momentum,
plant integration and summary. A terminal observation refreshes the errors
without publishing another command. Passive runs retain the initial stored
momentum without evaluating a command.

All 51 fixtures matched on the reference host, including 34 scientific
fingerprints and 17 failure outcomes. Standalone replay checked the 352
recorded active samples described in the [sample contract](tick_contract.md#standalone-evidence).
During the switch an independent copy of the previous controller advanced
its own wheel state on the same plant samples. The fixture replay and one
local batch of each workload agreed bitwise on momentum, requests, applied
torques, command, reaction, errors, clip counts and durations, peaks and
margins. The four batches covered 6,615,497 samples including terminal rows.
The comparison code was removed after replay.

To roll back, build the pre-switch revision `26772b2d4` in a separate worktree
and run the fixture command above with `ATTITUDE_EXACT=1`. This passed with
the same fixtures on both builds. No result schema, history stride, artifact
encoding or fixture migration was needed. The [new error handling](../DYNAMICS.md)
does change outcomes for overflowing requests, malformed references and
subnormal active periods. Matching fixture digests only cover the recorded cases.

The benchmark checks revision, dynamics library digest and scenario module
identity before dispatch. Deploy matching builds to all peers. The study
[implementation fingerprint](../../orbital_studies/lib/orbital/studies/checkpoint/implementation.ex)
includes native library hashes in the application dependency closure rooted
at the propagator owner and orbital_astro. A changed dynamics library invalidates
that pin when orbital_attitude is in the closure. Retain the usual resume
checks and rerun affected work on a mismatch.

### Cost of the checked step

On the same M1 Pro with Rust 1.100.0, a temporary release harness timed the
adapter including momentum advance and diagnostics against the original
controller using the alternating protocol above, with trace disabled.
Median ns/sample and range across seven pairs were as follows.

| Input | Original | Adapter | Median difference |
| --- | --- | --- | ---: |
| Half turn | 41.15 (40.84–41.33) | 55.96 (55.74–56.21) | 14.81 |
| Acquisition | 76.54 (76.37–76.65) | 100.03 (99.63–100.13) | 23.49 |
| Reversal | 14.50 (14.30–14.63) | 31.73 (31.63–31.99) | 17.23 |

Zipping feedback and publication slices reduced bounds-check failure sites
in the compiled evaluator from seven to three. Summing stored momentum while
validating feedback removed a wheel traversal. Forcing evaluation inline
raised acquisition time to 126.83 ns. A temporary untraced compact buffer
swap reduced acquisition time from 101.39 to 94.78 ns before the traversal
change. Only acquisition had disjoint ranges over five alternating pairs.
That evidence did not justify changing caller storage or the publication
contract. These experiments overlap and do not isolate individual costs.
The differences above include input checks, finite arithmetic checks,
staging and diagnostic accounting. Their precise breakdown remains unresolved.

### Paired local verdict

The first adapter build retained the original plant. Its W3
kernel median ratio was 1.0744, but only seven of ten pairs met 1.10.
In the three misses, reference and candidate warm kernel times were
263/297, 259/291 and 247/284 µs per scenario. The shift affected the
middle of the latency distribution as well as the tail. W1 had one cold
outlier (498 vs 205 ms). Worker time outside the timed propagation stages
accounted for 268 vs 19 ms, and nine of ten cold pairs passed. W1 and W4
reference RSS variation fell below 5% after extending to ten pairs.

W3 has no external torque. The simulator now selects the torque model once
per run. With no environment or bias, a stage needs neither a normalized
rotation for external torques nor a rotation of zero impulse rate. Wheel
reaction, quaternion derivatives, accepted-step projection and history
sampling are unchanged. Runs with bias or environmental forces keep their
stage rotations.

The revised build passed **all five fresh pairs per workload**
against `26772b2d4` on the reference host and toolchain above. Ratios below
are medians of paired ratios. RSS shows the warm sampled peak in MiB before
the allowance. Local coordinator and aggregate RSS coincide.

| Workload | Kernel µs/scenario, old → new | Kernel ratio | Wall ratio | p99 ratio | Cold ratio | RSS, old → new |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| W1 | 79,860 → 82,673 | 1.035 | 1.024 | 1.028 | 1.016 | 199 → 200 |
| W2 | 93,946 → 96,446 | 1.032 | 1.013 | 1.019 | 1.012 | 655 → 655 |
| W3 | 268.04 → 266.92 | 0.983 | 0.994 | 1.094 | 1.001 | 227 → 222 |
| W4 | 122,441 → 126,559 | 1.038 | 1.011 | 0.999 | 1.005 | 918 → 926 |

The largest individual ratios were 1.0714 for kernel, 1.0701 for wall,
1.1515 for p99, 1.0548 for cold wall and 1.0535 for adjusted RSS. Maximum
reference variation was 4.38% for kernel, wall and RSS combined and 6.43%
for p99 and cold wall combined. Ordered scientific digests and input and
result ETF sizes matched in all 160 batches. Both loopback workers reproduced
the local acquisition fingerprints. The unchanged payloads did not require
a repeat of paired peer timing.

### Separating controller and plant cost

A single-lane cross-check combined each controller with each plant in
temporary release builds. Five fresh VMs per combination ran in alternating
order. Each VM warmed up on a disturbed day and the 16 recorded acquisitions,
then timed five rounds of that day and 15 repetitions of the acquisition set.
The table gives medians of VM medians for the kernel stage per scenario.
All 17 warmup fingerprints matched in each VM.

| Controller | Plant | Acquisition µs | Disturbed day ms |
| --- | --- | ---: | ---: |
| Original | Original | 141.93 | 79.692 |
| Shared | Original | 147.03 | 82.114 |
| Original | Revised | 114.94 | 80.063 |
| Shared | Revised | 126.23 | 82.391 |

The measured controller difference depends on the plant build. It was
5.10 µs per acquisition with the original plant (16.9 ns/sample) and
11.29 µs with the revised plant (37.5 ns/sample). The plant change saved
26.99 µs with the original controller and 20.80 µs with the shared one.
The 6.19 µs interaction remains unexplained. These are whole-kernel
differences, including generated code around the controller.

Both revised propagation variants call one compiled `Control::sample` with
preparation inlined and evaluation out of line. The original-plant adapter
had the same instruction sequence in that method apart from relocation
offsets. Five alternating single-lane trials gave acquisition medians
of 126.76 µs (125.71–133.80) by default, 126.05 µs (125.20–130.93) with
inlining of the adapter forbidden and 127.69 µs (126.67–132.88) with it
forced. Forcing it moved preparation out of line. The ranges overlapped,
so the adapter keeps the compiler default.

On a disturbed day the controller difference was 2.33 ms
(26.9 ns/sample), consistent with a per-tick cost even without concurrent
workers. The W2 median paired increase corresponds to about 35 ns/sample
including scheduling. Configuration and curve views are built only once
per 86,401 samples. The release binary retains calls to the adapter and
evaluator. Timing alone cannot separate call overhead, memory traffic,
scheduling and compiler effects.

Repeating the historical acquisition harness on Rust 1.100.0 gave
88.02 vs 105.87 ns/sample untraced. The larger gap in the adapter harness
came from a faster original side (76.54 ns) despite a lower checked cost
(100.03 ns). The two harnesses differ in state layout and generated code.
Use the paired ground results for the deployment decision.
