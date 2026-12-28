# Predicting through attitude estimate outages

The [attitude and gyro bias study](attitude_estimation.md#results-and-decision)
compares these supplied estimates with a filter driven by simulated sensors.

## Study design

Compare three callers of the [portable step](tick_contract.md) on the
[closed-loop plant](closed_loop.md#model-and-checks). This is a host
simulation with supplied estimates. Keep the controller, feedback freshness
(2 s), current guidance, zero torque on suppression and two-good-tick
recovery unchanged.

All callers validate the original messages first. Reuse the newest valid
estimate through inclusive age W. Compute age a from checked nanosecond
tags. At age zero use the original prepared sample. For an otherwise active
aged tick, keep the measured body rate and choose one attitude.

- **P0** keeps the sampled attitude q.
- **P1** uses q ⊗ exp([0, ω_body a]/2), holding the measured body rate.
- **P2** uses exp([0, ω_ref a]/2) ⊗ q, holding the current spatial reference
  rate over the entire interval. This freezes tracking error for constant
  reference rate.

For active Hamilton body-to-inertial rotation, q̇ = q ⊗ [0, ω_body]/2.
See [Solà, §4.6.1 (215) and (229)](https://arxiv.org/pdf/1711.02508)
for forward integration and the fixed-axis integral. P1 and P2 use
cosine and sinc through degree six in half-angle x, suppress above
0.05 rad and prepare the predicted copy again. Preserve original cache
values and timestamps. Test against trigonometric rotation including
fractional ages, signs, noncommuting axes, zero and malformed inputs.

### Paired experiments

Run 400 one-second holds plus the terminal observation. Use 256 seeds
per cell, starting at 0x510e527fade682d1 then successive SplitMix64
outputs from that state. Pair the same noise and placement across policies.
Use separate streams for uniform integer start times from 150 through
230 s and isotropic offset directions. Drop delivered estimates for G
consecutive ticks starting there. Keep drawing noise and supplying current
feedback. A fixed estimate delay D in ticks leaves min(G, W − D) bridged
ticks. Exclude D startup suppressions from settled counts.

- Cross W = 1, 2, 3, 5 s with G = 0, 2, 4, 6, 8, 10, 15, 20 s and
  also test G = W. Explore W = 10 at G = 10 and 20 separately.
  Use nominal independent bounded noise (20 arcsec per attitude component,
  2 × 10⁻⁵ rad/s per rate component and 10⁻⁴ N m s per wheel), no delay
  and 0.001 rad/s about (2, −1, 2)/3.
- At W = 2 and G = 0, 6, 10, 20 vary one factor at a time. Remove noise,
  triple rate noise or add a fixed rate offset of magnitude 10⁻⁵ or
  3 × 10⁻⁵ rad/s to nominal noise. Try hold, 0.003 rad/s and harmonic
  rate 0.001 + 0.0002 sin(2πt/100) rad/s about the same axis with
  analytic angle and acceleration. Delay estimates by 0.3 or 1.5 s
  (one or two ticks).

Score true sign-independent angular peak and RMS from 120 s through the
endpoint, including absolute error for delay. Count settled non-active
holds and maximum commanded estimate age. At first suppression measure
the norm and signed axial projection of true body rate minus reference
rate rotated to body axes. Measure coast peak through resumption inclusive.
From resumption time the first return to the pre-gap settled peak and
to 0.01°. Count times beyond 120 s as right-censored. Coast and recovery
metrics are undefined for fully bridged gaps.

Report nearest-rank median, p95 and maximum, paired peak differences
and pointwise 95% intervals. Use binomial order statistics (one-based
ranks 112–145 and 236–251 for median and p95) and Wilson intervals for
the fraction with peak ≤ 0.05°. These assume independent draws within a
cell and describe this simulation only. Check margin against 0.1 N m s.
Retain all cells and require no capacity stops or momentum clips.

### Decision criteria

1. **C0** Reproduce the [original controls](closed_loop.md#outages-during-settled-tracking)
   bitwise against the existing trial at W = 2, seed zero in the sequence,
   start 180 s and duration 300 s. Check reported peaks/RMS
   0.048822°/0.011286° and 0.075897°/0.018087°, returns 19/21 s and
   clean axial excess 0.00011995 rad/s. Preserve frozen replay.
2. **C1** For clean P0, G = 10, both nonzero constant rates and each
   primary W, require axial excess within 5% of ωn² ω_ref W(W+1)/2
   for one-second steps. The apparent lag grows by one second per hold.
3. **C2** At nominal W = 2, G = 10 require Wilson lower bound ≥ 0.95
   and median excess norm ≤ one fifth of P0.
4. **C3** At nominal G = 0 require p95 peak and RMS within +5% of P0,
   bitwise equality on fresh delivery, delayed p95 peak within +10% of
   nominal fresh p95 and no additional suppression causes across the grid.
5. **C4** For rate stress, both offsets and all three alternative motions
   at G ≥ W require the upper confidence limit of the paired median peak
   difference from P0 ≤ 0. Explain exceptions and report angle-only offset
   budgets separately from observed closed-loop outcomes.
6. **C5** In seven alternating release repetitions after warm-up, require
   median aged active tick cost within 86 ns of P0 including revalidation.
   Report fresh ticks separately and investigate isolated prediction above
   15 ns. These are host comparisons only.

Recommend adoption only if one candidate passes all criteria. Allow a
conditional recommendation if only C4 fails with bounded, explained
estimator requirements. Otherwise recommend against adoption. Separately
identify the largest primary window meeting 0.05° p95 for tested gaps
through W.

## Results and decision

**No-go for adopting either predictor.** Both kept all 256 nominal
ten-second outages within 0.05° at W = 2. Both missed the residual rate
part of C2 and the delay limit in C3. P2 met C4 and merits further
comparison as a simulation baseline. The unchanged W = 2 baseline
failed all 256 ten-second outages. At W = 1 all three passed 256/256
(P0 p95 0.04069°), but P0 passed only 139/256 at 15 s. Choose the
window together with delivery latency in integration review. Bridging B
missing ticks needs W ≥ D + B on this grid. W = 1 leaves no bridge
with one tick of delay. Production is unchanged.

### Controls and mechanism

C0 passed. The six-second control peak was 0.048822496° (printed
0.04882250° and then rounded to 0.048823° in the original report).
Both original command histories matched bitwise. The single six-second
pass did not generalize. P0 passed 185/256 (Wilson 66.5–77.4%) at six
seconds and 0/256 (0–1.48%) at ten.

C1 passed. At age a the frozen estimate makes the small-angle
proportional term request about ωn² ω_ref a along the slew axis. The
same old rate cannot show the resulting acceleration. Summing through
W gives the triangular factor. Clean measured axial excesses at 0.001
rad/s were 39.99, 119.95, 239.85 and 599.40 µrad/s for W = 1, 2, 3
and 5. All eight comparisons including 0.003 rad/s were within 0.11%.

### Nominal ten-second outage at W = 2

Each policy issued two aged commands, then suppressed eight holds and
coasted for one more hold during recovery. The oldest commanded sample
was two seconds old. Entries below give median / p95 / maximum across
seeds. Angles are in degrees.

| Metric | P0 | P1 | P2 |
| --- | ---: | ---: | ---: |
| Excess norm (µrad/s) | 121.50 / 149.20 / 158.26 | 27.59 / 44.01 / 51.94 | 25.64 / 40.36 / 48.13 |
| Coast peak | .06776 / .08456 / .09052 | .01849 / .03151 / .03879 | .01730 / .02993 / .03718 |
| Settled peak | .07182 / .08974 / .09627 | .02062 / .03421 / .04213 | .01912 / .03252 / .04044 |
| Settled RMS | .01402 / .01719 / .01841 | .00478 / .00695 / .00869 | .00465 / .00664 / .00839 |
| Return to pre-gap peak (s) | 24 / 33 / 38 | 16 / 24 / 36 | 16 / 24 / 36 |
| Return to 0.01° (s) | 19 / 21 / 22 | 10 / 15 / 17 | 10 / 14 / 17 |

Both candidates passed 256/256 (Wilson 98.52–100%). Paired median peak
changes were −0.05379° (95% interval −0.05605 to −0.05083) for P1 and
−0.05459° (−0.05706 to −0.05249) for P2. The respective p95 peak
intervals were 0.03231–0.03622° and 0.03050–0.03409°.

Median signed axial excess fell from 119.15 to −1.13 and −0.79 µrad/s.
C2 uses the **norm**. Both medians exceeded 24.30 µrad/s, even though
P2's interval (23.98–27.20) overlaps the cutoff. A post-study check at
the same start + 2 s ticks with uninterrupted fresh delivery gave a
median norm of 10.75 µrad/s, well below the cutoff and both outage
medians. Both policies still feed the same noisy rate to the damping
term on successive ticks. In clean runs their median excess norms fell
below 0.001 µrad/s. Even then both reached 0.01327° median peak. During
coast, zero wheel torque leaves the gyroscopic term −ω × (Jω + Ah) in
the plant.

### Freshness and delay

Nominal p95 settled peaks in degrees. The last row is exploratory.

| W (s) | G = W, P0 / P1 / P2 | G = 10, P0 / P1 / P2 | Non-active holds at G = 10 |
| ---: | ---: | ---: | ---: |
| 1 | .00855 / .00699 / .00699 | .04069 / .02903 / .02867 | 10 |
| 2 | .02015 / .00760 / .00752 | .08974 / .03421 / .03252 | 9 |
| 3 | .04136 / .01064 / .00987 | .15725 / .03978 / .03683 | 8 |
| 5 | .11891 / .02140 / .01834 | .32431 / .05569 / .04643 | 6 |
| 10 | .60651 / .07252 / .05650 | .60651 / .07252 / .05650 | 0 |

**Five seconds** was the largest primary window with p95 ≤ 0.05° for
both candidates at every tested G ≤ W. This only describes bridging.
For ten-second losses W = 1 had the smallest p95 for all three policies.
Neither predictor accounts for its own intervening torques. Longer reuse
repeats erroneous corrections, particularly when P1 extrapolates noisy
rates. At W = 2 and G = 15, P1/P2 passed 215/222 runs respectively out
of 256 each. At G = 20 only 84 and 86 passed. Rate error and free
rotation accumulate during longer coasts.

C3 passed fresh equality (p95 peak/RMS 0.006913°/0.003350°) and exact
suppression checks. The delayed no-gap peak limit was 0.007604°.
At one tick of delay P0/P1/P2 reached p95 0.063307°/0.007958°/0.007665°,
and at two ticks 0.122491°/0.011835°/0.009888°. Prediction removes most
of the reference lead but still acts on delayed rate and tracking errors.
Two ticks of delay consume the entire freshness window. At G = 10 that
left eleven non-active holds and 248/255 passes for P1/P2 out of 256 each.

### Stress cases

At W = 2 and G = 10 each cell gives p95 peak in degrees and passes out
of 256.

| Change | P0 | P1 | P2 |
| --- | ---: | ---: | ---: |
| Triple rate noise | .11951 (36) | .07322 (128) | .06817 (144) |
| Offset 10 µrad/s | .09072 (3) | .03549 (256) | .03299 (256) |
| Offset 30 µrad/s | .09821 (7) | .04411 (254) | .04069 (255) |
| Hold | .02431 (256) | .02602 (256) | .02431 (256) |
| Fast | .23129 (0) | .05552 (214) | .05373 (219) |
| Harmonic | .09815 (82) | .04343 (253) | .04318 (256) |

P2 passed C4. P1 failed only on hold at G = 6, 10 and 20 with upper
limits +0.000915°, +0.001472° and +0.002880°. Hold has no reference
lag to remove. P2 reduces to P0 while P1 propagates rate noise.
At higher spin the gyroscopic coast acceleration grows. Harmonic
motion also requires acceleration during coast, and the current rate
alone misses a term of order |ω̇|a²/2 in angle. At G = 20 both
harmonic candidates passed only 28/256.

For W = 1, 2, 3, 5 and 10 the incremental angle |b|W at 10 µrad/s
is 10, 20, 30, 50 and 100 µrad, respectively. Triple these at 30 µrad/s.
These are P1 extrapolation budgets. Both controllers also damp the
offset, producing a steady small-angle error of roughly 2ζ|b|/ωn
(0.0172° at 30 µrad/s). No safe bias follows.

All censoring occurred in these cells, in G = 6, 10, 20 order.

- Clean P0 missed the very small pre-gap peak within 120 s in all
  256 runs at each gap. Clean P1 and P2 each missed it 90 times at G = 20.
- Delayed P0 never returned to 0.01° in any of the 256 runs at either
  delay and each gap. Its steady lead already exceeds that threshold.
- At 30 µrad/s the 0.01° counts were 240/238/233 for P0, 239/236/231
  for P1 and 232/228/230 for P2.

Across 56,064 runs the minimum wheel margin was 0.111848 N m s.
There were no stops, momentum clips or prediction suppressions.

### Cost and contract

C5 passed on an M1 Pro with Rust 1.100.0. Median ns per call over
seven alternating runs of 500,000 samples after warm-up follow.

| Work | P0 | P1 | P2 |
| --- | ---: | ---: | ---: |
| Prediction alone | — | 8.26 | 8.28 |
| Fresh active tick | 121.76 | 121.67 | 121.89 |
| Two-second-old active tick | 121.38 | 152.71 | 150.94 |

In the run shown above, aged ticks cost an additional 31.33 ns for P1
and 29.56 ns for P2. A second run gave increments of 30.73 and 29.32 ns.
The polynomial test through x = 0.05 had worst squared-norm defect 2.00
× 10⁻¹⁵. A future allocation-free, core-only helper could return a
checked estimate to the caller. Keep time, freshness, validity, the
half-angle bound and revalidation outside the clock-free controller. P2
also needs current guidance. Neither method establishes a target timing
bound.

Before reconsidering adoption, demonstrate tick-aligned estimates with
rate and bias uncertainty by age, including motion under achieved torque.
Require explicit validity horizons, rejection of late or inconsistent
data, false-valid counts and repeatable reacquisition after gaps and
reset. Compare against truth, including wheel margins and signed and
transverse rate errors, across more motions and correlated errors.
The supplied independent perturbations establish no sensor performance.

## Reproduction

Run from the repository root.

```sh
cargo test --locked --offline --test closed_loop -- --nocapture --test-threads 1
cargo test --locked --offline --release --test closed_loop study -- --ignored --nocapture
cargo test --locked --offline --release --test closed_loop timing -- --ignored --nocapture
```

The debug tests took 0.53 s and the release grid 12.43 s excluding
builds. The [study](../../../crates/orbital_attitude_control/tests/closed_loop/sim/study.rs)
resets placement and direction streams to 0xbb67ae8584caa73b and
0x3c6ef372fe94f82b per cell. Output labels Reuse, Body and Spatial mean
P0, P1 and P2. Each metric prints median with lower and upper limits,
p95 with its limits, maximum and censor count. The uninterrupted field
gives rate error at start + W − D for zero-gap runs. An infinite return
time means beyond 120 s. Omitted coast fields are inapplicable.
