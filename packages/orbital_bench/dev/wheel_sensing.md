# Independent wheel indications in the recorded observation

## Registered comparison

Can an independent rotor measurement or drive indication expose the cuts
missed by the [shared residual](wheel_faults.md#results-and-decision)?
Decide whether to review a recovery policy. Keep the existing limiter,
feedback gate and recovery. No unloading, executive, hardware or operational
claim. Only the simulator and scorer see truth. Regenerate the closed loop
after each injection, then replay its recorded messages. Keep the nine
fixed-input selectors separate.

### Measurements and alarms

All numbers below are synthetic assumptions. The [rotor torque balance,
equations 1–2](https://arxiv.org/pdf/2509.04060) motivates observing speed
and motor current separately. Assume exact conversions to momentum and
torque. [Flight telemetry](https://ntrs.nasa.gov/citations/20090040058)
includes rate and drag samples four and eight seconds apart respectively.
Our instantaneous synchronous one-second endpoints assume much more.
Keep the [plant's hard speed limit](wheel_faults.md#registered-host-study).

Use independent bounded uniform errors per wheel and tick. Keep primary
A at δ = 0.0001 N m s. Give rotor B its own sample and arrival stamps,
validity and stream. Like precision uses δB = δ and current error ε =
0.0002 N m (1% rated). Precise divides both by ten. Scale the same
normalized SplitMix64 draws in both recordings. Header selects precision.
Current and limit travel with A, sharing its clock and packet losses.
Use valid finite current samples only, including raw excess readings
rejected by control. A gap breaks a difference pair.

At tick k compare the published wheel impulse u over the preceding second
(zero for missed publication) to these measurements. Add 1e−15 N m s to
each numerical threshold. Report separate coverage and alarm masks.

| Test | Alarm | Assigned roles |
| --- | --- | --- |
| R0 | Magnitude of (A change − u), exceeds 2δ | Stop, loss |
| R1b | Magnitude of (B change − u) exceeds 2δB | Stop, loss |
| R1x | Simultaneous absolute A−B difference exceeds δ+δB | Bias only |
| D1 | Absolute difference of current-derived impulse and u exceeds ε × 1 s | Stop, loss |
| D2 | Drive reports outward inhibition during the hold | Stop only |

Integrate motor demand over unblocked segment durations. Latch D2 from
a segment blocking nonzero post-gain demand. Assume an exact drive bit
except where explicitly faulted. This assumption bounds any conclusion.
Freeze one combination per precision using D2 for stops, R1b for loss
and R1x for bias. No voting or feedback to control.

With current A and ideal actuation, measured headroom bounds the outward
cut c by δ plus absolute bias. B sees e′−e−c. For independent uniform
errors the difference has triangular density (2δB−|x|)/(4δB²) on
[−2δB,2δB]. Integrating its lower tail to c−2δB gives c²/(8δB²)
through 2δB, then 1−(4δB−c)²/(8δB²) through 4δB. Current sees eI−c,
giving min(1,c/(2ε)) in one-second units. Ignoring roundoff, guaranteed
detection requires c above 4δB or 2ε respectively. Endpoint errors
can also hide loss above 2δ. A constant bias cancels in differences
after onset. A cross-check contains both noises and cannot identify
the faulty unit.

### Paired runs

Repeat all [braking cells](wheel_faults.md#matrix-and-scoring) at both
precisions, seeds 0–63. On the undisturbed 45°/70% margin run find the
hold immediately before the first sample reaching 90% capacity on any
wheel. Require that anchor and no stops in every control. Match prefixes
up to the intervention. Add the following margin trials starting there.

- Impart +X body momentum m × 0.2 × (1−0.955565) N m s at the boundary,
  adding impulse divided by inertia to rate and rotating the impulse into
  the inertial conservation reference. Use m = 0.5, 1.5, 3. Before scoring
  require causal cuts on all 64 high runs or extend once to 6. Report
  both smaller counts.
- Persistently scale X torque by 0.9, 0.5 or 0. Drive loss scales current
  too. Rotor loss opposes commanded torque while current follows motor
  demand. This gain proxy omits friction physics.
- Add persistent X bias to A of ±0.5δ, ±δ or ±5δ. Repeat ±0.5δ with
  the high kick. Count readings and alarms within the [masked band](../../orbital_attitude/docs/capacity_recovery.md)
  above capacity through capacity + δ. Never clamp.
- Bias B by +5δ on X. Separately drop six B packets, advance both sample
  stamps one tick for five ticks, or hold the X limit bit off, each with
  the high kick. Hold it on without a kick as a negative control.
- Scale wheel and current errors by 1.25 with and without the high kick.

### Scoring and decision

Preserve the prior physics, refinement, delivery, exposure, pointing and
first-difference checks. Separate physical entries (time from post-gain
demand), exact contacts and cuts beyond headroom by over 1e−15 N m s.
Zero gain cannot cut. Count consecutive cut holds per wheel as one episode.
Credit only same-wheel alarms on its first two cut holds, delay one or
two ticks from hold start. Count uncovered episodes as misses and report
covered results too. Report individual cuts, non-cut alarms during faults,
clean eligible alarms, Wilson 95% intervals and joint signatures. Report
nearest-rank median, p95 and maximum including misses as infinity.
Time bias from first affected sample and loss from first nonzero affected
hold. Count loss opportunities only on nonzero holds.

Require all applicable screens for a review. A single stop detector must
also pass its assigned loss test. Bias-only and stop-only diagnostics
cannot qualify alone. Combinations must pass both fault roles.

1. Zero clean alarms on eligible in-spec intervals without cuts or active
   faults. Report widened-error rates separately.
2. Every episode within two ticks on stress control and healthy-indication
   kicks m ≥ 1.5 including primary bias. Report delivery faults, bad clocks,
   B faults, stuck flags and widened errors separately.
3. Both ±δ biases detected in every seed within 30 samples, and every
   drive and rotor loss in every seed within five nonzero holds.
4. Keep the [host screens](wheel_faults.md#verification-and-budgets).
   Require ≤40 ns/tick added median and ≤256 B added state. Compare
   axial and loaded walks in seven warmed ABBA repetitions. Report spread,
   frames, allocations, storage, recording, grid, placement and ETF costs.

Require exact in-process replay throughout, original scientific bytes
against all prior representative digests after removing extensions, and
seed zero per cell and precision standalone, local and on two workers.
Keep both placement schedules, Rust 1.91 and 1.100 debug and release,
x86-64 Linux fixture regeneration and the prior cross-profile tolerances.

### Frozen approach pilot

Every undisturbed seed avoided stops and gave the same anchor at 4 s.
At m = 0.5, 1.5 and 3, respectively 0, 57 and 62 of 64 runs cut.
The registered extension to **m = 6** gave 64/64. Keep all four levels
and use 6 for the paired high-kick cells.

## Results and decision

**Go to a host recovery-policy review for the precise combination only,
subject to the conditions below. No-go for adoption.** Only this combination
passed all three scientific screens. The monitor met its cost limits.
The [host recording overrun](#verification-and-cost) did not recur.
The assumed exact drive flag carried the stop decision. The precise rotor residual caught both loss paths and the
cross-check met the bias deadline. The like combination missed four
bias deadlines. No single channel passed. Keep the baseline policy.

Before changing recovery, obtain sourced accuracy and timing bounds
for B at ≤0.00001 N m s. The precise current comparison likewise needs
evidence at ≤0.1% of rated torque. Current was diagnostic only and did
not contribute to the passing combination. Establish D2 health and
timely delivery independently of A, then recheck tracking with the measured sensor limits. A rotor unit ten times more precise than A would also warrant
reviewing which unit drives the limiter. Neither precision nor an
independent delivery path has been established on hardware.

**Complete X torque loss broke pointing.** Despite accurate estimates,
true error reached 72.045–72.069° at 360 s. None settled. The original
knowledge-only test recommended execution in every such case. The
[tracking replay](#tracking-replay) deferred them all.

### Tracking replay

The [continuous envelope](observation.md#tracking-evidence) was registered
before rerunning the grid. Require defer for both complete loss paths and
unchanged recommendations otherwise. Require zero violations of the
per-hold angle and speed bounds, even on deferred cases. Keep the original
0.05° tolerance as a strict upper limit and all host budgets.

| Cases at 360 s | Runs | Original execute | With tracking execute |
| --- | ---: | ---: | ---: |
| Drive gain zero | 128 | 128 | 0 |
| Rotor gain zero | 128 | 128 | 0 |
| All others, including both braking controls | 7,040 | 7,040 | 7,040 |

All 256 changes were tracking deferrals. All 300 s outcomes remained
defer. Both ten-second windows passed continuous containment on all 7,296
runs, with zero executes outside the tolerance. The nine fixed selectors
retained their outcomes. Every representative's tick inputs, control,
monitor and navigation bytes matched the prior recording. Only the headers,
plan frames and assessment bytes changed. The revised digest list covers
the same 114 representatives.

The first grid took 3.74 s, median recording 448 µs. The precise stress
six-packet loss at braking on seed 57 took [17.804 ms](recording_latency.md), failing the 5 ms
wall-time screen. Three complete repeats reproduced the outcomes with
maxima 612, 773 and 579 µs. That same case took 444, 451 and 443 µs.
A later [contention experiment](recording_latency.md#results) reproduced
delays of this size. The original call lacked scheduler counters.

On the same M1 Pro, Rust 1.101 release, three warmed ABBA repetitions
compared the preceding and current formats. Each invocation contributed
the median of five batches. Axial median walk time rose from 135.44
(135.44–135.89) to 137.81 (137.47–138.14) ns/tick. Loaded stress control
rose from 136.91 (136.90–137.02) to 137.98 (137.92–138.03).
Full replay medians were 64.75 → 64.08 µs and 64.71 → 64.29 µs.
An initial inlined composition measured 149.71 ns/tick on the axial walk.
Keeping the two assessment calls out of the common path reduced this cost.
Zero portable allocations. State stayed at 2,360 B and total caller
storage fell from 7,016 to 6,096 B with borrowed admission.

Each schedule replayed 456 jobs. One lane and shuffled pairs gave 263
and 509 jobs/s locally, 365 and 415 on two peers. Job ETF bytes per four
replicas were 699,184 and 349,594 locally, 699,264 and 349,634 on peers.
Results used 229,492 bytes. Rust 1.91 and 1.100 debug and release matched
all representative files. Emulated x86-64 Linux regenerated the same
228 files and axial fixtures.

### Stops and coverage

Stress control, the three larger kicks and both biased high kicks gave
370 physical entries, 752 cut episodes and 1,729 cut holds per precision.
All were covered. Counts below give same-wheel indications. The interval
is Wilson 95% for episode detection. The delay ranks include misses (∞).

| Test | Tick 1 | Tick 2 | Missed | Detection interval (%) | Median / p95 / max | Cuts hit | Entries hit |
| --- | ---: | ---: | ---: | --- | --- | ---: | ---: |
| R0 both | 0 | 0 | 752 | 0–0.51 | ∞ / ∞ / ∞ | 0 | 0 |
| R1b like | 39 | 29 | 684 | 7.20–11.31 | ∞ / ∞ / ∞ | 113 | 17 |
| R1b precise | 573 | 77 | 102 | 83.80–88.70 | 1 / ∞ / ∞ | 1,383 | 279 |
| D1 like | 114 | 56 | 582 | 19.76–25.73 | ∞ / ∞ / ∞ | 260 | 51 |
| D1 precise | 586 | 59 | 107 | 83.09–88.09 | 1 / ∞ / ∞ | 1,384 | 286 |
| D2 both | 752 | 0 | 0 | 99.49–100 | 1 / 1 / 1 | 1,729 | 370 |

A repeated cut while parked can start another episode after an intact
hold. In all sixteen stress cells together, R0 missed 4,498 covered
cuts and lacked 48. R1b saw all 4,546 opportunities and detected 249
like or 3,519 precise. D1 detected 554 or 3,578 of 4,502 covered.
D2 caught all 4,502 but missed 44 cuts during packet loss or delay.
Of 2,382 episodes it caught 2,366 on tick one. All 16 misses lacked
coverage. R0 lacked 18 episodes. R1b detected 224 or 2,108 episodes
and D1 detected 490 or 2,027.

The stuck-off flag missed all 166 high-kick episodes despite apparent
coverage. Stuck on, it raised 23,488 non-cut alarms. Losing B hid 63
episodes from R1b. Clock rejection suppressed control, changing the
trajectory. All 150 remaining episodes were covered after clock return.
Require independent status health and timing evidence before relying on D2.

### Loss, bias and false alarms

Both residuals caught every gain loss on the first nonzero hold (delay
1/1/1). Current caught every drive loss then and missed every rotor
loss (∞/∞/∞). No gain-only trial reached capacity. For like and precise
respectively, R1b and D1 fired together on 29,809 and 35,030 drive-loss
holds and zero rotor-loss holds. With rotor loss alone R1b fired 30,635
and 35,668 times. These would all be false stop indications. R0 fired
30,647 times on each loss path. D1 alone cannot identify blocked torque.

R1x delay in ticks and successes in the first 30 samples follow.
For ±5δ all 64 seeds at each sign alarmed at onset at both precisions.

| A bias | Like median / p95 / max | Like by deadline | Precise median / p95 / max | Precise by deadline |
| --- | --- | ---: | --- | ---: |
| −δ | 4 / 25 / 39 | 62 | 1 / 4 / 5 | 64 |
| +δ | 4 / 26 / 67 | 62 | 1 / 5 / 8 | 64 |
| −0.5δ | 23 / 85 / 256 | 36 | 2 / 9 / 11 | 64 |
| +0.5δ | 22 / 96 / 126 | 40 | 2 / 13 / 23 | 64 |

Wilson 95% intervals for 36, 40, 62 and 64 of 64 are 44.09–67.71%,
50.25–73.33%, 89.30–99.14% and 94.34–100%. Bias alone produced no
excess in the masked band. With the high kick, negative and positive
half-band biases gave 314 and 1,145 such readings. Precise R1x flagged
0 and 35 on those exact samples. Like flagged none. Timely detection
somewhere in a run cannot certify a particular reading. A B-only step
also triggered both R1x and R1b immediately in every seed. Two sensors
cannot isolate the faulty unit.

The sum-of-bounds thresholds and ideal drive bit guarantee zero clean
alarms under the assumed error model. The widened-error trials below
show how sensitive this result is to those assumptions. Each test had
zero clean alarms in 3,569,694 eligible in-spec intervals
(Wilson upper 0.000108%). During the six bias-only cells R0 raised 151
non-cut alarms and R1x raised 54,311 like or 77,498 precise. No other
test fired. With bounds widened by 25% and no kick there were 94,720
eligible intervals per test. The table gives alarms and Wilson 95% limits.
Common prefixes, reused seeds and overlapping intervals make these
descriptive comparisons only.

| Test | Alarms | Rate (%) | Interval (%) |
| --- | ---: | ---: | --- |
| R0 | 3,772 | 3.98 | 3.86–4.11 |
| R1b | 3,801 | 4.01 | 3.89–4.14 |
| R1x like | 3,736 | 3.94 | 3.82–4.07 |
| R1x precise | 11,315 | 11.95 | 11.74–12.15 |
| D1 | 19,009 | 20.07 | 19.81–20.32 |
| D2 | 0 | 0 | 0–0.0041 |

Widening the current error bound by 25% puts one fifth of the
widened uniform distribution beyond the threshold. D1 alarmed on 20.07%
of healthy intervals, close to that prediction.

### Verification and cost

All 7,296 regenerated runs replayed exactly in process. Peak inertial
momentum drift stayed below 3.81e−12 N m s. Doubling substeps preserved
the discrete checks, detection counts and settling on all representatives.
Removing the added fields and restoring the original version bytes
reproduced all 32 prior input and output digest pairs at each precision.
All 114 seed-zero pairs matched standalone and on both placement schedules
locally and on two loopback workers. Rust 1.91 and 1.100 debug and release
agreed. An emulated x86-64 Linux release regenerated the same pairs and
axial fixtures. The executable had no plant symbols. File and Port modes
matched with network and truth-file access denied.

Apple M1 Pro, arm64, Rust 1.101 release. Seven ABBA repetitions with five
warmed batch medians per invocation. Values are median and range of
invocation medians in ns/tick. The loaded pair uses stress control seed
zero. Baselines use the preceding tape format on the same trajectory.

| Walk | Before | After | Added | Decode through encode before → after |
| --- | --- | --- | ---: | ---: |
| Axial | 131.85 (131.85–131.96) | 136.23 (136.23–136.57) | 4.38 | 61.08 → 71.71 µs |
| Loaded | 129.83 (129.61–129.94) | 137.91 (137.80–138.03) | 8.08 | 60.13 → 64.75 µs |

The first implementation took 103.48 µs axial and 70.17 µs loaded.
A split probe on the same axial bytes showed 12.00 µs decoding and
91.88 µs replay including encoding. Adding 16 bytes to an unused
environment value gave 11.92 and 58.67 µs respectively. The portable
walk stayed within 1 ns/tick. The encoder now reserves the 147-byte
fixed row once instead of extending the buffer for each field. This
reduced both ABBA medians. Launch sensitivity remains. Across eight
environment lengths spaced 16 bytes apart, final full replay ranged
from 64.67 to 101.46 µs axial and 64.71 to 101.75 µs loaded in the
last batch of each launch. Both tapes can exhibit the slower path.
The underlying machine-level cause is unresolved.

Zero portable allocations. State rose from 2,240 to 2,360 B. With messages
and scratch the caller used 7,016 B. Rust 1.100 release prologues reserved
2,368 B for step and 7,008 B for replay, excluding nested frames. Recording
with verification took 449 µs median. Grid time was 3.74 s.
One of 7,296 recordings exceeded the 5 ms screen. The precise −5δ bias
run on seed 12 took [8.708 ms](recording_latency.md). The original grid had peaked at 594 µs.
Three more full grids gave identical scores and maxima of 1.410, 0.594
and 0.674 ms. The same seed and cell took 452, 442 and 440 µs.
That recording failed the wall-time screen. The same deterministic work
in three repeats took about one twentieth as long. This points to host
variability in the recording harness. No measured monitor cost explains
the spike. We retained it in the results and allowed a host review
without treating this screen as a guaranteed deadline. The subsequent
[latency study](recording_latency.md#results) reports the revised screen.

Each placement ran four replicas per representative, 456 jobs. Rates use
summed dispatch time including handshake. ETF counts cover four replicas
excluding distribution framing.

| Placement, lanes × chunk | Cases/s | Job / result bytes |
| --- | ---: | ---: |
| Local 1 × 1 | 262 | 698792 / 229292 |
| Local 2 × 2 shuffled | 508 | 349398 / 229292 |
| Two peers 1 × 1 | 369 | 698872 / 229292 |
| Two peers 2 × 2 shuffled | 421 | 349438 / 229292 |

### Reproduction

From the root, use the [observation commands](observation.md#reproduce-from-the-repository-root)
for placement and the axial probe. For the full grid and loaded probe run

```sh
cargo run --release --locked --offline --bin observation_record -- approach
dir=$(mktemp -d)
WHEEL_GRID=1 cargo run --release --locked --offline --bin observation_record -- "$dir" > "$dir/grid"
OBSERVATION_INPUT="$dir/Like-stop-control.in" OBSERVATION_TIME=1 cargo test --release --locked --offline --test observation_cost
```

The [recorder](../native/observation/src/study.rs) prints the original
row and first divergences plus one sense row per test in registration
order from zero. Sum counts per cell. Subtract one- and two-tick hits
from episodes for misses. R1x coincidences never receive stop credit.
Other counts all non-cut alarms. Latency and opportunity 371 denote
censoring. Joint rows give the X alarm mask (R0 low bit) and frequency
during active faults, restricted to nonzero holds for gain loss. The
[digests](../native/observation/fixtures/wheels.sha256) cover both files.
