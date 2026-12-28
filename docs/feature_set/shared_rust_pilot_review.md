# Shared attitude controller pilot review

**27 December 2026 · [Proceed within the tested envelope](shared_rust_and_flight.md).**
Keep the shared controller. The ground switch preserved recorded results and
met local performance budgets. Two emulated builds reproduced the host tapes.
The trials support neither a hardware deadline nor reliable recovery from
all feedback losses. [Follow-on decisions](shared_rust_and_flight.md#expansion-after-review)
limit each investigation separately.

## Exit checks

1. **Ground compatibility and physics passed.** Existing consumers passed the
   [workspace migration](../rust.md#migration-evidence-and-rollback) checks.
   Review also passed the affected consumer suite and focused ground tests.
   The 51 fixtures, supported Elixir shapes, history strides and scientific
   encoding needed no migration. The switch [tightened errors](../../packages/orbital_attitude/DYNAMICS.md)
   for malformed references and subnormal active periods (`invalid_input`)
   and overflowing requests (`numerical_range`, even without history).
   A shared bug could survive every replay. Independent allocation, torque,
   impulse, conservation and closed-form motion checks constrain that risk.
2. **Reuse passed within the trial boundary.** Ground propagation still supplies
   plant truth. Only the closed-loop simulator generates measurements in place
   of truth. The target replays those inboxes. It runs no live sensor or plant.
3. **Distribution passed except for individual full-history RSS.** Distinct
   BEAM nodes agreed under repartitioning. Loss and incompatible builds were
   observable. Memory remains inconclusive on all three processes in that
   placement. Neither loopback nor the Linux bridge tested separate machines.
4. **Decision and rollback recorded.** The [ground fallback](#ground-rollback)
   reproduced the scientific workloads. It remains available independently
   of the target. Review closure leaves the open gates below in force.

## Reproduction

Review base `e58d202aa`, M1 Pro, eight cores, 16 GiB, arm64 macOS, OTP 29.0.5,
Elixir 1.20.4, Rust 1.100.0, release NIF. Exact fixture hashes apply to this
profile. Run serially from the repository root with dependencies and
[target prerequisites](../../packages/orbital_attitude/docs/target_trial.md#reproduce)
installed. The command names below key the tables.

```sh
# Ground
ATTITUDE_EXACT=1 tools/test --jobs 1 --only-changed orbital_attitude -- test/control_contract_test.exs test/dynamics_baseline_test.exs test/dynamics_oracle_test.exs test/dynamics_test.exs test/disturbances_test.exs
# Workers
ATTITUDE_EXACT=1 tools/test --jobs 1 --only-changed orbital_bench -- --include integration test/attitude_baseline_test.exs
# Replay and Loop
cargo test --locked --offline
cargo test --release --locked --offline
cargo test --locked --offline --test closed_loop -- --nocapture --test-threads 1
# Target
(cd packages/orbital_attitude/native/control_target && python3 trial.py)
# Local
out=$(mktemp -d)
(
  cd packages/orbital_bench
  export MIX_ENV=test ERL_FLAGS='+S 8:8 +SDcpu 8'
  mix compile
  for w in W1 W2 W3 W4; do
    mix run --no-compile dev/benchmark_attitude.exs local "$w" "$out/$w.json" || exit 1
  done
)
```

Local runs one cold and three warm batches per invocation. Compare the ordered
`index` and `digest` pairs in each report's `runs[].rows`, excluding placement
and timing. W1 is one disturbed tracking day, W2 is 64 phased days, W3 is
1,024 seeded 300 s acquisitions and W4 is eight days with full histories.
See the [original workloads](../../packages/orbital_attitude/docs/dynamics_baseline.md#ground-performance-reference)
and [distributed commands](../../packages/orbital_bench/dev/attitude_trial.md#reproduction)
for timing, chunk and bridge runs. Review reruns check correctness only.

## Evidence matrix

**Measured** means execution or resources on the host, **simulated** refers
to model behavior and **emulated** to QEMU. **Static** covers linked sections,
symbols and call graphs. Pass, fail and inconclusive refer
to declared checks. A warning flags reference variation. Diagnostic targets
and descriptive observations do not veto a gate. Superseded builds are
historical. Skipped means no evidence for that claim. “Archived” identifies
scratch comparisons or records without a committed one-command reproduction.
The final column reports what was repeated during review.

### Correctness and local cost

Use the [frozen comparisons](../../packages/orbital_attitude/docs/dynamics_baseline.md#comparisons).
Require exact ordering, decisions, counts, durations and errors, and identical
same-build scientific bits. Across profiles use each absolute floor plus
10⁻⁹ times the reference magnitude. Compare relative rotations independently
of quaternion sign, with both squared norms within 2 × 10⁻¹² of unity.

| Stage | Configuration | Reproduce | Class | Result | Tolerance or budget | Delta | Limit | Rerun |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Toolchains | Rust 1.91.0 and 1.100.0, empty Cargo homes | [Workspace commands](../rust.md), archived migration runs | Measured pass | Both built and tested locked offline, 1.100.0 passed fmt, Clippy, rustdoc and four Thumb links | Both host versions required | No replay changes | An ignored timing benchmark triggered a 1.91.0 compiler error until its test code copied the input before updating it | 1.100.0 only |
| Ground | Reference host, both builds | Ground | Measured pass | 34 fingerprints and 17 errors | Exact | 0 differences | Recorded inputs only | Both |
| Physics | Axial motion, tetrahedron, gyrostat | [Ground](../../packages/orbital_attitude/docs/dynamics_baseline.md#independent-checks) | Simulated pass | Max residuals 5.56e−17 N m, 1.26e−12 N m s, 9.36e−15 J | Floors 1e−11, 1e−10, 1e−10 respectively | All below floors | Selected motions | Tests |
| Shadow | Original and shared state, W1–W4 | [Archived](../../packages/orbital_attitude/docs/dynamics_baseline.md#ground-adapter) | Simulated pass | 6,615,497 samples | Exact per sample | 0 divergences | Temporary shadow removed | Final digests only |
| Standalone | 15 active histories + acquisition 6 | [Replay](../../packages/orbital_attitude/docs/tick_contract.md#standalone-evidence) | Measured pass | 51 + 301 samples | Torque bits and clips exact, errors within 1e−8 deg or deg/s plus relative term | 0 mismatches outside contract | Passive cases stay on ground | Yes |
| Storage | Host allocation counter | Replay | Measured pass | 5,024 attempts | No allocation or deallocation | 0 calls | Host executable only | Yes |
| Reference | Original harness, three VMs | [Local and peers](../../packages/orbital_attitude/docs/dynamics_baseline.md#candidate-verdict) | Measured warning | W3 local kernel CV 7.8%, several RSS CVs 5.2–8.5% | 5% | Up to +3.5 percentage points | Requires paired reference | No |
| First adapter | Local W3, original plant, `b56ec2c10` | Local at revision | Measured fail, superseded | Kernel median +7.44%, 7/10 within limit | At least 8/10 within +10% | One pair short | Median alone misleading | No |
| Revised adapter | Local W1–W4, `eaccecc38` vs `26772b2d4` | [Local, alternating builds](../../packages/orbital_attitude/docs/dynamics_baseline.md#paired-local-verdict) | Measured pass | All five pairs per workload, unchanged ETF sizes | Paired rule below | Median kernel +3.5%, +3.2%, −1.7%, +3.8% respectively | Includes torque-model selection once per run | Digests only |

Compare warm VM medians in alternating fresh pairs. Allow +10% for kernel
and wall, +25% for cold wall and p99, +10% plus 32 MiB for individual and
simultaneous sampled RSS. Require five of five, or after extension a passing
median and eight of ten. A failing five-pair median fails. Reference variation
above half the fractional margin overrides a pass. The revised local maxima
were +7.14% kernel, +7.01% wall, +15.15% p99, +5.48% cold and +5.35% adjusted
RSS. The [isolated controller](../../packages/orbital_attitude/docs/dynamics_baseline.md#cost-of-the-checked-step)
still cost more. The W3 plant savings do not imply a faster controller.

### Distributed ground

The [harness comparison](../../packages/orbital_bench/dev/attitude_trial.md#host-measurements-and-budgets)
compared `2a738a52b` with the harness from `aedae70ea` using the same NIF, with eight local lanes or four per loopback
peer. The trial releases verified chunks and parallelizes verification. The
old harness retained all results. W3 and W4 used ten alternating pairs at
chunk one. W2 and the chunk sweep were descriptive. Reported p99 includes
dispatch through receipt. RSS samples every 20 ms plus overhead can miss spikes.

| Stage | Configuration | Reproduce | Class | Result | Tolerance or budget | Delta | Limit | Rerun |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Placement | 64 acquisitions, 1–3 peers, 1–4 lanes, chunks 1/8/32 | Workers | Measured pass | Ordered results agree under reverse, seeded and forced completion order | Exact | 0 mismatches | Same host | Yes |
| Failure | Two peers and injected faults | [Workers](../../packages/orbital_bench/dev/attitude_trial.md#accounting-and-compatibility) | Measured pass | Halt lost 0, left 2 undispatched, 1 and 3 returned including scenario error at 1 | Every index accounted for | Explicit rerun matched reference | No automatic retry or merge | Yes |
| Harness | W3 local / peers | [Distributed commands](../../packages/orbital_bench/dev/attitude_trial.md#reproduction) | Measured pass | Warm 67.4 / 118.9 ms, p99 0.84 / 1.33 ms | Paired rule, tail ≤5% | From 89.5 / 140.2 ms | Retention changed | No |
| Harness | W4 local / peers | Same commands | Measured aggregate pass | Warm 358.9 / 431.6 ms, p99 341.75 / 411.71 ms | Paired rule, tail ≤5% | From 656.9 / 753.0 ms, peer placement aggregate 1,773 → 1,287 MiB | Local tail 9/10, worst 5.05% | No |
| Individual RSS | W4 coordinator / peers | Same commands | Measured inconclusive | 706 / 300 / 299 MiB | Reference CV ≤5% | CV 7.31 / 7.56 / 9.34% | All ten within allowance, noise overrides | No |
| Dispatch | W3 peers/local, chunk one | Same commands | Missed diagnostic targets | Wall 1.765×, socket/ETF 1.061× | 1.20× and 1.05× | +0.565× and +0.011× | [Chunk 16](../../packages/orbital_bench/dev/attitude_trial.md#acquisition-chunk-sweep) reached 1.171× and 1.016× with 10.74 ms chunk p99 | No |
| Long runs | W2 / W4 peers/local | Same commands | Missed diagnostic targets | Wall 1.066× / 1.203× | 1.05× | +0.016× / +0.153× | About 354 / 282 MB ETF, wire ratios below 1.001× | No |
| Bridge | Linux arm64 VM, two workers | [Bridge](../../packages/orbital_bench/dev/attitude_trial.md#linux-bridge) | Measured within-build pass | Linux local and bridge agree | Exact within build | 0 differences | Cross-build descriptive only | No |
| Remote | Separate physical hosts and remote CI | Skipped | Not run | Unknown | Require independent runs | Unknown | No network scaling or runner claim | No |

Paired kernel, wall, cold, p99 and aggregate RSS passed in all four W3/W4
placements. Loopback throughput reached 8,614 acquisitions/s and 18.54 full
histories/s. The live refusal used an injected build mismatch. Actual Linux and macOS
manifests also differed offline. Duplicate, late, missing, corrupt and
incompatible replies failed the run. A timeout cannot stop a running dirty
NIF. Reusing a lane can exceed tracked memory and work budgets.

### Measurement policy

The [closed loop](../../packages/orbital_attitude/docs/closed_loop.md#measurement-boundary)
uses one-second ticks, estimates and feedback valid through age two seconds,
current guidance, zero torque on suppression and two consecutive good ticks
to resume. Noise and timing results cover one seed and outage placement.
Score from 120 s. The scorer sees truth, the controller sees selected messages.

| Stage | Configuration | Reproduce | Class | Result | Tolerance or budget | Delta | Limit | Rerun |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Plant | RK4 with true wheel stops | Loop | Simulated pass | Ideal trajectory equals direct truth, max momentum drift 4.90e−12 N m s | Exact ideal, drift ≤1e−10 | 4.9% of drift limit | Diagonal inertia, no external torque | Yes |
| Faults | Invalid, stale, missing and out-of-order deliveries | Loop | Simulated pass | Suppression, discard and recovery match the recorded inbox | Exact causes and modes | 0 mismatches | Scripted history, no queue contention | Yes |
| Delivery | Noisy, zero delay | Loop | Simulated pass | Peak / RMS 0.006435° / 0.002987° | 0.05° / 0.02° | Peak margin 0.043565° | Supplied estimates | Yes |
| Delay | One / two ticks late | Loop | Simulated pass | Noisy deviations 0.004607° / 0.006689° | 0.05° from expected lead | Lead 0.057296° per tick | No absolute pointing pass implied | Yes |
| Outage | 6 s from 180 s | Loop | Simulated pass | Peak 0.048822° | 0.05° | −0.001178° | Return 19 s after resume | Yes |
| Outage | 10 s from 180 s | Loop | Simulated fail, expected | Peak 0.075897° | 0.05° | +0.025897° | Excess rate about 0.00012 rad/s at coast entry, return in 21 s | Yes |
| Stops | Noisy 20°, two ratings | Loop | Simulated pass | Both peaks below 0.00644° | 0.05° | Over 0.043° margin | True stops and excess feedback | Yes |
| Stops | Noisy 65° | Loop | Simulated negative control | 240/301 excess readings, peak 177.92° | Compare with 0.05° | +177.87° | Test checks suppression and physics, no pointing assertion | Yes |
| Recovery follow-up | Nominal 65°, 256 seeds | [Paired study](../../packages/orbital_attitude/docs/capacity_recovery.md) | Simulation only | Baseline 229/256, test adapter 256/256 | ≤0.05° through 600 s from at latest 540 s | 27 gains | Adapter masks a 0.0001 N m s band | Yes |
| Policy cost | Day / 1,024 slews, seven warm pairs | [Host timing](../../packages/orbital_attitude/docs/closed_loop.md#replay-and-reproduction) | Measured pass | Ideal 433.04 / 427.47 ns per sample | +86 ns | +42.03 / +41.42 ns | Test plant only | No |

### Bounded target

[Target](../../packages/orbital_attitude/docs/target_trial.md#emulator-evidence)
uses QEMU 11.2.0 and release Thumb hard-float images. Values below are M7
hardware binary64 / M4 software binary64 profiles in that order. Each supports
up to eight wheels and sixteen curve points per wheel. Ground retains its
own capacity. [Instruction counting](https://www.qemu.org/docs/master/devel/tcg-icount.html)
advances a virtual clock and cannot establish processor cycles.

| Stage | Configuration | Reproduce | Class | Result | Tolerance or budget | Delta | Limit | Rerun |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Host cost | Target hardening, seven alternating pairs | [Archived](../../packages/orbital_attitude/docs/target_trial.md#host-evidence) | Measured below investigation threshold | Untraced acquisition 102.39 → 102.66 ns | Investigate at 2% | Largest increase 0.27 ns | Isolated step only | No |
| Replay | Both profiles | Target | Emulated pass | 352 ground-derived rows + 81 simulated inbox rows | Exact host expected words | 0 differences | Inbox never passed through ground NIF | Yes |
| Link | Both probes and replays | Target | Static pass | Control text 10,954 / 23,114 B, caller model 4,352 B, writable statics 0 | 32 KiB code, 8 KiB data | Code headroom 21,814 / 9,654 B | No allocator or reachable panic in these linked images only | Yes |
| Stack | Direct graph and painting | Target | Static + emulated pass | Tick 616 / 1,000 B | 2 KiB | 1,432 / 1,048 B spare | Whole harness 4,760 / 5,204 B, interrupts excluded | Yes |
| Stress | 100 ms holds, up to eight wheels | Target | Emulated pass | Worst 3,052.5 / 42,000 instruction equivalents | 300,000 | 0/685 nominal misses each | [Distributions](../../packages/orbital_attitude/docs/target_trial.md#emulated-virtual-time-in-instruction-equivalents) exclude decoding | Yes |
| Miss | One-count threshold | Target | Emulated pass | Four forced misses each, zero published | Next timely tick exact | 0 deviations | Fixed feedback, no physical overrun | Yes |
| Hardware | Physical processor | Skipped | Not run | Latency and misses unknown | 1 ms | Unknown | No real-time claim | No |

## Numerical identity

**Keep build segregation.** The [ground intervention](../../packages/orbital_attitude/docs/target_trial.md#why-the-two-ground-builds-differed)
found 125 differing W3 hashes among 1,024 arm64 Linux and macOS results.
Substituting scenario sine and cosine values aligned all inputs and left 47
output differences. Also substituting diagnostic atan2 left one, substituting
adaptive powf instead left 46, and substituting both left zero. This archived
intervention explains this corpus only. The bridge command reproduces the
comparison without the scratch substitutions.

| Observable | Largest absolute difference with native inputs | Frozen comparison |
| --- | --- | --- |
| Final quaternion component | 3.39e−15 | Score relative rotation ≤1e−10 rad and squared norms within 2e−12, no component gate |
| Final rate | 8.85e−15 deg/s | Body rate floor 1e−10 rad/s (about 5.73e−9 deg/s) |
| Final momentum | 1.32e−15 N m s | Floor 1e−10 N m s |
| Peak angle | 4.27e−14° | Floor 1e−8° |
| RMS angle | 1.85e−13° | Floor 1e−8° |

These maxima do not establish trajectory or decision equivalence. Rust leaves
[atan2](https://doc.rust-lang.org/std/primitive.f64.html#method.atan2) and
[powf](https://doc.rust-lang.org/std/primitive.f64.html#method.powf) precision
unspecified. Pinning Rust math alone leaves BEAM scenario and guidance math
platform-dependent. End-to-end pinning would change results and require
adaptive-grid validation, fixture and artifact review, checkpoint compatibility
checks and fresh performance measurements. No compute penalty was measured.
The [controller rule](shared_rust_and_flight.md#numerical-identity) applies to
identically prepared inputs under the declared floating-point profile.

## Ground rollback

For a ground contract or budget regression, prepare a separate checkout with
`git worktree add --detach ../attitude-fallback 26772b2d4`. Install its locked
dependencies and run Ground and Local there. Compare with the frozen fixtures
and saved reference reports. Stop dispatch, drain or stop the old workers and
cold-deploy one matching fallback build to every node. Recheck worker and
study fingerprints. Never mix peers or resume across the switch. Rerun affected
work from inputs. Account for the old error behavior described above.

This fallback predates 23 commits at the review base. It removes the trial
harness’s failure accounting, root workspace layout, CI changes and target
hardening. Production study distribution was unchanged. Use this fallback only
while the deployment requires no later changes. Any subsequent change to the
attitude NIF or its consumers requires fresh replay before treating the
fallback as tested.

Review repeated the checkout and replay, without a live deployment. Ground
passed 17 tests there and 20 on the review base. All 51 files were unchanged
since `daa5a5ee`. Both builds matched the archived ordered scientific digests
in all four batches per workload (4,388 scenario results per build). Workers
passed all six tests on the review base. Both emulator reports matched the
archived trial output. The development dynamics library and four release
probe/replay images reproduced their prior hashes at matching paths. This
exercises a full ground fallback. The separate [workspace rollback](../rust.md#migration-evidence-and-rollback)
remains untested.

## Open gates and hazards

- **Distribution.** Repeat W4 with stable reference variation under the same
  sampling rule before relying on individual process budgets. Measure throughput,
  transfer, tails and RSS over physical links before claiming cross-host scale.
  Require [process isolation](../../packages/orbital_bench/dev/attitude_trial.md#isolation-decision)
  for strict cancellation, crash containment or untrusted work. Remote CI
  provisioning and cache behavior still need a hosted run.
- **Recovery.** Reusing an aging estimate against moving guidance adds rate
  before suppression. Outward noise at true wheel capacity can repeatedly
  prevent two good ticks. Test prediction and recovery separately across
  seeds, outages and initial conditions before broadening the policy.
- **Hardware and real time.** Measure cycles, latency distributions, worst
  observed latency, jitter and misses on representative hardware with deployed
  caches, tightly coupled memory, scheduling and interrupt load. Establish
  stack bounds including preemption with an independent general verifier.
  Provide a [worst-case execution time argument](https://www.es.mdh.se/pdf_publications/1258.pdf)
  for the deployed configuration. Exercise physical deadline loss, inhibition
  and recovery with the plant in the loop.
- **Operations.** Require a separate mission decision covering device interfaces,
  independent fault protection, restart and retained state, command authority,
  verification and qualification. No live commands or mission integration
  are authorized.
