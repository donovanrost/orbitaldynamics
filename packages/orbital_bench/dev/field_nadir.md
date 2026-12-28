# Moving nadir on independent full-force arcs

## Registration before scoring

Apply the [navigation review](../../../docs/feature_set/shared_rust_gnc_navigation_review.md)
to the [late acquisition](nadir_convergence.md) with the
[field and correlated receiver](../../orbital_estimation/docs/force_fidelity.md).
Keep the [recorded baseline](observation.md), ground contracts, supplied attitude
and shadow authority. This is a host simulation only.

### Inputs and boundaries

Use seconds 0–370 of the four padded DOP853 arcs A–D with nominal zero EOP.
Only measurement synthesis and independent scoring read truth. Supply
ReferenceStandIn attitude with the original 50 µdeg bound and rate noise,
three-axis feedback, isotropic 5I inertia, zero initial total momentum and
no external torque. Orbit state supplies no attitude knowledge.

Share one observation walk across the original K0 and the augmented G
navigator, with one workspace per source. At 0 s initialize from the first
measured PV exactly once. Require **both** 60 and 120 s corrections before
acquisition at 180 s. Hold to 120 s, run the same 60 s slew, wait and ramp,
then track nadir through 370 s. Use the prior alone for geometric planning.
Restart the same field predictor at each uncorrected minute. Check both
sides of joins against the cleared plan, retaining 0.25 km and 0.001 km/s
PV limits. Exclude filter covariance from admission.

NDR v2 carries field version 1, degree and order 16, initial GPS epoch
(2026-01-06 UTC plus four seconds of padding and 7,200 s per arc index),
J2000-to-body axes, GM, radius, 153 normalized coefficient pairs and
G white and stationary scales and pole. Use the [force study's field source](../../orbital_estimation/docs/force_fidelity.md)
and exact prepared inputs. Grant times are scenario relative. Rebuild the
plan and navigator from the same input and refresh the cache at every commit.
Keep the six time-tagged fixes, with an explicit omission mask. Reject
malformed configurations, mismatched epochs or fix tags, uncovered windows
and overflow before playback. Require support through 1,860 s for the last
polynomial at 1,800 s. The 370 s plan fits inside that horizon.

### Cases

Use seed zero at white (5 m, 0.05 m/s) on every arc, plus B at the same
scales with fraction 0.9 and 900 s correlation time. Challenge A separately.
Every runtime refusal latches with zero torque and unknown pointing.
No collection may span another join. Retain fixed, stale, invalid and
nonfinite controls. Before scoring, check the 10° inertial +X cone on
all four prior-only paths. If it fails, use the opposite predicted
acquisition boresight as the cone axis on every arc.

| Recording | Expected behavior |
| --- | --- |
| 13–17, nominal | Recheck accepted corrections through 360 s. Defer at 300 s and execute at 360 s |
| 18–19, missing 180 or 300 s | Screen the delivered prediction. Match left PV bits and limit refit jumps to .01 µdeg/s and .001 µdeg/s² |
| 20–22, missing 60 s, rejected 120 s or early gate | Refuse at acquisition for insufficient history |
| 23, all missing | Valid at 300 s, expired one ns later, inhibit at 360 s |
| 24–25, displaced clearance at 180 or 360 s | Refuse at the affected join |
| 26–27, endpoint pose or rate offset | Refuse the 0.02° or 20 µdeg/s mismatch |
| 28, cone crossing at 365.5 s | Integer rays clear, unknown at 360 s and refuse the interval |
| 29, excess gravity residual | Latch domain refusal at the first commit |

### Screens and decision

Use the [16 mandatory points](../../orbital_estimation/docs/receiver_envelope.md)
on each arc. Pair receiver draws across cells, with the original stand-in
attitude stream at seed + 10,000. Compare the actual references against
independently differentiated axes. Limits are 5,000 µdeg rotation,
1 µdeg/s rate and 0.1 µdeg/s² acceleration.

* **Diagnostic acquisition.** Run 16,384 fresh attempts per cell from
  seed 7,000,000 with the real planner, G updates and two-correction gate.
  Skip unrelated ticks and plant work. Check status and reference bits
  against complete walks. Before the 180 s correction permit at most
  ⌊0.002 × reached⌋ failed histories per cell. Report the one-sided 95%
  [Wilson upper limit](https://itl.nist.gov/div898/handbook/prc/section2/prc241.htm)
  separately (z = 1.6448536). Retain failures, first and worst seeds,
  RMS and nearest-rank p99 and p99.9.
* **Closed loop.** Run 256 histories per cell from seed 8,000,000.
  Require zero misses on every delivered nadir sample, including on
  missing fixes, and on diagnostic left limits at 240, 300 and 360 s.
  Also run each cell's worst reached seed per component, deduplicated
  within cell, under the same hard screens. Keep them outside nominal
  availability. Require a two-sided 95% Wilson lower endpoint ≥ 0.95
  per nominal block (z ≈ 1.959964). Count acquisition losses and failed
  containment in the denominator. Empty or always-defer fails.
* **Containment.** Retain the [moving evidence](moving_nadir.md) and
  independent resource, timing, knowledge, keep-out and wheel checks.
  Require continuous relative tracking within E and absolute pointing
  error below 50,000 µdeg through collection. Zero unresolved intervals
  and zero permissive differences. Report settling and saturation separately.
* **Replay.** Exact standalone, local and two loopback worker results
  including all original recordings. Deny network and fixture reads in
  disconnected playback. Under Linux x86-64 require identical representative
  bytes on identical prepared inputs, exact discrete outcomes and continuous
  summaries within 1e−9 absolute plus 1e−10 relative. Limit new fixtures to
  20 KB. Independent regeneration of full-force truth has its own tolerances.

Go requires every cell and all replay, containment and resource checks.
Otherwise report passing cells and their intersection without retuning.
Defer combined estimation, additional force data, broader plants, recovery,
jump allowances across joins and hardware timing.

### Host budgets

| Item | Budget |
|---|---|
| G-L walk | ≤ fixed baseline + 500 ns/tick, seven alternating warmed medians, fixed, K0-L, G-L in one executable |
| Assessment preflight, timed alone | ≤ 5 µs |
| Whole assessment/correction tick | ≤ 20 µs, worst samples reported |
| Walk allocations | 0 |
| Mutable state + scratch (single associated workspace) | ≤ 16 KiB, excluding the immutable field table |
| Field table | ≤ 8 KiB |
| Navigation partitions (persistent / scratch / stack) | 1024 B / 4096 B / 2 KiB, closed-link audit preserved |
| Each hot-walk release frame | ≤ 8 KiB |
| Whole-step stack on the linked host build | ≤ 8 KiB, cold decode, construction, host serialization reported separately |
| Input row / output row | ≤ 512 B / ≤ 2,048 B |

Report query, prorated minute predict/correct, guidance and evidence separately, and the navigation share per second
against the review's informational 200 ns figure (not a gate). Report Monte Carlo cost per seed. If a budget fails,
refactor and repeat the measurement.

## Results and decision

**Go for this host experiment only.** All 64 cells passed. The closest
was white (5 m, .05 m/s) on A with **29 misses in 16,384**, against 32
allowed. Its one-sided upper limit was **2.399 per thousand**, above the
empirical threshold. This gives no population guarantee. Keep the baseline,
supplied attitude and shadow-only authority.

### Acquisition and delivered references

G accepted both the 60 and 120 s fixes in all 1,048,576 paired attempts,
matching the [force study’s full acquisition availability](../../orbital_estimation/docs/force_fidelity.md#paired-receiver-results).
All attempts reached acquisition and 339 missed the rate screen alone. Each entry below counts failed histories out of
16,384 for the larger paired scale. The other nine receiver points
had zero on every arc. All 16 points passed across arcs.

| Fraction | Time (s) | A | B | C | D |
| --- | ---: | ---: | ---: | ---: | ---: |
| White | – | 29 | 16 | 11 | 19 |
| .5 | 60 | 27 | 19 | 14 | 25 |
| .5 | 300 | 9 | 11 | 6 | 15 |
| .5 | 900 | 8 | 5 | 9 | 9 |
| .9 | 60 | 27 | 19 | 11 | 27 |
| .9 | 300 | 6 | 4 | 1 | 5 |
| .9 | 900 | 1 | 3 | 0 | 3 |

First miss in grid order was seed 7001958 on A white at 1.069985 µdeg/s.
Worst was 7011203 on A at .5 and 60 s, 1.342518 µdeg/s. All 16,384
nominal closed loops deferred at 300 s and executed at 360 s, giving
256/256 and a Wilson lower endpoint of 0.985216 in every block. Two
nominal acquisition predictions missed on B and C white (8000075 and
8000200). Among 192 worst-component selections, 173 distinct cell and
seed pairs (57 distinct seeds) all executed. There were 43 left-limit
acquisition misses in that selected set. None of these diagnostic misses
reached control. Both prior acceptances were checked before correction.

Peaks in µdeg and successive time derivatives follow. Each acquisition
right limit is included in delivered rows.

| Set | Side | Rows | Rotation | Rate | Acceleration |
| --- | --- | ---: | ---: | ---: | ---: |
| Nominal | Acquisition left | 16,384 | 1012.568 | 1.064750 | .002279 |
| Nominal | Delivered | 3,129,344 | 744.354 | .906478 | .001821 |
| Nominal | Later left | 49,152 | 742.457 | .899601 | .001825 |
| Selected | Acquisition left | 173 | 1125.373 | 1.342518 | .003037 |
| Selected | Delivered | 33,043 | 763.188 | .956182 | .001997 |
| Selected | Later left | 519 | 763.208 | .956239 | .001997 |

All 17 representative cases replayed. Missing 180 and 300 s delivered
the same PV bits after refresh, met both jump limits and executed.
The 0.1% GM challenge refused at zero. Five subsequent innovation gates
also caused expiry and inhibition at 360 s. The intervening cone test
failed clearance at 365 s despite clear integer rays. All refusals
remained latched. No permissive differences or unresolved intervals.

### Continuous checks

Arc C reaches 7,178.14 km. For the field plan extend the runtime radius
ceiling to 7,290 km, keeping the other [domain limits](moving_nadir.md).
One second of travel below 8.3 km, acceleration below .01 km/s² and
basis rotation below .0014 rad fits the padded box r = 6,600–7,300 km,
b = 7–8.2 km/s, |u| ≤ .2 km/s and speed below 8.3 km/s. For the fitted
quadratic use the greater endpoint derivative norm (affine derivative)
and midpoint norm plus 30 times that bound. Refuse above 1e−8 km/s³
or 1e−6 km/s² respectively. With K < 2.2e−9 s⁻², only the vertical J₂
term projects off radial. Thus |a_T| and |a_N| are below 3.32e−5 km/s²
and |j_N| ≤ 2K(8.3 + 5 × .2) + 1e−8 < 5.1e−8 km/s³.
Using [the guidance equations](../native/observation/src/guidance.rs),
|p| < 4.75e−6, q < .001243 and |b′| < .000282 in km and seconds.
This gives |ω| < .0014 rad/s and |p′| + |q′| < 5.1 µdeg/s², inside
the 10 µdeg/s² allowance.

The independent 1/8 s RK4 restarts use J₂ plus the committed residual
at each stage through the pre-join endpoint. Angle and rate resets stayed
below .003492 µdeg and .0000004 µdeg/s against allowances of one each.
Bisect relative-error intervals to depth 12 if needed. Enclose absolute
pointing each second by initial error plus relative speed times duration
plus half the squared duration times the sum of plant acceleration,
10 µdeg/s² for truth and 1 µdeg/s² padding. Check truth using the padded
velocity stencils at strides one and two and cubic Hermite interpolation
of velocity and position at eighth seconds (see [NAIF SPK](https://naif.jpl.nasa.gov/pub/naif/toolkit_docs/C/req/spk.html)).
Peak acceleration was 1.115 µdeg/s² rounded up. Interpolated stride
differences were below 2.8e−8 µdeg/s². This is an empirical check of the
truth cap on these arcs.

The prior-only +X cone check had minimum chord .2542 on C. Across
2,654,208 nominal and 28,026 selected containment checks, relative and
absolute errors stayed below 531 and 627 µdeg. Minimum physical clearance
margin exceeded .0669 rad. Peak sampled Motion and nadir tracking errors
were 187 and 1,586 µdeg rounded up. All settled by 180 s. No clips or
stops, with more than .011854 N m torque and .118550 N m s momentum
margin. Maximum knowledge error was below 40 µdeg. Accepted jumps reached
897 µdeg and .989 µdeg/s rounded up. Keep collections spanning an update
unknown pending an innovation bound and continuous clearance proof.

### Whole-consumer cost and replay

M1 Pro arm64, Rust 1.101 release. Seven alternating warmed medians over
1,000 walks on the B correlated recording measured 380.50–380.95 ns/tick
for G, 324.91–325.58 for K0 late and 128.71–129.27 for fixed. Before the
change, fixed and K0 late measured 126.12–133.20 and 343.55–343.78.
Use within-executable comparisons. Borrowing each returned sample in
place removed two copies and cut the field playback loop's frame from
4,432 to 2,240 B.

The 360 s tick including correction, guidance, preflight, control and
shadow assessment measured **7.916–7.917 µs median, 22.833 µs maximum**.
Two of 896 samples exceeded 20 µs (21.500 and 22.833). The earlier
layout also had two (22.292 and 49.667). The warmed median screen
passes. A hard deadline is unsupported. These individual samples lacked
process counters. Repeating the identical assessment with counters
under simultaneous emulation gave 44/896 over 20 µs, maximum 45.666 µs.
Two showed involuntary switches and none had page faults. After the
load ended, the first 25 of 896 exceeded 20 µs, maximum 33.333 µs,
without switches or faults. The next 896 had none, maximum 9.875 µs.
No causal attribution. Use the instrumented probe below for further
measurements, including user and system CPU time on each miss.

Preflight alone took 2.625 µs. Mixed queries took 152.78–153.48 ns,
or 240.97–241.67 ns with checked guidance. Prediction and correction
took 3.167 and 4.708–4.709 µs (53 and 79 ns/s rounded up). Timing the
minute of queries and correction together gave **233.33 ns/s**, above
the 200 ns comparison. The registered budget covers the complete walk.
The initial grid's median per-cell mean cost per attempt was 22.70 µs
for acquisition and 593.09 µs for a full scored history.

Zero walk allocations. G uses 984 B persistent and 4,080 B scratch,
with 5,016 B immutable field. Walk storage was 6,632 B including that
workspace and 10,552 B with caller buffers. Rows are 309 B input and
at most 931 B output. The closed abort/LTO navigation audit gave
1,824 B stack, leaving 224 B stack and 16 B scratch. On the linked replay
build, summing whole frames from step through evidence, checked guidance,
sample, nadir and product gave 4,144 B, or 6,384 B with the playback
loop. This counts application frames, excluding panic handling and
system memory primitives. Cold host frames were 24,240 B in replay
including decoding, 8,240 B in field walk construction and 128 B in
row serialization. Do not put host decoding on a constrained stack.

Standalone, local and two loopback workers agreed on all recordings.
File and Port playback also passed with fixture reads and network denied.
The 4,128 B prepared subset and 2,261 B of hashes suffice for the new
recordings. Linux x86-64 Rust 1.100 reproduced the same bytes. All grid
discrete results matched on identical prepared inputs. Maximum continuous
difference was below 2.28e−13. Existing fixtures were unchanged.

Keep the [higher-degree and Earth orientation checks](../../../docs/feature_set/shared_rust_gnc_navigation_review.md#orbit-navigation),
independent receiver calibration and broader plant tests open.
Require a separate positive attitude study and review before combined
replay. No command, deployment or hardware claim follows.

## Reproduction

From the repository root, use the [force study commands](../../orbital_estimation/docs/force_fidelity.md)
to populate a temporary directory with the receiver and terms files.
Set `dir` to that directory. Compare prepared bytes before scoring.
Use identical prepared inputs across builds. For an independently
regenerated trajectory compare under the receiver study tolerances
before intentionally refreshing the packed subset and digest pairs.

```sh
bench=packages/orbital_bench/dev
obs=packages/orbital_bench/native/observation
python3 "$bench/field_inputs.py" "$dir" "$dir/field.bin"
cmp "$dir/field.bin" "$obs/fixtures/field.bin"
cargo build --release --locked --offline -p orbital_bench_observation
bin=target/release/observation_record
"$bin" nadir "$dir"
"$bin" field "$dir" >"$dir/results"
python3 "$bench/field_stack.py" target/release/orbital_bench_observation
(cd packages/orbital_estimation/native/navigation && python3 dev/audit.py)
NADIR_INPUT="$dir/nadir-0.in" cargo test --release --locked --offline -p orbital_bench_observation --features recording-latency --test nadir_cost
"$bin" field-latency "$dir/nadir-17.in"
tools/test --jobs 1 --only-changed orbital_bench -- --include integration test/observation_replay_test.exs
```

The optional last argument to `field` selects slice 0–7 for emulation,
eight consecutive cells each. The first 21 lines are shared controls.
Each cell prints its index and receiver parameters (m, cm/s, tenths,
seconds), failures, reached, refused, misses, Wilson upper and pass,
then rotation, rate and acceleration RMS with p99, p99.9 and maxima
paired with seeds. The nominal and selected summaries separate delivered
and later left limits from acquisition diagnostics. The final result
per cell includes availability lower, both hard checks and joint pass.
Timing goes to stderr. Stack inspection requires arm64 Darwin. The
latency probe prints wall ns, user and system µs, minor and major faults,
voluntary and involuntary switches, allocation calls and bytes.
