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
