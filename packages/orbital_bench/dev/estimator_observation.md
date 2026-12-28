# Estimator in a recorded identity hold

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
