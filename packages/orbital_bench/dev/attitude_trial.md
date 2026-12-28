# Distributed attitude trial

The [pilot review](../../../docs/feature_set/shared_rust_pilot_review.md) retains build segregation and leaves individual W4 loopback RSS inconclusive.

This development harness runs independent, complete propagations. The ground API,
controller, study scheduler and checkpoint rules are unchanged. Use one immutable
installation per run. Keep the same-build [scientific comparison and paired budgets](../../orbital_attitude/docs/dynamics_baseline.md#comparisons).

## Reproduction

From a clean checkout with dependencies fetched, run the following from the root.
Exact fixture hashes refer to the recorded macOS profile. Omit the environment
variable for other profiles. The two integration tests start real loopback nodes
and fail on setup errors.

```sh
ATTITUDE_EXACT=1 tools/test --jobs 1 --only-changed orbital_bench -- --include integration test/attitude_baseline_test.exs
out=$(mktemp -d)
(
  cd packages/orbital_bench
  export MIX_ENV=test ERL_FLAGS='+S 8:8 +SDcpu 8'
  mix compile
  for w in W2 W3 W4; do
    for mode in local peers; do
      mix run --no-compile dev/benchmark_attitude.exs "$mode" "$w" "$out/$w-$mode.json" || exit 1
    done
  done
  elixir dev/summarize_attitude.exs "$out"/*.json
)
packages/orbital_bench/dev/attitude_bridge "$out/linux" "$out/W3-local.json"
```

For the acquisition sweep prefix the benchmark command with
`ATTITUDE_CHUNK=2`, then repeat with 4, 8, 16 and 32 in separate directories.
Use one fresh VM per invocation. Compare against the original harness at
`aedae70ea` with chunk one and alternate reference first and candidate first.
The bridge script archives HEAD, builds once for native Linux arm64 with the
[pinned toolchain](../../../tools/cross_platform/Dockerfile), then mounts the build
read-only in three containers. It uses an internal network and shares their PID
namespace to sample RSS. Set `ATTITUDE_IMAGE` to select a prepared toolchain image.
No host distribution ports are required. The optional second argument runs
[the manifest comparison](compare_attitude_builds.exs) on the two real local
reports from the same revision. To repeat just this comparison from the
benchmark package, run

```sh
MIX_ENV=test mix run --no-compile dev/compare_attitude_builds.exs "$out/W3-local.json" "$out/linux/W3-local.json"
```

The live integration refusal uses a probe with an injected identity. The script
uses the same implementation difference function on the actual manifests.

## Accounting and compatibility

[The coordinator](support/attitude_trial.ex) assigns chunks round-robin to fixed
lanes. Each lane has one supervised task outstanding and verifies the full reply
before advancing. Workers construct cases from the original kind, count, seed and
index. The original count fixes the nadir phase even on a subset rerun.
The [adapter](support/attitude_baseline.ex) checks the studies implementation
fingerprint, including runtime, application code and native libraries, plus the
revision, scenario generator, adapter and coordinator module checksums. A refused
run names the peer and first difference and fails every requested index.
This assumes trusted, immutable workers. Restart after changing code or libraries.

Every reply binds its run nonce, dispatch reference, supervisor PID and worker
build. The lane reconstructs the recipe stamp with index, outcome and scientific
digest, then checks the actual bytes. SHA-256 covers the complete deterministic
external term with timings removed. Placement, attempts and elapsed times stay
outside the scientific comparison. A valid scenario error has its own status and
digest. Missing, unexpected, duplicate, corrupt, incompatible and expired results
fail the run. The task monitor closes the reply stream using
[signal ordering](https://www.erlang.org/doc/system/ref_man_processes.html#signals).
No shutdown reply reverses a timeout. The deadline covers dispatch through
receipt and sealing. It cannot preempt a blocked distribution call or native code.
After timeout the lane can start another chunk while the abandoned dirty call
still runs. The lane and payload caps then bound tracked work only. Native work
and memory on that node can exceed those budgets.

The [tests](../test/attitude_baseline_test.exs) compare 64 acquisitions locally
and on one, two and three peers with one to four lanes, chunks of 1, 8 and 32,
ascending, reverse and seeded order. Each executing peer contributes positive
kernel time. A probe forces completion inversion and advances the receipt clock
past expiry. It also injects a live handshake mismatch, bad build and input stamps,
corruption, missing and alien rows, repeated rows, duplicate sends and task exit.
A real peer halt after the first task starts loses index 0 in flight and leaves
index 2 undispatched. The surviving peer completes 1 and 3, including the valid
scenario error at 1. Explicit reruns use the failed indexes, original build and
recipe, a fresh nonce and a source reference. They match the independent reference
subset. No transparent retry, reassignment, result merge or checkpoint occurs.

## Measurement

The coordinator has eight normal and eight dirty CPU schedulers. Both the original
and trial loopback workers reported eight normal and four dirty CPU schedulers
with the exported flags, despite the explicit four-normal request to the peer.
Linux bridge workers reported four of each. Eight lanes execute locally or four on each peer. Each lane calls
the dirty NIF once per scenario, with no internal Rust thread pool. At most
lanes × chunk results per worker are logically in flight. Multiply by the largest
encoded result on that worker to bound payload bytes. Only metadata remains
after verification. Allocator retention, temporary copies and protocol framing
are additional memory costs.

Use one cold and three warm batches per VM. Summarize warm batches by their
median, then take the median across VMs. Latency spans dispatch through receipt,
excluding queueing, and is shared by all scenarios in a chunk. Tail runs from
the last receipt before verification until the report is assembled. Sample RSS
before the batch after GC and every 20 ms plus sampling cost with one host
`ps` call or a sweep of Linux `/proc` entries. Aggregate peak is the largest
sampled sum. Shared pages count repeatedly and short spikes can be missed.
Distribution bytes sum coordinator TCP socket send and receive octet deltas
around the batch, including handshake checks, control messages and metadata.
The denominator counts work-item ETF and scientific ETF. The earlier harness
counted a smaller job and a result envelope including index and digest.

The old harness flattened packed histories on each side and verified serially
after collection. On one full-history result, alternating six sets of three
encodes and hashes gave about 34 ms per contiguous copy and hash versus 15 ms
with incremental SHA-256 over deterministic ETF segments. Digests matched.
Receiving lanes now verify in parallel. No profiles or histories were truncated.

## Host measurements and budgets

The host was an eight-core M1 Pro with 16 GiB, macOS arm64, OTP 29.0.5,
Elixir 1.20.4 and Rust 1.100.0. The measured harness was `2a738a52b`.
Both sides used the same release NIF. The reference held all full results
until ordered verification. The trial releases each verified chunk. W4 local
peak RSS fell from 913 to 545 MiB. The memory, cold and warm wall measurements
include both that retention change and the encoding and verification changes.
A consumer retaining all W4 histories and profiles still needs roughly 282 MB
of payload storage on the coordinator. The reference module was compiled
under a distinct name on the same code path to share that artifact.
The benchmark workers did 32 days, 512 acquisitions or four histories
apiece. All ordered same-build fingerprints matched across placements,
repetitions and both harnesses. W2 is one descriptive set per placement.

The [paired rule](../../orbital_attitude/docs/dynamics_baseline.md#candidate-verdict)
applies to W3 and W4 at chunk one. The added 5% tail gate uses the same
five-pair unanimity or ten-pair median and eight-pass rule, with an absolute
fraction in each candidate VM. The peer/local and socket ratios below are
diagnostic targets. Times are milliseconds. RSS columns give MiB.

| Workload | Old warm | Cold / warm | Scenarios/s | p50 / p99 | Coordinator / peers | Simultaneous | Tail |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| W2 local | — | 2441.5 / 2421.1 | 26.43 | 282.37 / 323.80 | 403 | 403 | 0.11% |
| W2 peers | — | 2602.9 / 2581.3 | 24.79 | 297.39 / 345.97 | 347 / 203 / 209 | 740 | 0.13% |
| W3 local | 89.5 | 82.3 / 67.4 | 15199.93 | 0.46 / 0.84 | 192 | 192 | 0.53% |
| W3 peers | 140.2 | 150.7 / 118.9 | 8613.74 | 0.84 / 1.33 | 181 / 94 / 92 | 366 | 0.34% |
| W4 local | 656.9 | 377.1 / 358.9 | 22.29 | 320.74 / 341.75 | 545 | 545 | 4.75% |
| W4 peers | 753.0 | 468.1 / 431.6 | 18.54 | 391.26 / 411.71 | 706 / 300 / 299 | 1287 | 4.53% |

All four placements passed the tail gate over ten pairs. Nine W4 local pairs
were within 5% (one reached 5.05%). The other three placements passed all ten.
Paired kernel, wall, p99, cold and aggregate RSS gates passed. **The individual
W4 loopback RSS verdict remains open.** All ten pairs were within the allowance
for each VM, but reference variation was 7.31%, 7.56% and 9.34%, above 5%.
The reference medians were 706 / 562 / 543 MiB. The sampled aggregate reference
was 1,773 MiB with 4.80% variation. Other individual RSS gates passed.

Stage times are sums in milliseconds across concurrent calls. Residual is
round-trip time less worker elapsed time, including remote scheduling and
transfer. It cannot isolate link bandwidth. Kernel includes scheduling and
Rustler conversion. The numerical kernel did not change.

| Workload | Tape | Guidance | Kernel | Assembly | Encode + hash | Residual | Verify | ETF bytes | Socket bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| W2 local | 206.80 | 11316.00 | 6439.80 | 4.53 | 241.65 | 7.67 | 219.02 | 354007872 | 0 |
| W2 peers | 251.69 | 12097.52 | 6242.40 | 7.56 | 277.58 | 287.71 | 276.68 | 354009152 | 354215577 |
| W3 local | 0.00 | 128.74 | 243.87 | 0.51 | 27.33 | 66.58 | 19.56 | 21488924 | 0 |
| W3 peers | 0.00 | 183.85 | 248.83 | 1.30 | 36.21 | 379.95 | 21.19 | 21509404 | 22828386 |
| W4 local | 29.31 | 1364.80 | 1011.32 | 0.60 | 191.23 | 1.30 | 160.22 | 282026568 | 0 |
| W4 peers | 32.12 | 1435.24 | 1030.78 | 1.00 | 191.04 | 414.99 | 163.45 | 282026728 | 282135316 |

### Acquisition chunk sweep

One descriptive set per configuration. Chunk p99 includes serial work for
every scenario in the task and cannot be compared to single-case p99.

| Chunk | Local ms | Peers ms | Peers / local | Peer p99 ms | Socket / ETF |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 2 | 63.54 | 97.06 | 1.528 | 2.06 | 1.0368 |
| 4 | 65.14 | 83.27 | 1.278 | 3.16 | 1.0250 |
| 8 | 61.84 | 76.37 | 1.235 | 5.72 | 1.0187 |
| 16 | 61.79 | 72.38 | 1.171 | 10.74 | 1.0157 |
| 32 | 62.99 | 72.30 | 1.148 | 18.91 | 1.0141 |

Chunk one missed the W3 peer/local target of 1.20× at 1.76×. Remote dispatch
and transfer dominate the difference. Chunk 16 reached 1.17× and nearly the
same throughput as 32 with lower p99. It budgets 64 cases and at most
1,336,128 scientific bytes per peer versus four cases and 83,508 bytes at
chunk one. The 1.05× socket/ETF target failed for W3 at chunk one (1.061×)
because each short job adds a supervised task and protocol messages. It passed
for all larger chunks and for W2 and W4 (both below 1.001×).

W2 and W4 missed the 1.05× peer/local wall target at 1.066× and 1.203×.
Guidance dominates W2 worker time. W4 returns 282 MB across the two connections
and spends 415 ms summed in residual versus 1.3 ms locally. The 73 ms wall
difference includes overlapping work and scheduling. Dividing payload by that
difference gives about 3.9 GB/s, not a measured network rate. The W4 cap is
four results or 141,012,776 scientific bytes per peer. Parallel verification
removes most of the old serial tail while retaining the full transfer cost.

## Linux bridge

Same host, virtualised bridge network. The Linux coordinator and two workers
used a single independent arm64 build. One batch set per placement gave exact
ordered agreement within Linux. The workers shared 1,024 acquisitions and eight
full histories equally. The bridge measurements include warm worker VMs for
the second workload. These measurements establish no cross-host speedup.

| Workload | Cold / warm ms | Scenarios/s | p50 / p99 ms | RSS MiB coordinator / workers | Aggregate MiB | Socket MB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| W3 local | 91.6 / 84.1 | 12177 | 0.52 / 3.48 | 115 | 115 | 0 |
| W3 bridge | 179 / 164 | 6257 | 1.04 / 4.61 | 106 / 84 / 84 | 274 | 22.83 |
| W4 local | 454 / 428 | 18.70 | 351 / 411 | 463 | 463 | 0 |
| W4 bridge | 523 / 492 | 16.25 | 437 / 476 | 648 / 282 / 273 | 1194 | 282.14 |

The real host and Linux manifests differ first at
`implementation.implementation.code.orbital_astro` under the handshake comparison.
Their dynamics library hashes also differ. Linux matched 13 of the 16 recorded
macOS acquisitions and 899 of 1,024 host digests. A hash difference cannot
establish a tolerance violation or agreement. Cross-build equivalence remains
unassessed. Differing zero-based indexes follow.

```text
6, 11, 13, 19, 22, 29, 33, 43, 59, 63, 66, 71, 96, 101, 104, 111, 139, 146, 148,
151, 152, 164, 168, 169, 172, 181, 190, 207, 210, 212, 215, 219, 230, 231, 232, 244,
269, 272, 291, 301, 304, 305, 313, 316, 347, 350, 353, 354, 357, 367, 374, 380, 383,
385, 387, 398, 407, 410, 417, 433, 453, 457, 458, 467, 471, 478, 487, 497, 525, 531,
536, 541, 545, 547, 560, 562, 565, 570, 571, 575, 613, 630, 631, 653, 656, 658, 669,
680, 681, 690, 691, 693, 696, 700, 740, 748, 761, 762, 763, 764, 776, 786, 823, 826,
841, 843, 846, 848, 854, 868, 869, 872, 873, 881, 884, 892, 901, 902, 912, 953, 960,
962, 973, 974, 988
```

## Isolation decision

Keep the coarse dirty-CPU call for this trusted trial. Loss of a VM can remove
all its lanes × chunk cases plus its assigned queue. As documented for
[dirty NIFs](https://www.erlang.org/doc/apps/erts/erl_nif.html#dirty-nifs),
monitors can fire while native execution continues. Reusing a timed-out lane
can therefore exceed the native resource budget. If that budget must hold
during cancellation, isolate the call in a supervised executable. Use one
with a framed port protocol when cancellation must beat the longest native call,
an abort or out-of-memory failure must spare other cases, per-case CPU or memory
limits are required, inputs are untrusted or different native builds must coexist
on one node. A persistent pool amortizes startup but still pays pipe serialization,
especially for short acquisitions.
