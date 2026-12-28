# Acquisition with noisy wheel momentum feedback

## Study design

Use the [closed-loop host plant](closed_loop.md#model-and-checks) and
unchanged controller. The baseline rejects any excess momentum reading,
coasts on zero torque and needs two usable samples to resume after an
interruption. Keep two-second freshness, four integration steps per segment,
true stops at ±0.2 N m s and a reference rotating at 0.001 rad/s about
(2, −1, 2)/3. Keep raw messages on tape. Neither caller sees plant truth.

Compare a test-only adapter V1. On a copy of delivered feedback, replace
cap < |h| ≤ cap + δ with signed capacity before validation. Fix δ at
0.0001 N m s for every cell. This masks a band 0.05% of capacity wide,
including indistinguishable faults. Merely accepting raw excess would
also shift the controller's allowable torque interval. Preserve all other
checks, including excess beyond the band.

Pair 256 seeds in each cell, starting at 0x510e527fade682d1 followed by
successive SplitMix64 outputs from that state. Keep separate streams for
estimate, wheel, direction and Gaussian draws. Run 600 one-second holds
and a terminal observation. Recovery time is the earliest sample from
which true angular error stays ≤ 0.05° through the endpoint. Require at
least 60 s of remaining observation. Right-censor later starts at 540 s.
Report Wilson 95% intervals for recovery and the [outage study](outage_prediction.md)
order statistics including the censored tail. Also report true peak and
RMS over 120–300 s.

- Cross 15° through 90° by 5°, plus 120° and 170°, with independent uniform
  wheel noise of half-width 0, δ/4, δ and 4δ. Use axis (1, 2, −2)/3,
  tetrahedral wheels, initial momenta (0.01, −0.02, 0.03, −0.04) N m s,
  no extra plant rating cap and nominal attitude and rate noise.
- At 20°, 35°, 50°, 65° and 90° with nominal noise (δ), change one
  factor at a time. Try an isotropic axis, zero or quadruple initial
  momenta, a 0.025 N m plant rating, three Cartesian axes plus
  (1, 1, 1)/√3 with checked pseudoinverse, and Gaussian feedback
  (Box–Muller, σ = δ/3). Gaussian and 4δ are out-of-spec stress cases.
- At 20°, 35°, 50° and 65° run the baseline with estimate noise and
  feedback noise independently on or off. Also try nominal noise with
  2 N m s capacity and the torque curve extended flat at 0.02 N m from
  400 to 4000 rad/s. Require no stops or momentum clips in this comparison.
  Torque limits remain active.

Separate invalid and recovering holds, first inhibition to restart,
longest interruption and first-stop traces. Count true error quaternion
scalar sign changes, peak body rate and rating, curve and momentum clips.
Compare commanded and predicted body torque with delivered mean torque
−W Δh per second for wheel-axis matrix W. Measure active vector deficits
and angles where defined. Independent clipping can change the torque
direction. A [directional array envelope](https://ntrs.nasa.gov/citations/20090010227)
alone cannot establish closed-loop recovery.

## Decision criteria

1. Reproduce the first-seed [saturation controls](closed_loop.md#saturation)
   at 300 holds including clips, stops, 5/1/240 invalid observations and
   the rounded 177.92° peak. Match the extended prefix excluding the
   terminal command. Preserve frozen replay and release native adapter bytes.
2. For uniform half-width b > 0, each wheel with true pre-draw margin m
   passes with probability min(1, (1 + m/b)/2). Check zero, half and full
   margin, and deterministic acceptance for b = 0. Pool nominal primary
   baseline holds by number k parked. For parked wheels alone (p = 2⁻ᵏ)
   and all wheels (product of individual probabilities), require observed
   valid counts within 5√Σp(1−p) + 1 of Σp for ≥30 holds. This checks
   conditional innovations. While coasting freezes momentum, the expected
   additional draws for two consecutive successes from scratch are
   (1+p)/p², by conditioning on the next draw.
3. Require all six V1 gates for further research.
   - At most two paired losses of recovery per cell including stress.
   - Net gain with exact two-sided McNemar p < 0.01 in every in-spec
     comparison with baseline recovery below 95%. Screen cells separately
     without a familywise claim.
   - Bitwise equal outputs on every pair without a band intervention.
   - Preserve rejection beyond the band on both signs, including 0.201,
     nonfinite inputs, invalid flags and mixed faults.
   - Median active increment ≤5 ns on identical in-range inputs over
     seven release ABBA repetitions. Report clamping cost separately.
   - At least 95% recovery in every in-spec primary cell.

Allow a conditional recommendation only if solely the last gate fails,
every residual failure there has zero in-band rejections after first
stop and diagnostics implicate allocation or guidance under limited
authority. Otherwise any failed gate means no-go. No production change,
unloading, executive, integration or hardware inference follows.

## Decision and failure map

**Go for further simulation research only.** V1 recovered in all 256 runs
of each in-spec cell. At nominal 65° the baseline recovered in 229/256
(95% Wilson interval 85.1–92.6%) and V1 in 256/256 (98.5–100%).
The original 65° seed peaked at 177.92° over 120–300 s and settled at
529 s under the baseline, versus 79 s with V1. A late recovery still
misses the original pointing requirement.

Each failure count below is out of 256 paired seeds. Zero wheel noise
gave zero failures for both policies. V1 had zero failures at δ/4 and δ.
The last two columns give nominal median / p95 recovery time in seconds.
A censored quantile means too few runs recovered by 540 s to estimate it.

| Slew ° | δ/4 baseline | δ baseline | 4δ baseline / V1 | Baseline s | V1 s |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 15 | 0 | 0 | 0 / 0 | 43 / 43 | 43 / 43 |
| 20 | 1 | 1 | 1 / 0 | 46 / 140 | 46 / 46 |
| 25 | 3 | 3 | 3 / 0 | 57 / 145 | 50 / 50 |
| 30 | 2 | 2 | 2 / 0 | 66 / 151 | 53 / 54 |
| 35 | 5 | 5 | 5 / 0 | 74 / 258 | 57 / 58 |
| 40 | 10 | 10 | 10 / 0 | 81 / 484 | 61 / 61 |
| 45 | 17 | 17 | 17 / 0 | 88 / >540 | 65 / 65 |
| 50 | 15 | 15 | 15 / 0 | 91 / >540 | 68 / 69 |
| 55 | 20 | 20 | 20 / 0 | 102 / >540 | 72 / 72 |
| 60 | 22 | 22 | 22 / 0 | 107 / >540 | 76 / 76 |
| 65 | 27 | 27 | 27 / 0 | 114 / >540 | 79 / 80 |
| 70 | 30 | 30 | 30 / 0 | 125 / >540 | 83 / 83 |
| 75 | 35 | 35 | 35 / 0 | 125 / >540 | 87 / 87 |
| 80 | 38 | 38 | 38 / 1 | 148 / >540 | 90 / 90 |
| 85 | 35 | 36 | 35 / 0 | 148 / >540 | 94 / 94 |
| 90 | 36 | 36 | 36 / 0 | 171 / >540 | 97 / 98 |
| 120 | 39 | 39 | 40 / 0 | 244 / >540 | 118 / 118 |
| 170 | 54 | 54 | 55 / 1 | 259 / >540 | 145 / 145 |

Changing one factor at nominal noise gave these baseline / V1 failures.
The skew layout had 74 failures at 90° but only seven at 50°. Even the
20° nominal control missed once (255 recovered, 97.8–99.9%). The grid
does not imply a monotone threshold. For any cell with zero failures the
Wilson upper failure bound is 1.48%. The harness prints both confidence
limits for every cell.

| Variation | 20° | 35° | 50° | 65° | 90° |
| --- | ---: | ---: | ---: | ---: | ---: |
| Isotropic axis | 0 / 0 | 12 / 0 | 21 / 0 | 30 / 0 | 38 / 0 |
| Zero momentum | 0 / 0 | 10 / 0 | 34 / 0 | 45 / 0 | 55 / 0 |
| Quadruple momentum | 0 / 0 | 6 / 0 | 12 / 0 | 9 / 0 | 33 / 0 |
| 0.025 N m | 0 / 0 | 3 / 0 | 17 / 0 | 23 / 0 | 40 / 0 |
| Cartesian + skew | 0 / 0 | 4 / 0 | 7 / 0 | 20 / 0 | 74 / 0 |
| Gaussian | 0 / 0 | 12 / 0 | 26 / 0 | 40 / 0 | 37 / 0 |

All 36 in-spec comparisons below 95% baseline recovery improved
(maximum exact paired p = 0.0000611). Only two paired losses occurred,
one each at 80° and 170° under 4δ, alongside 38 and 55 gains respectively.
At 65° Gaussian noise still interrupted V1 in 27 runs. At 4δ the median
V1 run lost 30 holds to invalid readings and ten to recovery.
All 6,239 pairs without intervention matched bitwise on controller outputs.
The control, replay, probability and fault checks passed.

## Why recovery stalls

Outward noise on a parked wheel invalidates the entire feedback sample.
Reducing nonzero noise fourfold barely moved the failure counts because
the sign of the draw still matters at a stop. With two parked wheels
and the others clear, p = 1/4 and the expected wait after rejection is
20 holds. With four parked it is 272. A wheel just inside its limit also
matters. The following counts pool 2,764,800 nominal baseline holds.
Both observed counts in each row met the predeclared deviation check.

| Parked | Holds | Parked subset valid, observed / expected | All valid, observed / expected |
| ---: | ---: | ---: | ---: |
| 0 | 2,164,315 | 2,164,315 / 2,164,315 | 2,159,147 / 2,159,189 |
| 1 | 75,696 | 37,665 / 37,848 | 26,736 / 27,108 |
| 2 | 168,218 | 42,347 / 42,055 | 32,676 / 32,553 |
| 3 | 331,276 | 41,619 / 41,410 | 40,864 / 40,664 |
| 4 | 25,295 | 1,498 / 1,581 | 1,498 / 1,581 |

At 20°, 35°, 50° and 65°, respectively, baseline failures numbered
1, 6, 15 and 27 with only wheel noise, compared with 1, 5, 15 and 27
with both noise sources. All four angles recovered every time with
either clean measurements or estimate noise alone. The enlarged array
also recovered every time with both sources and no stops or momentum
clips. V1 isolates the effect of handling excess readings while retaining
the original plant and in-range feedback.

At 7 s in the first nominal 65° run, two wheels were parked. The fourth
read −0.20001652 N m s. The baseline coasted from 59.25° error until
15 s, then requested 0.27666 N m and delivered 0.01553 N m at 47.86°.
V1 stayed active at 7 s, requesting 0.35861 N m and delivering 0.00609 N m.
Across seeds every first interruption ended, averaging 26.53 s to restart.
Repeated interruptions still mattered. The median longest streak was
45 s and p95 was 298 s. The baseline crossed the half-turn in 44 runs.
V1 never crossed. A crossing alone cannot diagnose an unstable control law.

| Nominal 65° measurement | Baseline | V1 |
| --- | ---: | ---: |
| Median invalid / recovering holds | 46 / 11 | 0 / 0 |
| Median peak rate (rad/s) | 0.02882 | 0.02638 |
| Median 120–300 s peak / RMS (°) | 0.01797 / 0.00388 | 0.00530 / 0.00288 |
| p95 120–300 s peak / RMS (°) | 179.76 / 118.39 | 0.00671 / 0.00345 |
| Rating / curve / momentum clips, total | 17,666 / 13,828 / 3,458 | 22,272 / 24,832 / 22,612 |
| Predicted / delivered torque deficit | 84.70% / 84.70% | 93.16% / 93.17% |
| Mean requested-to-delivered angle | 1.03° | 4.98° |

Deficit divides the sum of vector error norms by the sum of requested
norms on active holds. Angles exclude zero vectors. V1 acts through
severe clipping on holds the baseline skips. These aggregates compare
different trajectories.

### Where torque is lost

Replay the wheel requests through the limiter with curve tracing enabled
on clipped or parked active holds. Check limited torques bitwise. At each
stage project the change in wheel torque through W, sum the vector norms
over holds and divide by total requested body torque norm. Directions can
differ, so stage percentages need not add to the total deficit. The last
columns count active holds with at least one outward request after curve
limiting on a truly parked wheel, and the subset where the controller
zeroed at least one such request.

| Nominal 65° | Rating | Curve | Momentum | Outward | Zeroed |
| --- | ---: | ---: | ---: | ---: | ---: |
| Baseline | 78.94% | 4.81% | 1.43% | 0.84% | 0% |
| V1 | 69.51% | 12.61% | 11.94% | 5.78% | 4.60% |
| Enlarged capacity | 67.17% | 9.12% | 0% | 0% | 0% |

The rating dominates all three comparisons. With inward measurement
error the controller can still request a small outward torque that the
plant blocks. V1 can also see exact capacity and zero that request itself.
The enlarged reference settled in a median 62 s with no momentum clips,
versus 79 s with V1. Prioritize guidance that budgets both torque and
storage for braking. A different allocation could recover some torque
on individual holds, but the comparison does not quantify that benefit.

## Reproduction and limits

From the repository root run the [study](../../../crates/orbital_attitude_control/tests/closed_loop/sim/capacity/mod.rs)
and its ordinary controls with

```sh
cargo test --locked --offline --test closed_loop
cargo test --release --locked --offline --test closed_loop capacity_ -- --ignored --nocapture --test-threads 1
```

Each metric prints median and its interval, p95 and its interval, maximum
and censored count. Pair rows give gains, losses, exact p and unchanged
pairs. The direction and Gaussian streams XOR the seed with
0x3c6ef372fe94f82b and 0xbb67ae8584caa73b respectively.

**Integration refinement.** At 65° with a random axis, four steps gave
1.00215 × 10⁻¹⁰ N m s momentum drift at 369 s. Retain the 10⁻¹⁰ limit
and use eight steps for both policies across the isotropic family.
Elsewhere keep four. Repeating nominal fixed-axis 65° at eight steps
changed no recovery classifications in 512 runs. Median and maximum
absolute settle-time shifts were zero for the 229 and 256 recovered pairs.
Maximum drift fell from 1.36 × 10⁻¹¹ to 8.50 × 10⁻¹³ for baseline
and from 1.58 × 10⁻¹² to 9.93 × 10⁻¹⁴ for V1.

On an M1 Pro with Rust 1.100.0 release, seven ABBA repetitions after
warm-up (500,000 active ticks per batch) gave a median paired increment
of 4.00 ns (3.65–4.67) against 5 ns. Median baseline and V1 times were
132.07 and 136.08 ns. Clamping one wheel took 142.92 ns total, a median
6.71 ns extra relative to the in-range V1 batch means in the same rounds.
The baseline would reject that reading and skip control evaluation.
The adapter checks
for a band hit before copying the input. An earlier unconditional copy
cost 4.80 ns extra on the in-range path. Host timing cannot establish a
target budget.

Before implementation, justify the uncertainty bound with sensor evidence,
including bias, quantization, correlated errors and stale data. Detect
faults hidden inside the band independently and verify rejection and
restart with recorded inputs. Check slew and braking margins under actual
torque curves and storage limits. Evaluate constrained allocation separately
if needed, retaining inward braking on parked wheels. Require independent
fault monitoring, replay and representative-target timing before expanding
scope. The baseline remains unchanged.
