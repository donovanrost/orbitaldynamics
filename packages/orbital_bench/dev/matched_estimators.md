# Matched estimation and tracking on the identity hold

The [independent verification study](tracker_verification.md#results-and-decision)
bounded a stable hold but found silent failures after calibration. Keep
the supplied estimate.

## Registration before scoring

Use the [recorded sensor experiment](estimator_observation.md) and its
registration, including the 5I plant, Hamilton convention, timing, hard
validity checks, control and shadow-only authority. Only synthesis and
independent evaluation see truth. No orbit-derived attitude, isolation,
controller change or adoption. Compare both tracking calculations on one
history per sensor design, seed and monitor setting.

The consumer needs true principal attitude error strictly below 50,000 µdeg
throughout the ten-second collection. Retain the experimental 15,000 µdeg
knowledge grant (30% of the ceiling), leaving at least 35,000 for estimated
separation and motion at the grant limit. Keep the supplied baseline separate.
Test whether reducing the dominant roll terms suffices and then whether
reducing rate noise buys enough motion headroom.

### Frozen inputs

| Design | Tracker cross/roll temporal σ, alignment, spatial (arcsec) | ARW °/√h, instability °/h, walk (°/h)/√h |
|---|---|---|
| R | 5.8/38.4, 3.48/23.04, 2.61/17.28 | .0397, .3, .3 |
| S | 1.2/.8, .72/.48, .54/.36 | .0397, .3, .3 |
| L | same as S | .005, .03, .03 |

Use paired entries in the [survey](https://www.nasa.gov/smallsat-institute/sst-soa/guidance-navigation-and-control/),
table 5-5 (1.5/1 arcsec) and table 5-9 (first variant of the 0.42 kg
single-axis gyro, three simulated axes). Mixed confidence conventions
do not establish hardware performance. Keep the synthetic 80/48/36%
partition of total accuracy, with independent temporal draws and fixed
alignment and field errors per run. Treat spatial error as bias on this
hold per [sensor error terminology](https://ecss.nl/wp-content/uploads/standards/ecss-e/ECSS-E-ST-60-20C31July2008.pdf)
§5.5.2.2. R and S inherit a synthetic gyro stress. Walk changes bias by
one instability scale in an hour RMS. Keep 100 ppm scale, 1 µrad/s
quantization, .05 rad/s saturation and 1 ms gyro lag. Tracker period 1 s,
delay .3 s, omit samples 360–361 so deliveries 361–362 are actually lost.

R retains original tuning and allowances. For S and L use diagonal
temporal variances and nominal ARW, even under mismatch. For both filter
and forecast use effective one-second bias walk
u = √((walk/60)² + 2 instability²/100) in °/h, converting to µdeg/s.
The second variance bounds the one-step stationary increment variance
2σ²(1−exp(−1/100)) of the simulated colored bias. Diffusion neglects
mean reversion. Keep the linear colored allowance too. M3 uses the
design's white noise, suppresses on alarm and never selects a unit.
Keep 12 s age, two fixes, innovation gate and 15,000 radius cutoff.

### Knowledge and motion

All comparison quantities below use µdeg and seconds. Use the prior
3.77 covariance radii (three-axis, pointwise only, no joint probability).
For S/L, k is current angle radius plus B = 2172/1889. Add the norm
of (1.26,1.26,.84) arcsec, .01 rad/s × 1 ms and one second of U,
rounding the sum up. U charges .01 rad/s × 100 ppm, √3 half steps,
3.77 times instability and .011 rad/s² × 1 ms as in the original
acquisition model. Round U up to 1052/769 for prediction. Keep k even
when settled. The estimate is valid only now. Use the prior conditional
D(j) and rate radius Rv with these noise terms. D expires at the next fix
or discontinuity. At hold j use K = max(D(j), 15000+B) for later valid
fixes. Rv is a statistical assumption through the window, including
after corrections. Check it independently.

T0 uses the [original recurrence](observation.md#tracking-evidence).
T1 starts at the same X = e+k and W = measured speed + Rv, V = W.
For zero total momentum and no disturbance the gyroscopic term vanishes.
The sum of measured wheel momenta projected on body axes is −5v plus
feedback error. For true body rate v, rate error δ, fraction h of a hold
and diagonal mean gain G in [0,1] (average the two Z gains), rate becomes

    (I − .16hG)v + hG[pose − .16δ − δ×v + (v+δ)×feedback_error/5].

Limits, loss, stops and suppression can attenuate independently. The
first term has norm at most V. Bound pose by .01(X+K) via 2 sin(θ/2) ≤ θ.
Allow 3 µdeg/s for projected feedback error divided by five, covering
two opposite 1e−7 N m s biases even without cancellation. Use a lower
bound on µdeg/radian in denominators. Ceil each term separately.

    A_j = .01(X+K) + .16 Rv + Rv V / 57295779 + 3(V+Rv) / 57295779 + 1
    X' = X + V + ceil(A_j/2)
    V' = V + A_j

Monotonicity gives speed ≤ W + A₉ t throughout, so retain the exact
shadow test E = e+k+10W+50A₉ < 50000. Arithmetic overflow gives unknown.
The extra unit is for roundoff. Neither calculation reads future inputs.

For S/L try U = 432/149 for Rv and D only, charging lag at 10000 µdeg/s².
Require previous absolute limited wheel torque sum divided by five ≤ 10000
in angular units. Require T1 W ≤ 5000, Rv ≤ W, W+10A₉ ≤ 10000,
final X ≤ 50000 and all K ≤ 50000. Under these hypotheses absolute
command acceleration is bounded by .01(50000+50000)+.26(10000+5000)+1
= 4901, so the next delayed sample remains inside the assumed domain by
induction. A speed growth bound alone would not imply this. Otherwise
recompute with acquisition U. Use identical forecasts for T0 and T1.

### Analytic expectations

Use the [scalar prediction](estimator_observation.md#what-blocked-execution)
with 357 updates then one prediction, e = 2000 and measured speed 1.6
times white σ rounded up. Roll radii S/L 2645/576, cross 2774/690,
white floors 2494/314. Cross dominates. S falls back to acquisition U.
L should pass T1 at this point, with fallback E = 51899 if unsettled.

| Design | k | Rv | W | T0 A | T0 E | T1 A | T1 E |
|---|---:|---:|---:|---:|---:|---:|---:|
| S | 4946 | 3889 | 4948 | 25738 | 1343326 | 1816 | 147226 |
| L | 2579 | 503 | 637 | 5066 | 264249 | 491 | 35499 |

### Screens and cost

Run seeds 0–255 in both monitoring arms. Inherit the [stress grid and
gates](estimator_observation.md#scoring-and-decision), including corners,
all ten step cases and adjacent brackets without interpolation. Replace
duplicate low points with the old nominal, include walk 0/.03/.3/3 for L.
Rerun the original grid separately. Add fresh loss 361–370, delayed loss
360–369, independent wheel gains (0,.5,1,.25) and all zero from 360 to
370, and filter and monitor reset just before tick 300 with pending fix
rejected. Preserve plant and orbit. Check total momentum drift ≤ 1e−10
N m s, feedback cancellation and gains. Report initial acquisition,
reset, return, alarms, false suppression, valid fault exposure, errors and
conditional drift separately. Compare valid holds to K and Rv. Report
sampled maxima of speed/W, speed/(W+At) and angle/E separately from
continuous eight-substep checks with depth-12 bisection in both windows.

Require two-sided 95% Wilson lower ≥ .95 for nominal APE, coverage,
knowledge and tracking admission and execution among independently
eligible runs. Empty or universal deferral fails. Pooled valid AKE
miss fraction ≤ .003 against both k and grant. Require comparable
nominal and dropout drift with zero misses. Report fault drift separately.
Require zero continuous angle or speed misses, unresolved intervals,
hard validity failures or permissive differences across stresses and
faults. Preserve failed seeds. A matched paired design must pass all
screens for review. Passing changes no authority.

Exact replay every run. Compare the original report at seven decimals
and exact discrete counts. Require identical representative bytes and
discrete results on Linux x86-64, ratios within one part per million
absolute. Replay S/L seed zero nominal, late primary onset and reset,
both monitor settings, standalone, locally and on two loopback workers.
Keep only hashes. Inherit the original seven alternating warmed release
budgets including filter 250/500/1000 ns, pairing +50 ns, walk baseline
+1000 ns/tick, zero allocations, 1536 B state, 16 KiB inclusive, 8 KiB
individual frames and 512/2048 B rows. T1 evidence ≤ 2 µs, ≤ 1 KiB frame,
no tables. Report assessment peaks and linked stack beside the moving
consumer's 6384 B and 8 KiB whole-step screen for information only.

## Results and decision

**No-go for replacing the supplied estimate. Keep combined replay on hold.**
The limiting term is an unobservable fixed tracker alignment or spatial
error beyond the declared allowance. Only L with T1 recovered useful
nominal availability. It recommended execution in all 512 paired runs
at the two high fixed-error points despite knowledge outside the grant.
T0 always deferred at nominal. S was limited by the white rate term
even with T1. Keep the shadow evaluator unchanged.

### Availability and limiting terms

The 69,632 histories give 139,264 comparisons across 136 design/cell
pairs, 256 seeds and two monitor settings. Both monitor settings agreed
on nominal availability. The table gives paired medians at 360 s in µdeg.
Each column is summarized separately. The execute column uses independent
eligibility (true knowledge and continuous pointing plus the fixed plan
and resource facts), regardless of filter health.

| Design | k | e+k | 10W | 50A | E | Eligible executes |
|---|---:|---:|---:|---:|---:|---:|
| R T0 | 23540 | 27652 | 48065 | 1407375 | 1483642 | 0/244 |
| R T1 | 23540 | 27652 | 48065 | 114275 | 190227.5 | 0/244 |
| S T0 | 4946 | 8401.5 | 49615 | 1301175 | 1360349 | 0/256 |
| S T1 | 4946 | 8401.5 | 49615 | 92300 | 151012.5 | 0/256 |
| L T0 | 2579 | 3067 | 6450 | 247600 | 257249 | 0/256 |
| L T1 | 2579 | 3067 | 6450 | 23500 | 33041.5 | 256/256 |

All designs met true nominal pointing in 256/256. Wilson intervals for
the three execute fractions are 0–1.55%, 0–1.48% and 98.52–100%.
R failed knowledge alone. S met knowledge but its white rate term alone
adds about 2494 µdeg/s to Rv = 3889, charged in W and at .16 in each T1
growth step. S always fell back to acquisition U. L used settled Rv = 503
in all nominal assessments at 360 s. The analytic k and Rv predictions
matched. The actual initial separation and rate varied by draw.

At 360 s the medians of sampled maximum speed/W, speed/(W+At) and angle/E
were .0975/.0645/.0261 for S T1 and .1013/.0647/.0204 for L T1.
The respective maxima were .1859/.1588/.0592 and .1961/.1476/.0520.
These ratios show room to study white-noise propagation. They do not
establish a smaller allowance. T0 always deferred in the matched arms
at nominal and at both fixed-error mismatches.

Paired S/L nominal AKE exceeded neither k nor grant in 94,186/94,190
valid samples respectively. No angle or speed miss in 5,120 holds each.
All 5,116/5,119 valid controlled holds met Rv and K, including after
fixes. Invalid holds applied zero torque. There were no nominal alarms.
L also executed 256/256 with partial and complete drive loss separately
and had zero containment misses in both cells. S deferred throughout
both. No unresolved intervals, hard validity failures, momentum,
feedback or wheel-gain violations occurred in the study.

### Fixed tracker errors

Each row varies one cross/roll pair in arcseconds. The values are paired
360 s counts and medians. Margins are k minus the outward-rounded true
AKE. Neither tracking calculation changes the estimate. Each S and L
row has 256 valid estimates and 256 physical pointing passes.

| Error | S median AKE / margin | S above k | L median AKE / margin | L above k | L T1 permissive / executes |
|---|---:|---:|---:|---:|---:|
| Matched | 1143.5 / 3802.5 | 0 | 452 / 2127 | 0 | 0/256 |
| Alignment 3.48/23.04 | 6606 / −1660 | 255 | 6538.5 / −3959.5 | 256 | 0/256 |
| Alignment 34.56/103.68 | 31866.5 / −26920.5 | 256 | 31833.5 / −29254.5 | 256 | 256/256 |
| Spatial 2.61/17.28 | 4986 / −40 | 136 | 4939 / −2360 | 256 | 0/256 |
| Spatial 25.92/77.76 | 23888 / −18942 | 256 | 23897 / −21318 | 256 | 256/256 |

Containment already broke between matched and the old nominal fixed
errors. Paired L T1 missed the angle envelope on 1,565 and 1,093 of
5,120 holds at the intermediate alignment and spatial points. At high
errors the counts were 5,120 and 4,485. The permissive crossing lies
between the intermediate and high points for each. Seed zero at the
high points had AKE 31,985 and 24,041 against k = 2,579. Both monitor
settings gave the same permissive counts. All other pairs deferred
at the high points. T1 exposes the consequence of relying on k.

On this hold a constant tracker rotation looks like a true attitude
offset. Rate differencing cannot observe it. Repeated updates shrink
covariance around a biased solution. The fixed part of B covers only
about 547 µdeg. Both high errors are outside the declared allowance
basis and still fail the registered gate. Require independently verified
alignment and field residuals and test their boundaries before another
review. A second independent attitude reference could also test for bias.

As a diagnostic, retain only cells with fixed error amplitudes within
the matched allocation, including other mismatches and gyro faults.
Paired L T1 had zero permissive differences in 7,469 executes among
10,240 runs, but 2,562 angle and 2,560 speed misses in 164,860 assessed
holds. S T1 had no executes in 9,984 runs and 2,564 angle and 2,560 speed
misses in 167,370 holds. Common faults account for all but two and four
angle misses respectively. The rest were at the old nominal temporal
noise. In L, high instability, walk and quantization produced 196, 11
and 226 Rv misses in 3,454, 4,962 and 4,000 valid holds. Treat this
statistical input as conditional even when the physical screen passes.
The adverse corner and high-noise corner provided no valid L paired
samples. At the old nominal ARW, L paired had 46,969 alarms and only
two valid 360 s assessments. Empty exposure gives no evidence.

### Acquisition, drift and fault exposure

Nominal first validity and active control were both at 3 s for every
paired S and L run. Reset discarded the pending pre-reset fix, suppressed
the 300 s assessment and restored both at 302 s in every run. L T1
executed 256/256 after reset. No conditional drift misses for S or L
paired in 512 nominal, 2,560 fresh dropout or 2,560 delayed dropout
comparisons each. Median D at 0/5/10 s was 4946/17480/26774 for S
and 2579/4221/5453 for L. This projection grants no validity.

At both onsets the 1,000 µrad/s primary and secondary steps alarmed
immediately in every paired run, including delayed primary return.
They exposed no valid gap seconds. Secondary faults suppressed 5,120
healthy primary seconds per onset, 3,072 more than without M3.
Unmonitored primary steps exposed 3,072 valid seconds, all outside k
and grant. The small step alarmed in all paired runs with p95 delay
2 ticks for S and zero for L. S exposed 90/119 valid seconds at
226/350 s, including 74/94 above k and 5/15 above grant. L exposed none.

Common steps never alarmed. Each design exposed twelve valid seconds
per run, all above grant. At late onset both S and L missed D on all
2,304 comparable coasts, and missed angle and speed on every one of
the 2,560 collection holds. Median true AKE was 630,337.5 against
3,211 reported in L. Both deferred. At early onset paired S and L
p95 return to validity and control took two ticks for primary,
secondary and small steps, four for delayed and common steps, counting
the first post-gap epoch as one. Unmonitored primary and delayed
returns took four and six ticks. Late returns were censored. Require an
independently trusted rate or motion check before testing isolation.

### Reproduction and replay

Run from the repository root. The recorder takes no network or truth
input for replay. Its matched mode writes a whitespace table to stdout
or, with a directory argument, only twelve temporary recording pairs.
The [summary](estimator_summary.py) reports each cell and all adjacent
changes. The minus suffix denotes the alternate lower grid point, which
is the *old nominal* when the matched design already uses the low point.
The summary orders these by physical value. A missing denominator
prints as unavailable. Return 999 means censored. Sampled ratios are
encoded in millionths. Keep the table for individual seeds and first
miss times. MATCHED_SLICE from 0 to 7 selects a block of 32 seeds for
emulation. Reassemble by design, cell, seed, monitor and tracking.

```sh
cargo build --release --locked --offline -p orbital_bench_observation
dir=$(mktemp -d)
bin=target/release/observation_record
"$bin" estimate > "$dir/reference"
"$bin" matched > "$dir/grid"
python3 packages/orbital_bench/dev/estimator_summary.py < "$dir/grid"
"$bin" matched "$dir"
tools/test --jobs 1 --only-changed orbital_bench -- --include integration test/observation_replay_test.exs
cargo test --release --locked --offline -p orbital_attitude_control --test closed_loop filter_cost -- --ignored --nocapture
for arm in S L; do
  SENSOR_INPUT="$dir/matched-$arm-nominal-1.in" OBSERVATION_TIME=1 cargo test --release --locked --offline -p orbital_bench_observation --test observation_cost
done
python3 packages/orbital_bench/dev/field_stack.py target/release/orbital_bench_observation matched
```

In the sensor header the byte after the pairing flag selects original,
isotropic, S or L in bits 0–1. Bit 2 requests T1 and bit 3 resets at
300 s. Reject higher bits and extensions of the isotropic reference.
Each history is replayed with both comparisons. T0 is independently
reconstructed by changing only the speed fields and reevaluating the
same shadow frame. Keep the [digest manifest](../native/observation/fixtures/matched.sha256)
for the twelve T1 cases. The old report reproduced byte for byte,
including all 22,016 runs. No prior fixtures changed.

**Post-registration correction.** The general caller can use cached
wheel momentum. T1 needs current feedback to cancel the gyroscopic
term. Suppress control and mark pointing unknown on missing or stale
wheel feedback in T1 and both matched sensor profiles. The targeted
test covers both cases. All scored recordings already supplied current
feedback. The correction does not modify any allowance or gate. All 139,264
comparison rows and 24 representative files matched exactly before
and after the guard. The original Linux x86-64 Rust 1.100 sweep on
identical inputs also matched every row and representative byte.
Standalone, local and both loopback workers matched all twelve cases.

### Host cost and limits

On arm64 with Rust 1.101 release the first comparison gave 593.22
versus 683.74 ns/tick on the original paired tape. Seven alternating
runs per binary, each taking the median of seven warmed medians,
confirmed 598.72 versus 686.54 with supplied 142.41 versus 142.30.
Using the old timing harness still gave 682.67. Removing the previous
command copy or the current feedback check in isolated probes left
678.80 or 684.64. Neither explains the regression.

Release disassembly showed six calls to an array drain helper in the
previously unrolled covariance product. Indexing both input matrices
with array construction removed the nested consuming maps. The same
scalar dot products retain their multiply and addition order. Changing
only the inner map gave 683.74 ns/tick. With both indexed, repeating
the alternating comparison on the original tape gave **596.02 before
and 592.32 after**, within 1%. S/L took 592.65/593.22 against 142.30
supplied. These figures apply to this host and build only.

| Seven warmed medians (ns) | Propagate | Update | Two-tick replay |
|---|---:|---:|---:|
| Before indexing | 155.32 | 425.30 | 597.78 |
| Before, with M3 | 182.37 | 445.18 | 616.68 |
| Indexed | 127.83 | 297.63 | 455.47 |
| Indexed, with M3 | 163.31 | 333.37 | 494.54 |

T0/T1 evidence alone took 127.62/134.12 ns for S and 130.22/134.12 ns
for L in batches of 32. Across 1,400 complete assessment steps per
design (including minute correction, excluding frame setup), S median/max
was 2,375/19,916 ns and L 2,458/8,792 ns. No deadline inference.

No walk or evidence allocations. Filter and pair occupy 1,272 B,
inclusive working storage 7,960 B. Row formats remain 262/1,014 B
maximum. Linked arm64 inspection counts complete application frames
excluding panic paths and system memory primitives. The largest
individual sensor replay frame is 7,440 B. T1 evidence uses a 128 B
frame and 240 B linked. Moving reset and assessment preparation out
of the ordinary step reduced the longest linked candidate path from
7,648 to 6,032 B. Indexing reduced this to 5,888 B, including 3,440 B for monitored filter update.
Evidence and filter calls are sequential. Adding the host playback
loop's 4,960 B gives 10,848 B, above the moving consumer's 8 KiB
whole-step screen (6,384 B measured there). Separate playback buffers
from the stack and measure the actual combined path before reconsidering
integration. No moving reference or combined stack was tested here.

After indexing, all 308 non-timing scientific rows from the six
[determination trials](../../orbital_attitude/docs/attitude_estimation.md#host-cost-and-reproduction),
the original sensor report and the 139,264 matched rows reproduced
exactly on the host. The scalar-order unit test compares individual
matrix entries by their binary64 bits.
