# Observation recording latency on a shared host

## Registered study

The [wheel grid](wheel_sensing.md#verification-and-cost) reported 8.708 and
17.804 ms once each. The grid clock surrounds the whole call to
[run](../native/observation/src/study.rs). That includes orbit parsing and
noise, 371 plant and scoring samples, encoding, decoding, full replay and
byte comparison. It excludes case selection, reporting and file writes.
The [portable walk and replay budgets](wheel_faults.md#verification-and-budgets)
remain separate. This study makes no hardware or flight timing claim.

Use a single-threaded release recorder on the original arm64 host with
Rust 1.101. Check competing builds and log host load. Compare current
allocation with a warmed set of reusable vectors for orbit, input, output,
history, decoded ticks and replay. Regenerate all values and require zero
warm allocation requests. Compare every grid's stdout after removing
timings and check all 228 representative files against committed digests.
Adopt reuse only with a consistent ≥5% paired median improvement or
convincing tail benefit. Investigate any repeatable CPU regression.

Instrument only by opt-in. Sample monotonic wall ns, process user and
system CPU, minor and major faults, voluntary and involuntary switches,
allocation requests and requested bytes (include zeroed requests and full
reallocation destinations). Check empty brackets, fresh page touches,
sleep, busy CPU and loaded busy CPU first. Compare plain and instrumented
grid medians in alternating launches.

1. Rotate Precise-margin-bias-5 seed 12, Precise-stop-loss6B seed 57 and
   Precise-margin-control seed 12 (matched to the bias case without
   stops). Alternate arm order within pairs. Warm up 100 times per case
   and arm, then measure 10,000 each without deliberate contention.
2. Alternate launch order for 20 pairs of full grids in fresh processes,
   keeping all 7,296 calls in historical order per launch.
3. Repeat isolation with one bounded busy process per logical CPU.

Report nearest ranks at 50, 90, 99, 99.9 and 99.99 percent and maxima
for wall and CPU by arm and case or grid. Give counts above 5 ms and
descriptive two-sided 95% Wilson intervals. Samples can cluster. Infer
no reliability bound and exclude earlier retries from the estimates.

Compare normal calls, slow calls (>2× arm and case median, pooling seeds
and launches by cell within the grid experiment) and all calls >5 ms.
Report overlapping events. A switch with wall minus CPU covering ≥80%
of wall excess over median supports descheduling. Use total switches
because [kernel accounting](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/kern/kern_resource.c)
derives involuntary switches by subtraction. Check page-ins or minor
faults above cell p99.9 alongside system time and the gap. Check CPU
against its own median. Elevated CPU without switches or faults warrants
checking allocator paths, workload, frequency and core migration.
No counter identifies a scheduler quantum or proves a unique cause.

## Proposed host screen

Disclose every wall time over 5 ms. Require nearest-rank p99.9 ≤5 ms
in each full grid and a median ≤5 ms over 100 isolated repetitions of
each offending case. Retain the counter row when instrumented and report
the isolated counters otherwise. A passing repeat leaves the original
outlier in the report. Historical grid rows truncate to whole µs.
Keep the 60 s grid and portable limits. A measured maximum on a shared
host cannot establish a deadline.

## Results

### Counter checks and isolation

On the shared 8-core arm64 host (16 GiB, Darwin 25.6), warm empty
brackets cost 0–42 ns wall and 0–1 µs CPU. The two resource snapshots
straddle the wall timer, so CPU can slightly exceed wall. Touching
32 MiB produced 2,048 minor faults at 16 KiB per page. A 10 ms sleep
took 14.838 ms wall and 15 µs CPU with one switch reported as involuntary.
Use the total even for a known voluntary wait. A 300 ms busy loop used
299.813 ms CPU with 16 switches, then 275.220 ms with 50 switches
under eight competing busy processes. No competing build was apparent.
One-minute load averages before isolation and before starting deliberate
load were 3.11 and 2.85. The load case is a mechanism test.

Each row has 10,000 calls. B denotes bias, L packet loss and C control.
Times in µs rounded to the nearest µs are p50, p90, p99, p99.9, p99.99
and maximum. The final column gives misses and Wilson limits in percent.

| Load | Case | Arm | Wall | CPU | >5 ms (95%) |
| --- | --- | --- | --- | --- | --- |
| Ordinary | B | current | 453 468 499 588 644 671 | 454 468 496 556 606 664 | 0 (0–0.0384) |
| Ordinary | B | warm | 445 458 486 569 629 630 | 445 458 482 538 553 563 | 0 (0–0.0384) |
| Ordinary | L | current | 450 464 495 596 638 661 | 451 465 492 554 587 604 | 0 (0–0.0384) |
| Ordinary | L | warm | 441 455 482 569 611 647 | 442 455 480 539 564 570 | 0 (0–0.0384) |
| Ordinary | C | current | 451 465 498 590 716 738 | 452 465 492 549 587 614 | 0 (0–0.0384) |
| Ordinary | C | warm | 443 456 487 572 675 716 | 443 456 483 542 560 568 | 0 (0–0.0384) |
| Busy | B | current | 476 480 3913 18645 23653 38141 | 476 481 1208 1273 1341 1351 | 79 (0.634–0.983) |
| Busy | B | warm | 472 476 3756 16689 27481 29798 | 473 476 1181 1266 1336 1369 | 85 (0.688–1.050) |
| Busy | L | current | 472 477 4255 17095 26328 30533 | 473 477 1216 1292 1562 1737 | 87 (0.706–1.072) |
| Busy | L | warm | 469 473 4320 17032 25887 36701 | 469 473 1176 1260 1309 1632 | 91 (0.742–1.116) |
| Busy | C | current | 474 478 3183 15823 33652 53107 | 474 479 1213 1287 1345 1380 | 73 (0.581–0.917) |
| Busy | C | warm | 470 474 4266 18501 36620 84836 | 470 474 1175 1251 1297 1328 | 84 (0.679–1.039) |

At each wall maximum, the following entries give wall µs / user µs /
system µs / switches. Only the ordinary current B maximum had faults
(28 minor). Every current call requested 458,683 bytes in 32 requests.
Warm requested zero throughout. Requested bytes include repeated growth
and do not measure resident memory.

| Case | Ordinary current | Ordinary warm | Busy current | Busy warm |
| --- | --- | --- | --- | --- |
| B | 671/538/126/1 | 630/499/43/9 | 38141/926/216/34 | 29798/1100/32/3 |
| L | 661/567/37/6 | 647/489/30/6 | 30533/475/7/1 | 36701/993/35/3 |
| C | 738/524/63/15 | 716/495/39/7 | 53107/926/22/3 | 84836/1053/26/6 |

Ordinary isolation had no slow calls, 965 calls with switches and one
with faults. Under contention 367 of 56,162 normal calls switched and
one faulted. Of 3,838 slow calls, 3,273 switched, 718 met the gap test
with a switch and none faulted. CPU exceeded twice baseline on 3,365
slow calls, including 565 without switches or faults. This second effect
occurred in both arms on identical work. Core placement and frequency
were unobserved. Even the largest CPU time was only 1.737 ms.

**All 499 loaded misses had a switch and passed the gap test.** They
ranged from 5.009 to 84.836 ms and included 239 current and 260 warm
calls. CPU also exceeded twice baseline in 262 of them. The longest
delay occurred on an allocation-free control. These runs demonstrate
that loss of CPU service alone can explain delays of the historical
magnitude. Neither historical event has a counter row, so its specific
cause remains unknown.

### Full grids

The busy processes had stopped before the grids. One-minute load averages
declined from 15.90 to as low as 4.01. All 40 launches passed, taking
3.93–4.01 s current and 3.90–3.97 s warm. Each launch had 0/7,296
misses (0–0.05262%). Each arm had 0/145,920 (0–0.00263%). The table
gives pooled µs followed by the range across 20 individual launches.
For a single grid p99.99 is the maximum.

| Arm | Clock | p50 | p90 | p99 | p99.9 | p99.99 | Max |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Current | Wall | 447 | 460 | 484 | 569 | 633 | 1187 |
| Warm | Wall | 445 | 457 | 482 | 570 | 636 | 740 |
| Current | CPU | 448 | 460 | 482 | 532 | 570 | 619 |
| Warm | CPU | 445 | 457 | 479 | 525 | 556 | 612 |
| Current | Wall range | 447–456 | 457–464 | 477–495 | 504–606 | 571–1187 | 571–1187 |
| Warm | Wall range | 444–452 | 453–459 | 474–499 | 495–625 | 567–740 | 567–740 |
| Current | CPU range | 447–456 | 457–464 | 476–492 | 502–544 | 552–619 | 552–619 |
| Warm | CPU range | 444–452 | 454–460 | 473–489 | 492–543 | 548–612 | 548–612 |

The only slow call was Like-stop-loss1P seed 29 current. It took
1,187.125 µs wall, 491 user and 6 system, with one switch and no faults.
The warm maximum was Like-stop-loss1B seed 24 at 740.208 µs, 492 user
and 30 system with five switches and no faults. Among 145,919 normal
current calls, 2,027 switched and 215 had minor faults. Of 20 with
excess faults, eight switched. Warm had 2,176 calls with switches
and none with faults. No grid call had a major fault or doubled CPU.
Request counts and bytes matched isolation. Reuse saved between −0.45%
and 0.81% on paired grid medians and about 1.9% in ordinary isolation.
There is no consistent tail improvement. **Keep fresh allocation by
default.** Reuse remains an opt-in experiment.

All 40 grids matched the original unmodified grid after removing the
timing column and elapsed line. Every launch matched all 228 file
digests. The original plain and instrumented grids before introducing
reuse had medians of 446 and 452 µs respectively.

Four alternating pairs after the refactor gave plain grid medians of
455/448/448/448 µs and instrumented current medians of 447/447/447/447 µs
using the same truncated column. No median penalty was resolved. The
whole grid including snapshots and reporting took 3.67–3.75 s plain
and 3.94–3.96 s instrumented. All eight matched scores and digests.

Native and emulated x86-64 Linux (Rust 1.100 release) regeneration
matched the axial fixtures and both arms matched all representative
files. Emulation served only as a byte check. A separate warmed ABBA
check against the preceding release probe (ten batch medians per build
and input) gave axial and loaded decode-through-encode medians of
65.29 → 62.96 and 65.46 → 63.19 µs. Walk costs were 140.11 → 140.72
and 140.50 → 141.06 ns/tick with zero allocations. Both budgets held.

### Decision

Adopt the [host screen](#proposed-host-screen). Rank 7,289 of 7,296
allows seven isolated misses, each requiring disclosure and re-timing.
The eighth fails the grid even if all repeats pass. Use ns when available.
For a plain row exactly at 5,000 µs, flag it for re-timing because
truncation hides up to 999 ns. Keep the original row and label repeat
counters separately. Neither a single observed maximum nor this
regression rule establishes a worst-case bound.

The earlier studies reported two misses across at least eight grids
(58,368 calls including selected retries). Here we saw 0/291,840 grid
calls over 5 ms without deliberate contention (pooled descriptive 95%
upper limit 0.00132%) and 499/60,000 in loaded isolation (0.832%).
The isolation comparison with and without load shows how strongly host
state affects the rate. The two historical grids with one miss each
would both have passed p99.9. Their individual causes remain unknown.

After removing contention, 100 measured repeats of each affected case
gave current/warm median µs of 448/446 for B, 445/442 for L and 446/443
for C. The maximum over these 600 calls was 569.250 µs. Thus both
historical cases also pass the isolated check on the current build.
Keep the original observations in the evidence. A future unexplained
miss needs a counter row at occurrence to distinguish paging, increased
CPU work and loss of CPU service.

## Reproduce

From the repository root, use a quiet host with LP64 macOS or x86-64
or arm64 Linux. Check available CPU and memory first. Use a POSIX shell
for the loops. Keep timings outside scientific results. The instrumented build writes one stderr
line per call. The fields in order are arm, cell, seed, wall ns, user µs, system µs,
minor faults, major faults, voluntary switches, involuntary switches,
allocation requests and requested bytes. The snapshots cover the whole
single-threaded process. Reporting follows the timed region.

```sh
set -eu
d=$(mktemp -d)
mkdir "$d/reps"
study=packages/orbital_bench/dev/recording_latency.py
fixtures=packages/orbital_bench/native/observation/fixtures
cargo build --release --locked --offline --bin observation_record
cp target/release/observation_record "$d/plain"
cargo build --release --locked --offline --bin observation_record --features recording-latency
cp target/release/observation_record "$d/probe"
"$d/probe" counters
"$d/probe" latency 2>"$d/quiet"
python3 "$study" "$d/quiet"
"$d/probe" latency Precise-stop-loss6B 57 current 100 2>"$d/repeat"
python3 "$study" "$d/repeat"
```

For controlled load only, on a host available for saturation, use the
following bounded driver once with counters and once with latency.
It stops workers on exit and gives each an independent lifetime limit.

```sh
for mode in counters latency; do
  python3 - "$d/probe" "$mode" 2>"$d/busy-$mode" <<'PY'
import os, subprocess, sys, time
workers = []
try:
    task = "import time\nend=time.monotonic()+65\nwhile time.monotonic()<end: pass"
    for _ in range(os.cpu_count()):
        workers.append(subprocess.Popen([sys.executable, "-c", task]))
    time.sleep(0.4)
    subprocess.run(sys.argv[1:], check=True, timeout=60)
finally:
    for worker in workers:
        worker.kill()
    for worker in workers:
        worker.wait()
PY
done
python3 "$study" "$d/busy-latency"
```

Run fresh grids, checking both files per representative after each
launch. The second loop removes the header and sorts the 7,296 timings.
Compare line 3,648, the lower median, across plain and instrumented runs.

```sh
awk '{print $2 "  " $1 ".in"; print $3 "  " $1 ".out"}' "$fixtures/wheels.sha256" >"$d/checks"
grid() {
  WHEEL_GRID=1 RECORD_ARM="$2" "$d/$1" "$d/reps" >"$d/$3.grid" 2>"$d/$3.rows"
  (cd "$d/reps" && shasum -a 256 -c ../checks >/dev/null)
  awk '/^elapsed / {next} /^row / {if ($2 != "id") $26 = "-"} {print}' "$d/$3.grid" >"$d/normalized"
  if test -f "$d/reference"; then cmp "$d/reference" "$d/normalized"; else cp "$d/normalized" "$d/reference"; fi
}
for i in $(seq 1 20); do
  order="current warm"
  if test $((i%2)) = 0; then order="warm current"; fi
  for arm in $order; do grid probe "$arm" "$arm$i"; done
done
python3 "$study" --grid "$d"/current*.rows "$d"/warm*.rows
for i in 1 2 3 4; do
  order="plain probe"
  if test $((i%2)) = 0; then order="probe plain"; fi
  for bin in $order; do
    grid "$bin" current "$bin$i"
    awk '$1=="row" && $2!="id" {print $26}' "$d/$bin$i.grid" | sort -n | sed -n '3648p'
  done
done
```

The [summary script](recording_latency.py)
prints all misses, each maximum row, per-launch statistics and event
counts. Re-run each offending arm, cell and seed with the named latency
command above. Use the same release profile for comparisons. Run
`cargo test --locked --offline -p orbital_bench_observation --features recording-latency`
to compare fresh and reused buffers across precision and fault changes.
The pinned Linux CI job runs Clippy on all observation targets with
this feature and runs the `reused_storage` equivalence test. Timing
remains a manual experiment.
