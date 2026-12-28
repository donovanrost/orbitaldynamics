# Predicting through attitude estimate outages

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
   0.048823°/0.011286° and 0.075897°/0.018087°, returns 19/21 s and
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
