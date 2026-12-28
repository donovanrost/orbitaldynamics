# Estimating attitude and gyro bias through outages

## Registered host experiment

Test one multiplicative extended Kalman filter (MEKF) upstream of the
[closed-loop caller](closed_loop.md#measurement-boundary). A rate gyro and
an absolute quaternion sensor supply messages. The filter estimates a
three-component local rotation error and three constant gyro biases.
Compare against [reuse and spatial prediction](outage_prediction.md).
The [recorded observation](../../orbital_bench/dev/observation.md) stays unchanged.

The [filter](../../../crates/orbital_attitude_control/src/estimator.rs) now serves both the
[original simulation](../../../crates/orbital_attitude_control/tests/closed_loop/sim/determination/mod.rs)
and a [separate recording](../../orbital_bench/dev/estimator_observation.md).
The default configuration reproduces the isotropic design below. The
candidate uses diagonal measurement noise, gyro age and bias walk.
The caller supplies square root and fixed storage. No target math or
hardware claim follows. Only the simulator and scorer see truth.

## Frozen conventions

- Active Hamilton [w,x,y,z] body to inertial, body rate in body axes in rad/s.
  Use q̇ = ½ q ⊗ [0, ω] and right local error q = q̂ ⊗ δq(δθ) in radians.
  See [Solà, table 4](https://arxiv.org/pdf/1711.02508),
  [Markley and Bauer](https://ntrs.nasa.gov/citations/20020060647)
  and [Lefferts, Markley and Shuster](https://ntrs.nasa.gov/citations/19820034231).
- Unsigned scenario ns. Sample ≤ arrival ≤ now with checked differences, as in the existing caller rules.
  The control grid is 1 s.
- Gyro: independent readings at t_k − 0.5 s (midpoint) and t_k (endpoint), delivered as one packet at
  tick k with explicit sample times. Latency ceilings are 0.5 s and 0. Both are required except at start.
  ω̃ = ω(t) + β + η, with β constant per trial. The midpoint reading propagates the preceding second. The
  endpoint reading gives the current rate (ω̃_end − β̂). The simulator splits each hold into two halves
  under the same torque, **in the new study path only**.
- Tracker: q̃ = q ⊗ δq(v), v ~ N(0, σ_a² I) body axes, on-grid samples only. Off-grid samples are
  rejected and counted. Fractional arrivals 0.3 / 1.5 s. Latency ceiling L_a = 2 s. Later arrivals are
  rejected as too late, counted separately from out-of-order or duplicate discards. Random sign flips.
- Gaussian noise via Box–Muller over SplitMix64, with seeded independent streams declared in the doc.

## Sensor stand-ins

Variances match the prior bounded-uniform study: σ_a = 20″/√3 = 56.0 µrad per axis, σ_r = 2×10⁻⁵/√3 rad/s
per reading and axis, prior σ_β0 = 1×10⁻⁵ rad/s per axis. Bias cells: zero, drawn from the prior (the
consistency cell), and fixed magnitudes 1×10⁻⁵ and 3×10⁻⁵ rad/s in random directions. Gyro range check
±0.05 rad/s per axis (saturation). The [small-spacecraft survey](https://www.nasa.gov/wp-content/uploads/2025/02/5-soa-gnc-2024.pdf) gives context only. The numbers
are stand-ins justified by the prior study, and no device class is claimed.

## Filter

- Propagation: q̂ ← q̂ ⊗ exp((ω̃_mid − β̂)Δt/2). Φ uses the exact rotation transition for δθ and −Jr·Δt for
  bias. Q_θ = σ_r² Δt² Jr Jrᵀ. Bias has zero process noise.
- Update: residual 2·vec(q̂* ⊗ q̃) after choosing the sign with ⟨q̂, q̃⟩ ≥ 0, and H = [I 0]. Joseph form on a
  dense 6×6, symmetrized, with an SPD check by Cholesky. First-order reset I − [δθ]×/2. The initial
  quaternion is canonicalized so outputs are independent of the sign of the measured quaternion.
- Gate: pre-update NIS (3 dof) ≤ χ²₃(0.9999). The first gated rejection invalidates. The third
  consecutive rejection reinitializes from that sample.
- Delayed fusion: three committed snapshots (now−2 … now) plus the gyro increments after them. A tracker
  sample (strictly increasing sample time) updates its snapshot and replays the newer increments.
- Initialization or reinit: q̂ from the tracker, β̂ = 0, P = diag(σ_a² I, σ_β0² I). That update counts
  as the first of K = 2.
- **Gyro break** (missing or invalid packet, a bad clock on the gyro, or saturation): invalid. Clear the
  snapshots and increments and **keep β̂ and P_ββ**. Rebuild attitude from the next tracker sample at or
  after restart with σ_a and zero cross-covariance, then require K = 2. Only a reset or the reinit after
  three rejections discards the bias.
- An invalid message with explicit flag is published every tick that validity fails, so the caller's
  cache cannot reuse an earlier valid estimate.

## Validity: hard checks, then covariance

Valid iff:
1. initialized and healthy (finite, SPD);
2. a gyro packet at now is present, valid, in range and within the latency ceilings;
3. now − last fused tracker sample ≤ H_a = 12 s (≥ D + B with D = 2, B = 10);
4. K = 2 consecutive accepted updates since init, reinit, gyro rebuild or H_a expiry, and no gated
   rejection since the last accepted update;
5. 3.77·√(max absolute row sum of P_θθ) ≤ 0.015° (Gershgorin bound on λ_max).

The estimate is valid through now only. No prospective bound is given.

## Shadow units

Each tick reports ceil(3.77·√(max row sum) in µdeg) as a u64, with its empirical exceedances against
truth. The decision records the mismatch with the observation's 50 µdeg bound. It also records that the
autonomy reopening still lacks a drift envelope. No shadow guarantee is claimed.

## Verification and pass criteria (256 seeds per cell)

Open loop: 256 × 3600 s in the prior-matched cell, with tracker gaps at 200 / 600 / 1500 s of 10 / 60 /
300 s. Invalid finite states keep propagating and are scored. Use constant 0.001 rad/s about (2, −1, 2)/3 from identity.

- **E1 Kinematics and conventions.** Noise-free, zero bias. The midpoint rule is exact for linear
  single-axis rates to ≤ 10⁻¹² rad over the run. Harmonic motion stays within the analytic midpoint bound.
  Known piecewise-constant non-commuting rotations agree to ≤ 10⁻¹² rad. Sign-flipped tracker streams give
  bitwise-identical outputs.
- **E2 Consistency.** At predeclared epochs (150, 199, the last bridged tick of the 10 s gap, the tick
  before each longer gap, the last valid tick of each longer gap, the tick before return, 3600), ANEES
  must lie inside the 99% band: use exact equal-tailed χ² quantiles for 1536 and 768 degrees of freedom divided by 256. Pre-gate NIS is judged at the same tracker-update epochs. The pointwise fraction
  inside the 95% band is reported, not gated.
- **E3 Accuracy.** Settled (≥ 120 s, valid, no gap) p95 knowledge angle ≤ 0.005°. Last bridged tick of the
  10 s gap p95 ≤ 0.010°. p95 rate-error norm ≤ 40 µrad/s. p95 bias-error norm ≤ 3 µrad/s at 300 s in the
  matched cell.
- **E4 False valid.** Zero valid ticks with any hard check violated (exact). Pooled valid-tick exposures
  above the reported bound ≤ 0.5%. Report the per-epoch Wilson interval at the last bridged tick.
  False-valid seconds are reported separately for the bias step of 10⁻³ rad/s during a 20 s outage (the
  step ends on return).
- **E5 Reacquisition.** After a reset or H_a expiry, a clean return is valid within K accepted updates in
  256/256. A jumped return is valid within M + K + 1 = 6 ticks of the first healthy delivery. Caller
  resumption is reported separately.
- **E6 Replay.** The same inputs give bitwise-identical outputs. A run reset at t_r matches a fresh start
  at t_r on the same subsequent inputs, bitwise.

Closed loop: existing three-axis plant, 256 × 400 s, settled from 120 s, caller W = 2 s.
- Policies: labelled high-precision reference sensor (no gaps, no bias, noise ×10⁻³ including feedback,
  through the same caller), P0, P2 and the MEKF. P0 and P2 receive the tracker attitude and the gyro
  endpoint paired to the tracker sample, with the same delay and drops. One extra P0 pair at W = 12
  isolates freshness for the 10 s gap. Common random innovations and initial conditions. Each policy
  regenerates measurements from its own trajectory.
- Cells: no gap; tracker gaps of 10 and 20 s starting at a uniform tick in 150–230 s; an early 10 s gap at
  20 s; tracker delay of 1 or 2 ticks; bias cells; gyro loss; loss of both; a reset at 200 s; the bias step.
  Special boundaries get deterministic tests.
- **L1** Nominal 10 s tracker gap: MEKF Wilson lower bound ≥ 0.95 for peak ≤ 0.05°.
- **L2** No gap, fresh: MEKF p95 peak and RMS ≤ 1.05 × P0. Report the reference floor.
- **L3** Delay of 1 and 2 ticks: MEKF delayed p95 peak ≤ 1.10 × MEKF fresh p95.
- **L4** Gyro loss and loss of both: the MEKF publishes invalid, the caller suppresses, and there are zero
  false-valid ticks.
- **L5** Wheel margin ≥ 0.1 N m s and no capacity stops or momentum clips in any cell.
- **L6** Attribution, reported: hard suppression and coast, valid-but-inaccurate knowledge
  (angle(q̂* ⊗ q)), and controller or plant limits from angle histories, clips, margins and the reference
  floor. A reference-sensor pass alone does not establish filter failure.
- Intervals are reported for the principal paired peak difference and the success fraction. Elsewhere
  report median, p95 and max.

## Performance (release, M1 Pro, seven alternating warmed runs)

Baseline on main: mixed direct / active / suppressed 119.32 / 141.81 / 31.05 ns. Fresh P0
121.31 ns. Aged P0 / P2 121.63 / 151.23 ns. Rerun the original benchmark after the study.

Estimator medians: propagate only ≤ 250 ns, with an on-time update ≤ 500 ns, delayed replay ≤ 1000 ns.
Zero allocations, measured with the allocation probe. State ≤ 1536 B (`size_of`), with no explicit
caller scratch. Report the release stack frame separately against an 8 KiB screen. Report the full
MEKF closed-loop tick against P0. These budgets are investigative: a miss is documented and does not
trigger promotion. No portable-math promise.

## Go / no-go rule (predeclared)

"Go for an integration review" (not adoption) requires E1–E6, L1–L5 and the budgets to pass.
Otherwise the decision is no-go, naming the failing criteria. Either way the observation stays unchanged.
Replacing its supplied estimate needs the observation's sensor model and its knowledge bound re-derived
together.

## Trial details

Use [the outage seed sequence](outage_prediction.md#paired-experiments).
For each seed draw consecutive SplitMix64 words as stream seeds for bias,
midpoint, endpoint, tracker, sign, feedback and gap placement in that order.
Use the cosine Box–Muller draw per normal. Wheel noise stays uniform within
0.0001 N m s. Check one ideal split hold against four unsplit RK4 steps
to absolute 1e−12 in each component. Use [the existing model](closed_loop.md#model-and-checks)
and its nominal constant motion. Use prior draws by default. Vary bias for
ten-second gaps, and test both delays with and without ten lost deliveries.
Gyro and combined losses last ten ticks. Add 0.001 rad/s along body x
during the twenty lost deliveries for the discontinuity. Reset the filter
only. Reuse and spatial baselines lose the combined sample if either part
is missing. Compare paired peak differences against both at nominal ten seconds.

Score consistency at 150, 199, 209, 599, 611, 659, 1499, 1511, 1799
and 3600 seconds where defined. Report pointwise coverage separately
because samples within one trial are correlated. Pool settled accuracy
over valid no-gap epochs and rate over valid epochs. Score nominal exposure
separately from injected faults. Check exact hard invalidation, replay,
health, malformed tags and range edges in ordinary tests. Use nearest ranks,
the outage study's 95% intervals and Wilson limits. Preserve the first failing
seed and tick. Only this host build is under study. No off-grid fusion,
target, distributed execution or prospective safety claim follows.

## Results and decision

**Go for an integration review within the constant-bias model. No-go for
replacing the supplied estimate.** E1–E6, L1–L5 and the host budgets passed.
The median reported uncertainty was 5,223 microdegrees, over 100 times
the [observation allowance](../../orbital_bench/dev/observation.md) of 50.
A bias change during an outage defeated the validity checks for 12 s.
Revisit the sensor model and allowance together, test independent fault
detection and establish drift and containment through the observation
window before reconsidering the [shadow input](../../orbital_resources/docs/shadow_decision_contract.md).
The statistical radius applies at one tick only.

### Deviations from registration

A single gated rejection requires two accepted fixes to restore validity.
The registered rule allowed one after an isolated rejection. A malformed
or late tracker packet also invalidates its delivery tick. These stricter
checks affect validity, recovery counts and consequently the commands
in the simulated loop. They leave the estimator equations unchanged.

### Accuracy and consistency

The split hold, analytic rotations, sign inversion, reset and delayed replay
checks passed. For harmonic rate the composite midpoint angle error bound
after t unit intervals is t × 0.0002 × (2π/100)² / 24 radians, plus 1e−12
for arithmetic. The [independent scorer](../../../crates/orbital_attitude_control/tests/closed_loop/sim/determination/consistency.rs)
uses the shortest rotation vector and LDLᵀ elimination. Every covariance
passed factorization, including after 300 s without a tracker. The maximum
ratio of diagonal entries was 546,239 in the stated units.

| Metric | Registered 99% interval | Range of epoch means | Epochs inside pointwise 95% interval |
| --- | --- | --- | --- |
| Six-state NEES | 5.4570–6.5723 | 5.5842–6.1440 | 3415/3601 |
| Attitude NEES | 2.6203–3.4090 | 2.7662–3.1310 | 3415/3601 |
| Innovation squared, normalized | 2.6203–3.4090 | 2.7700–3.1078 | 3065/3230 |

| Error or reported radius | Median | p95 | Maximum |
| --- | ---: | ---: | ---: |
| Settled knowledge (°) | .002136 | .003883 | .008655 |
| At 209 s (°) | .003953 | .006751 | .009110 |
| Rate norm (µrad/s) | 17.77 | 32.33 | 63.51 |
| Bias norm at 300 s (µrad/s) | 1.007 | 1.893 | 2.444 |
| Valid radius (µdeg) | 5223 | 5334 | 10248 |

There were no hard-check violations. Actual angle exceeded the reported
radius on 2,143 of 834,902 valid ticks (0.257%). The first was at 383 s
on the first seed, 0x510e527fade682d1. At 209 s all 256 were valid and
none exceeded it (Wilson 0–1.48%). Both long outages recovered on the
second healthy delivery in every run.

### Matched control

True pointing peak in degrees from 120 through 400 s follows. Entries
are median / p95 / maximum. The simulator regenerated each trajectory.
The high-precision sensor floor used small independent perturbations.

| Case | Peak | Within 0.05° |
| --- | --- | ---: |
| Fresh reference sensor | .0000071 / .0000085 / .0000101 | 256 |
| Fresh P0 and P2 | .01284 / .02000 / .02556 | 256 |
| Fresh MEKF | .00605 / .00768 / .00929 | 256 |
| Ten lost, P0 | .07135 / .08930 / .11241 | 6 |
| Ten lost, P0 with W = 12 | .56401 / .60427 / .64602 | 0 |
| Ten lost, P2 | .02170 / .03793 / .04486 | 256 |
| Ten lost, MEKF | .00610 / .00773 / .00929 | 256 |
| Twenty lost, MEKF | .01720 / .02485 / .02860 | 256 |
| Gyro or both lost, MEKF | .02364 / .03115 / .03415 | 256 |
| Reset, MEKF | .00739 / .01075 / .01362 | 256 |
| Bias step, MEKF | 1.48399 / 1.49337 / 1.50429 | 0 |

The nominal ten-second MEKF success interval was 98.52–100%.
Paired median peak changes were −0.06509° against reuse (95% interval
−0.06689 to −0.06363) and −0.01522° against spatial prediction
(−0.01707 to −0.01389). Longer reuse kept correcting stale errors.
The first seed crossed 0.05° at 235 s with P0. Fresh p95 RMS was
0.003693° versus 0.016095° for P0. One and two ticks of delay gave
p95 peaks 0.007851° and 0.008092°, both below 0.008444°. With ten
lost deliveries these became 0.007972° and 0.008092°. Across the three
fixed bias magnitudes the MEKF ten-second p95 stayed below 0.00778°.
The early gap p95 was 0.007674° after settling, which excludes the gap.

During the early gap at 20–29 s, peak valid knowledge error was
0.00582° / 0.01041° / 0.01245°. The p95 exceeded the 0.010° figure for
the later single-epoch test. This diagnostic uses a maximum over ten
ticks. All 256 runs remained valid throughout the gap. The largest
radius was 13,970 µdeg, below the 15,000 µdeg cutoff. Across the entire
early-gap runs the peak knowledge figures were 0.00626° / 0.01049° /
0.01245°, with 241 exceedances in 102,374 valid ticks. The p95 count
of three suppressed holds from 20 s onward reflects later suppressions.
A separate check with only two initial fixes exceeded the covariance
limit within ten lost deliveries, while still inside the age window.

Gyro absence suppressed control throughout all 2,560 missing holds in
each loss case. In both, the p95 suppressed pointing peak was 0.02498°.
The filter recovered on delivery two and the caller resumed on three,
also after reset and the twenty-second tracker gap. Minimum wheel margin
across all policies was 0.11176052 N m s. No wheel stopped or clipped.
The original scorer checked every split trajectory for unit quaternion
norm, wheel capacity and inertial momentum. Maximum momentum drift was
1.173 × 10⁻¹³ N m s rounded up. Both half holds passed torque balance
and the summed impulse matched the momentum change within 10⁻¹⁵ N m s.

The unmodelled step produced twelve consecutive valid estimates outside
the reported radius in every run. On the first seed the first miss was
at 226 s and pointing exceeded 0.05° at 229 s. Valid knowledge error
reached 0.695° as the gyro integrated the step. The age cutoff then
suppressed torque but could not undo the accumulated motion. The p95
coast peak was 1.406°. Three rejected innovations forced a restart,
validity returned on delivery four and control on five in all 256.
The same gap without the step passed every run. The failure started
with inaccurate knowledge and continued through coast without evidence
of a wheel limit.

### Host cost and reproduction

The baseline, initial implementation and optimized measurements all used
an M1 Pro with Rust 1.101.0. Seven warmed alternating repetitions of
200,000 packets gave the following nanoseconds per call.

| Path | Initial median | Final median (range) |
| --- | ---: | ---: |
| Propagation after initialization | 269.74 | 162.47 (162.04–163.26) |
| Current update | 666.52 | 423.82 (422.81–425.68) |
| Two-tick replay | 1052.37 | 588.63 (588.21–590.85) |

Skip identity rows during propagation, share triangular reciprocals and
fold the reset into both Joseph factors. These changes preserve the
registered method. The full fresh simulation without scoring cost 1125.38
ns/tick versus 697.43 for P0. A repeat after extending the scorer gave
1125.54 and 693.05 ns/tick. The three filter medians repeated at 163.42,
424.92 and 587.28 ns. Original mixed direct, active and suppressed
medians were 119.46, 141.11 and 31.03 ns after the study. Fresh P0 was
121.56 and aged P0/P2 were 122.06/151.19 ns.

The allocation probe counted zero calls. State occupied 1168 bytes.
Release arm64 prologues inspected with `otool -tvV` reserved 1280 bytes
for tick, 784 for prediction and 1504 for update including saved registers.
These are individual frames, without a target stack or timing guarantee.

Run from the repository root. The release comparison prints each cell,
first failing seed and tick where present, and return counts starting
with one on the first delivery. Missing returns print infinity.

```sh
cargo test --locked --offline --test closed_loop --test allocation
cargo test --locked --offline --release --test closed_loop determination -- --ignored --nocapture --test-threads 1
cargo test --locked --offline --release --test closed_loop sim::bench::timing -- --ignored --nocapture
```

The [gyro fault study](gyro_faults.md) follows up on the outage step.
