# Estimator in a recorded identity hold

The [matched follow-up](matched_estimators.md#results-and-decision)
recovered nominal availability but exposed permissive recommendations
under fixed tracker error. Keep the supplied estimate.

## Registration before scoring

Host experiment only. Preserve the [baseline](observation.md), including its
50 µdeg supplied error and 100 µdeg grant. Give the candidate its own grant,
table and slot with a 15,000 µdeg knowledge ceiling. Only the simulator and
independent scorer see truth. Replay runs the [filter](../../orbital_attitude/docs/attitude_estimation.md)
from stamped sensors, then control and shadow. No recommendation has effects.
**Prediction** — even a stationary nominal observation will always defer.
For example with e = k = 3,000 µdeg and measured speed and rate allowance
both 10 µdeg/s, using even a constant future k gives 53,850 µdeg over ten
holds. The strict ceiling is 50,000.

### Sensor assumptions

Use [survey](https://www.nasa.gov/wp-content/uploads/2025/02/5-soa-gnc-2024.pdf)
tables 5-5 and 5-9 and §5.2.5. For each tracker column take one scalar per
populated row, larger of two axes, convert degrees to arcseconds, retain the
mixed one and three sigma conventions. Cross has 30 entries, central pair
7 and 7.5, roll has 29, middle 48. Treating these as one sigma is a stress
interpretation. No device or population inference. Use
[tracker terminology](https://ecss.nl/wp-content/uploads/2019/05/ECSS-E-ST-60-20C_Rev.2%2815May2019%29.pdf)
§3.2.8 and Annex B and IEEE 952 gyro terms.

| Quantity | Low | Nominal | High | Basis |
|---|---:|---:|---:|---|
| Cross X,Y total, arcsec | 1.5 | 7.25 | 72 | Survey range and median |
| Roll Z total, arcsec | 1 | 48 | 216 | Survey range and median |
| Temporal σ, cross / roll arcsec | 1.2 / .8 | 5.8 / 38.4 | 57.6 / 172.8 | Stress, 80% of totals |
| Alignment bias, cross / roll arcsec | .72 / .48 | 3.48 / 23.04 | 34.56 / 103.68 | Stress, 48% |
| Low frequency spatial, cross / roll arcsec | .54 / .36 | 2.61 / 17.28 | 25.92 / 77.76 | Stress, 36% |
| Tracker period s | 1 | 1 | 4 | Stress, grid decimation from several Hz |
| Tracker latency s | 0 | .3 | 1.5 | Stress, current and prior delayed trials |
| Lost tracker seconds from 361 | 0 | 2 | 10 | Stress, short and full collection gaps |
| Gyro angle random walk °/√h | .005 | .0397 | .17 | Survey span, prior study 21% along interval |
| Bias instability °/h | .03 | .3 | 3 | Survey examples and geometric midpoint |
| Rate random walk (°/h)/√h | 0 | .3 | 3 | Stress, one hour change at instability scale |
| Scale ppm | 0 | 100 | 1000 | Stress, at .01 rad/s gives 0, 1, 10 µrad/s near prior bias |
| Quantization step µrad/s | 0 | 1 | 10 | Stress, below to near white σ |
| Saturation per axis rad/s | .001 | .05 | .1 | Stress, challenge acquisition, prior range and twice it |
| Gyro latency ms | 0 | 1 | 10 | Stress, 0 to 1% of hold |

Tracker frame coincides with body, Z boresight. Independent random signs
for fixed bias and fixed field error per axis and run, independent Gaussian
temporal draws. Fractions give unit root sum square. Spatial error acts as
bias on an inertial hold. Right multiply by normalized [1,v/2]. Decimate at
integer multiples, omit by sample time and deliver on the first tick at or
after arrival. Two independent gyros have Gaussian initial bias σ 10 µrad/s,
independent midpoint and endpoint white draws (ARW / 60 in °/s for the
one-second propagation reading), random signed scale per axis, nearest
quantization and invalid saturation. Per second add an independent Gaussian
bias increment with σ = RRW / 60 in °/h. Approximate flicker with stationary
Gaussian first-order Markov bias at the instability amplitude, e-folding
100 s between gap and run scales. Hold bias for both readings. No exact
flicker or filter coverage claim. Use actual plant rates at tick minus L
and half a second earlier. Deliver at tick. Missing pre-epoch readings are
unavailable. Accept at most 10 ms extra age, use the nominal grid.
Use independent seeded draws across axes and units except injected common
steps. Generate even discarded readings. Keep the baseline orbit and 5I
plant, initial 0.04 rad Z, fixed identity, current wheel readings with
opposite 1e−7 N m s Z biases.

Freeze filter tuning at nominal even at stress levels. Diagonal tracker
variance from temporal terms. Under right local error the bias enters with
negative sign. Add rate walk variance per second times blocks I/3, −I/2,
−I/2, I for the integrated [gyro noise model](https://ntrs.nasa.gov/citations/20190032196)
at zero rate, dropping rotation coupling for this term only. Keep the right
Jacobian for white noise. Keep the existing innovation gate, 12 s maximum
tracker age, two accepted fixes and 15,000 µdeg radius cutoff. Pair test
uses nominal rate noise. No healthy-channel selection.

### Allocation and hand-off

Use [pointing indices](https://ecss.nl/wp-content/uploads/2008/11/ECSS-E-ST-60-10C%2815November2008%29.pdf)
§§3.2, 4.1.3–4.1.4. Vary seeds within each fixed stress cell. Angles are
principal body-to-inertial rotations in µdeg, rates body norms in µdeg/s.
Use 3.77 times the square root of the maximum absolute covariance row sum
for each three-axis block (about 99.74% pointwise for a consistent Gaussian,
no joint confidence). Add correlated allowances linearly. Use nominal
allocations even in mismatched cells. These are statistical screens.

* APE vs identity must stay strictly below 50,000 throughout 360–370 s.
  Require a two-sided 95% Wilson lower endpoint ≥ .95 for the run fraction.
* AKE vs true attitude at decision must be ≤ 15,000. Report k = rounded-up
  attitude radius + B. B includes the norm of (6.09,6.09,40.32) arcsec
  and one second of residual rate U plus .01 rad/s × 1 ms lag. U combines
  .01 rad/s × 100 ppm, √3 half quantization steps, 3.77 × .3 °/h colored
  bias and .011 rad/s² × 1 ms. These are design stresses. The acceleration
  scale covers √6 × .02 / 5 plus .10 × .01. Check valid ticks separately.
* Control separation e vs identity and estimate age zero are known at
  assessment. Validity ends now. For each τ = 0…10 s from that state,
  no new fixes, use D(τ) = k + τ(b + U) + 3.77 √(τv² + τ³u²/3),
  b the bias covariance radius, v white rate σ, u one-second rate walk σ,
  all converted to µdeg and seconds. This conditional AKE index expires
  with the collection and does not predict corrections or grant validity.
* Use rate knowledge R = b + U + 3.77 √(v² + 10u²) for the entire
  window. Initialize X = e+k and W = V = measured speed + R. In the
  [tracking recurrence](observation.md#tracking-evidence) replace 50 by
  max(D(j), 15,000+B) at hold j starting at zero and 10 by R. Round
  allowances upward. Future valid estimates may reach the filter cutoff.
  Invalid holds command zero. Report e+k, 10W and 50 times last growth
  separately. Unknown coverage fails closed, including missing paired
  readings in the paired arm. No deterministic containment claim follows.

### Scoring and decision

Use seeds 0–255, each sensor row varied separately (vary the three tracker
components as cross and roll pairs, totals are context), all benign, all adverse,
and high gyro and tracker noise together at nominal timing. Include the
original isotropic filter and matched white simulation as a separate
reference. Report adjacent pass/fail pairs in table order for every gate,
otherwise no crossing, without interpolation or adaptive extension.
Compare unmonitored and [paired](../../orbital_attitude/docs/gyro_faults.md)
arms on nominal and 20 lost seconds starting at 226 and 350. Use fresh
1 Hz fixes before and after, reversing X steps of 1,000 µrad/s on primary,
secondary or both, primary 100 and primary 1,000 with 1.5 s delayed return.
Measure alarm delay, valid exposure including the twelve-second escape,
healthy suppression, pointing and first valid/active return with censoring.
Include a no-step full-window dropout for D. Preserve the first divergence.

Score both ten-second windows from 300 and 360 at substep endpoints.
Bound unsampled angle by endpoint plus speed times interval plus half
acceleration times interval squared, speed by endpoint plus acceleration
times interval. Use actual applied torque norm / 5 for speed growth.
Refine ambiguous intervals by bisection to depth 12, count unresolved
separately and fail them. Report angle and speed misses against projected
limits, conditional drift misses and AKE above k and 15,000 (pooled valid
fraction ≤ .003, descriptive, plus Wilson at decisions). Report validity,
knowledge and tracking passes and complete eligibility separately. Use
Wilson lower ≥ .95 for decision pass fractions and availability among
independently eligible seeds (empty fails). Require zero hard validity
violations and zero permissive differences in either arm against complete
window, resource, knowledge and true pointing checks. Zero executes means
no permissive opportunity. Compare same-draw closed loops, regenerate
after divergence. Require exact record/replay throughout and standalone,
local and two-worker bytes for seed zero nominal and late primary in both
arms. Check Linux x86-64 fixture regeneration. Keep truth separate.

Require all screens in the paired arm for replacement review including
nonvacuous nominal availability. Passing adopts nothing. Measure seven
alternating warmed release medians, propagation/update/two-tick replay
≤ 250/500/1,000 ns and paired increment ≤ 50 ns each. Compare against
152/405/585 ns before promotion. Paired walk median ≤ baseline + 1,000
ns/tick (prior 137.36), zero walk allocations, estimator and monitor
≤ 1,536 B, inclusive storage ≤ 16 KiB, each release frame ≤ 8 KiB,
wire input/output rows ≤ 512/2,048 B. Host screens only.

### Registered clarifications

No faster benign cadence is representable. Sweep periods 1 (nominal), 2
and 4 s. In table order starting at temporal noise, the coupled points
are as follows. Tracker entries are cross/roll pairs as above.

| Corner | Temporal, alignment, spatial | Period, delay, loss | ARW, instability, walk | Scale, step, saturation, delay |
|---|---|---|---|---|
| Benign | low, low, low | 1, 0, 0 | .005, .03, 0 | 0, 0, .1, 0 |
| Adverse | high, high, high | 4, 1.5, 10 | .17, 3, 3 | 1000, 10, .05, 10 |
| Noise adverse | high, high, high | 1, .3, 2 | .17, 3, 3 | 100, 1, .05, 1 |

The isolated .001 rad/s threshold forces saturation below the expected
acquisition peak (linear second-order response around .0017 rad/s).
It represents no device range. Faults use nominal settings except zero
tracker latency, the replacement 20 s outage, steps and stated return delay.
Count paired alarms and valid samples above .01 rad/s or .011 rad/s²
per cell. Separate coincident knowledge, drift and containment misses
from within-basis misses. Elevated scale, quantization and delay challenge
the allocation. Report nominal and full dropout drift separately.

Malformed or nonfinite observations, old or duplicate fixes, tracker delay
over 2 s, gyro extra age over 10 ms, saturation, wrong clock, pre-epoch
samples, series domain failure or missing paired coverage must invalidate
the candidate, suppress command and mark pointing unknown (at most defer).
A legal coast remains eligible.

## Results and decision

**No-go for replacing the supplied estimate.** All 256 nominal runs in
each arm met the true pointing requirement, yet neither arm recommended
execution in any of 244 eligible runs (95% Wilson 0–1.55%). All 22,016
recordings deferred twice. Zero permissive differences is vacuous in
every cell. There was no permissive opportunity. Keep the supplied
baseline and shadow-only boundary.

### What blocked execution

At 360 s both arms had 256 valid nominal estimates. Median e+k was
27,652 µdeg, 10W was 48,065 and 50A was 1,407,375. These are separate
medians. Even removing the last term would leave little room for speed.
The fixed design already exhausted the knowledge budget. Median k was
23,540 nominal and 23,202 even in the benign corner. The latter had
zero true grant misses. Both use B = 13,077 (about 11,453 for bias and
spatial error) and a settled radius around 10,100–10,500. Varying truth
can affect acceptance history, measured motion and covariance transport,
but leaves the nominal noise model and B unchanged. The failed admissions
therefore describe this design, not a sensor-class limit.

An unscored design calculation illustrates the constraint. At zero
rotation, use the roll angle and bias covariance block, transition rows
(1, −1) and (0, 1), the registered process covariance and a scalar
angle update each second. Start with the tracker variance and bias
prior, apply 357 predict/update pairs and predict once for delivery lag.
The 3.77 radius is 10,463 µdeg at 38.4 arcsec temporal σ, leaving
at most 4,537 for B before outward rounding. Halving that σ gives
7,410 and leaves about 7,590. Even perfect fixes leave one prediction
with at least 3.77 × .0397 × 10⁶ / 60 ≈ 2,495 µdeg of white noise,
above the 1,923 left by B. Revisit both tuning and allowances.

True AKE exceeded 15,000 on 4,770 of 86,504 nominal valid samples
(5.51%). At 300 and 360 s the counts were 17 and 12 of 256 respectively
(95% Wilson 4.19–10.38% and 2.70–8.01%). None exceeded k at either
epoch (0–1.48%) or across pooled valid samples. No nominal projected
angle or speed misses in 5,120 assessed holds per arm. Samples within
a run are correlated. Zero observed misses cannot establish a guarantee.

### Conditional collection hand-off

Median nominal D at elapsed seconds 0 through 10, in µdeg, was
23,540, 27,236, 29,471, 31,465, 33,335, 35,125, 36,859, 38,550,
40,207, 41,837 and 43,443. Use the actual per-assessment vector only
with a valid estimate, until the next fix or discontinuity. It carries
no authority to extend validity. The full-window fresh-start dropout
had 0/2,560 misses per arm. In the nominal two-second loss the pending
360 s fix arrived at 361, ending the no-fix comparison immediately.
The registered nominal comparison was unavailable (zero comparable
samples). A diagnostic added after registration moved the lost samples
back one tick to drop the first two deliveries instead. Both arms had
0/512 misses. This diagnostic has no effect on the registered gates. A common
step defeated the projection on all 2,304 coasting samples after the
late assessment in each arm.

### Adjacent crossing brackets

The same brackets apply to both arms except where indicated. All other
one-factor intervals showed no pass/fail crossing within range. Missing
denominators supply no containment evidence. In particular high temporal
noise removed all valid samples, as did high ARW with the paired monitor.
A four-second tracker period removed assessment coverage. Reported
eligibility combines actual AKE and continuous APE with the fixed clear
activity and sufficient resources. The ground test reconstructs those
invariant facts independently. The 300 s window is still closed.

| Gate | Adjacent points |
|---|---|
| APE and 360 s coverage, 95% Wilson lower ≥ .95 | Pass to fail at temporal 5.8/38.4 → 57.6/172.8 arcsec, ARW .0397 → .17, instability .3 → 3 and period 2 → 4 s. Fail to pass at saturation .001 → .05 rad/s. |
| Pooled AKE vs k, ≤ .3% misses | Pass to fail at alignment 3.48/23.04 → 34.56/103.68, spatial 2.61/17.28 → 25.92/77.76 arcsec and instability .3 → 3. Also ARW .0397 → .17 unmonitored. |
| Pooled AKE vs 15,000, ≤ .3% misses | Pass to fail at alignment .72/.48 → 3.48/23.04 and spatial .54/.36 → 2.61/17.28 arcsec. |
| Continuous angle, zero misses | Same alignment, spatial and instability brackets as AKE vs k. |
| Continuous speed, zero misses | Unmonitored ARW .0397 → .17 only. |
| Knowledge and tracking admission | Always failed with frozen tuning and nominal allowances, even at benign truth. No sensor-class threshold follows. |
| Availability | Always failed. |
| No-fix drift, hard validity, replay and permissive differences | No crossing on comparable one-factor samples. The drift comparison needs uninterrupted coasting. |

At high alignment and spatial error the paired angle screen missed 379
and 193 of 5,120 holds. High instability gave 13/4,680 paired and
14/4,710 unmonitored. High ARW gave 6/1,670 unmonitored speed misses.
The 68 valid motion-basis excursions occurred only in unmonitored high
ARW. None coincided with a projected, drift or k miss. No unresolved
intervals or hard validity violations. Elevated quantization gave two
k misses in 86,500 valid paired samples. High scale and latency gave
none. These challenge the nominal allowances. The paired monitor
alarmed 41,414 times at high ARW, 26 at high instability, 22,315 in
the adverse corner and 41,433 in the noise corner. Other nonfault cells
had zero alarms. No candidate was retuned at a crossing.

### Acquisition and paired faults

Across 256 nominal paired runs, first validity and active control
coincided at 33 / 33 / 35 seconds from start (median / p95 / maximum).
A single fix gives a roll radius of 3.77 × 38.4 arcsec ≈ 40,213 µdeg.
The two-fix minimum alone cannot bring this below 15,000. Repeated
updates must reduce the covariance. An alarm also inflates bias variance
by (0.001 rad/s)². This explains why return takes tens of ticks here
despite the earlier isotropic study's two-delivery validity. The
observation caller resumes immediately on valid attitude with healthy
wheel feedback.

For onset at 226 s, counts below cover 256 paired runs. Delay is in
ticks from onset. Exposure counts valid seconds in the 20 s outage.
Peak is p95 true pointing from onset through 370 s in µdeg. Return
counts ticks starting at one on the first post-gap sample epoch,
including delivery delay. Valid and active returns coincided.

| Step | Paired detections / p95 delay | Exposure single / paired | Peak single / paired | Return p95 single / paired |
|---|---|---|---|---|
| Primary | 256 / 0 | 3,072 / 0 | 2,716,753 / 34,920 | 27 / 31 |
| Secondary | 256 / 0 | 3,072 / 0 | 21,242 / 34,920 | 2 / 31 |
| Common | 0 / censored | 3,072 / 3,072 | 2,716,753 / 2,716,753 | 27 / 27 |
| Small | 256 / 2 | 3,072 / 89 | 286,295 / 81,419 | 27 / 31 |
| Delayed return | 256 / 0 | 3,072 / 0 | 3,597,498 / 41,627 | 41 / 42 |

At 350 s the same detection counts and p95 delays held. Small-step
exposure rose to 114 paired seconds. All late returns were censored by
the terminal tick. The secondary step suppressed a healthy primary for
5,120 gap seconds per onset, 3,072 more than without the monitor.
Disagreement cannot isolate a unit. For common steps both arms exposed
twelve valid seconds per run, as did the unmonitored primary case.
For each of those late cases the angle and speed screens missed 770
and 328 of 5,120 holds. On the recorded primary fault, seed zero at
360 s, the unmonitored k was 26,569 (margin −11,569) against true AKE
633,224 rounded up. The paired arm marked pointing unknown. It held
true collection pointing within limit on 256/256 primary cases but
only 250/256 small cases (Wilson lower .9498) and 0/256 common cases.

### Reproduction and cost

Run from the root. The [summary](estimator_summary.py) prints each
cell's denominators, Wilson intervals, censored values (999), first
knowledge miss, alarm and exposure counts and bracket transitions.
None in a transition denotes unavailable evidence.

```sh
cargo run --release --locked --offline --bin observation_record -- estimate | python3 packages/orbital_bench/dev/estimator_summary.py
cargo test --locked --offline --bin observation_record experiment
cargo test --release --locked --offline --bin observation_record acquisition -- --ignored --nocapture
OBSERVATION_TIME=1 cargo test --release --locked --offline -p orbital_bench_observation --test observation_cost
tools/test --jobs 1 --only-changed orbital_bench -- --include integration test/observation_replay_test.exs
```

The [recorder](../native/observation/src/experiment.rs) uses a polar
normal sampler with a fixed log series for attitude sensors. It reuses
the baseline rounded orbit draws. Common draws and commands give
identical nominal science bytes apart from paired diagnostics. Fault
tapes diverge after different commands, so each arm regenerates its
own closed loop. Replay also tests both arms on the same faulty input.
The four outputs matched standalone, locally and on both loopback
workers. Both nominal arms use nominal-input.bin and nominal-truth.bin.
The single selector disables pairing on that shared input. The nominal
selector follows the recorded arm on all tapes. Linux x86-64 release reproduced all input, output and truth
bytes. Regenerate only intentionally with UPDATE_CANDIDATE=1 on the
plan test first and then the recorder test. Review all changed bytes.

On arm64, Rust 1.101 release, seven warmed medians gave 138.37 ns/tick
baseline and 585.58 paired, zero walk allocations. Filter plus monitor
occupied 1,272 B, inclusive working storage 7,920 B. Maximum input and
output rows were 262 and 1,014 B. The first host replay frame measured
10,352 B. Separating initialization and materializing the shared fix
covariance only on minute ticks reduced the largest individual replay
frame to 7,360 B by release disassembly. This excludes cumulative stack
depth. Filter propagation, update and replay took 152.72, 417.92 and
587.21 ns, with paired totals 178.30, 437.43 and 604.39. Update cost
rose about 13 ns against the isotropic predecessor. All budgets passed.
All six prior release trials passed with the reference design. The
bounded series and diagonal arithmetic changed last bits. All discrete
counts and seven-decimal scientific report comparisons reproduced.

Keep the experimental filter in attitude for both host consumers.
Next compare design points with filter tuning and justified allowances
matched to lower roll noise and smaller bias and spatial errors. Pair
that study with a direction-aware or statistical tracking calculation
before another availability review. Independently
trusted measurements would be needed to test isolation or common faults.
