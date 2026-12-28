# Estimating attitude and gyro bias through outages

## Registered host experiment


This is one host study, test-only, of a single multiplicative EKF (MEKF). It has a 6-state error
[δθ body rad, δβ rad/s] and is fed by a constant-bias rate gyro and an absolute quaternion sensor
(tracker solution). The filter is an upstream stage that turns raw sensor packets into the existing
`Message<Estimate>`. The unchanged `Caller` and controller consume it. The study has four parts: open-loop
estimator trials, matched closed loops against the reuse (P0) and spatial reference-rate (P2) baselines,
pointing uncertainty in shadow units (integer microdegrees), and a recorded go/no-go for replacing the
supplied estimate in the bench observation. There is no promotion, no math-profile promise and no change
to production code or the observation.

## Placement

`packages/orbital_attitude/native/control/tests/closed_loop/`:
- the filter is a sibling module of `sim/` (`estimator.rs`). It sees only messages and has no plant
  access.
- the sensor model, the split-hold truth and the study live in `sim/`. The scorer alone sees truth.

Attitude owns attitude determination, the controller, the plant, the baselines and the scorer.
The existing test tree keeps simulator internals private. The change makes no `src/` change, adds no
Cargo member, edge or dependency, and leaves packages.exs / layers.exs untouched. Existing TestPlan
selection covers it. The filter module is allocation-free, uses no collections and no I/O, and has
fixed-size state. It may use host f64 `sqrt` and `sin_cos` (no target abstraction). Any future promotion
reviews its math under docs/rust.md.

## Frozen conventions

- Active Hamilton [w,x,y,z] body→inertial. Body rate in body axes, rad/s. q̇ = ½ q ⊗ [0, ω].
- Right local error q = q̂ ⊗ δq(δθ) (Solà 2017 table 4, https://arxiv.org/pdf/1711.02508; Markley,
  "Attitude Error Representations for Kalman Filtering", https://ntrs.nasa.gov/citations/20020060647;
  Lefferts, Markley & Shuster 1982, JGCD 5(5):417–429, https://ntrs.nasa.gov/citations/19820002204).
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
±0.05 rad/s per axis (saturation). The NASA small-spacecraft GNC survey
(https://www.nasa.gov/wp-content/uploads/2025/02/5-soa-gnc-2024.pdf) gives context only. The numbers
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
300 s. Invalid finite states keep propagating and are scored. Prescribed truth motion; constant 0.001 rad/s about (2, −1, 2)/3 from identity.

- **E1 Kinematics and conventions.** Noise-free, zero bias. The midpoint rule is exact for linear
  single-axis rates to ≤ 10⁻¹² rad over the run. Harmonic motion stays within the analytic midpoint bound.
  Known piecewise-constant non-commuting rotations agree to ≤ 10⁻¹² rad. Sign-flipped tracker streams give
  bitwise-identical outputs. Plus convention tests.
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
