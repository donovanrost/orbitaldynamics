# One-minute GNSS orbit update

This study asks whether one bounded host prototype warrants implementation.
It uses the existing [ground filter](../README.md#sequential-estimation).
It authorizes no deployment, target integration or change to ground estimation.

## Candidate step

Use the Earth-centred axes of `Frame.earth_inertial_j2000()` throughout. Order
the state and both covariance axes as x, y, z in km then vx, vy, vz in km/s.
Store P = LLᵀ by the 21 entries of the lower Cholesky factor, row by row
through each positive diagonal. Factor rows carry the corresponding state units.
A caller supplies a vetted finite state, factor and initial epoch, also the
initial last-accepted epoch. Restart requires a fresh trusted prior.

Time is signed 64-bit nanoseconds since noon on 2000-01-01 GPS. Convert the
fixture's integer UTC seconds through `Epoch.convert!/2` before packing.
Check integer differences for overflow. Require consecutive T = 60 s ticks,
including empty ticks during outages. The caller aligns receiver clocks,
antenna offsets, frame and covariance before supplying an optional simultaneous
centre-of-mass [PV fix](../lib/orbital/estimation/gnss.ex). Assume zero-mean
Gaussian error independent across ticks and of the prior. Within a fix allow
a full symmetric positive-definite R in state coordinates. Nominal standard
deviations are 5 m and 0.05 m/s per axis with zero correlations.

1. Integrate position, velocity and a fresh identity transition Φ by classical
   fixed-step RK4, h dividing T. Use [degree-two zonal gravity](../../orbital_astro/lib/orbital/astro/propagators/numerical/gravity.ex)
   with μ = 398600.4418 km³/s², radius 6378.1363 km, J₂ = 0.00108262668
   about frame z. The bottom rows of Φ̇ are the acceleration gradient times
   the top rows of Φ. The top rows of Φ̇ are the bottom rows of Φ.
   Omitted pole motion, higher harmonics, drag and other forces contribute
   to model error.
2. Precompute a factor B for isotropic inertial white acceleration with
   spectral density q in km²/s³. Each position/velocity pair has drift
   covariance q times [[T³/3, T²/2], [T²/2, T]], independent across axes.
   This discrete approximation applies once per tick under gravity. Reduce
   [ΦL, B] by QR of its transpose to obtain the predicted lower factor Lp.
3. For direct PV (H = I), Cholesky-factor R and triangularize
   [[chol(R), Lp], [0, Lp]] the same way. For lower blocks [[Sₗ, 0], [C, D]],
   solve Sₗ w = z − xpred. Reject the whole fix iff NIS = wᵀw > 20.06
   (ground six-axis threshold, approximately 99.73%). Otherwise commit
   xpred + Cw and D. Normalize diagonal signs throughout. This follows
   [Filter.Algebra](../lib/orbital/estimation/filter/algebra.ex).

Use binary64 with nearest-even rounding, gradual underflow, fixed evaluation
order, separate multiplies and adds, division and correctly rounded square
root. Avoid general powers and transcendental functions. Audit emitted
operations and square root on each build under the [admission rules](../../../docs/rust.md).

### Arrival and validity

Return a versioned estimate with committed tag, state, factor, health, last
accepted tag, status, optional NIS when evaluated and saturating counts of
accepted, rejected and missing fixes. Never expose truth. Before initialization
return `not_initialized` without an estimate. Process in this order.

- Terminal invalid health returns `restart_required` unchanged. Malformed
  tick or arithmetic overflow in its tag gives `invalid_input`, repeat gives
  `duplicate`, earlier gives `late`, any other nonconsecutive tick gives
  `off_grid`. Refuse these transactionally including counters. Ground can
  sort observations and process ties in input order.
- On a valid tick commit prediction. At age greater than 300 s since last
  acceptance (first at 360 s), ignore even a good fix, report `expired` and
  mark invalid. Require explicit restart. Prediction failure invalidates
  with `numerical_error`, retaining the last finite estimate and its tag.
- Otherwise absence gives `missing`, malformed or nonfinite fix gives
  `invalid_input`, older tag gives `late`, future gives `off_grid`,
  asymmetric or failed positive-definite R gives `non_spd_covariance`,
  excessive NIS gives `innovation_gate`. Coast on prediction alone for
  each. A numerical failure during correction gives `numerical_error`
  and invalidates the prediction for use. Only `accepted` resets age
  and returns valid health. At exactly 300 s correction is still allowed.

## Selection rules fixed before measurement

Proceed to a host prototype only if an integration step qualifies and a
calibrated q passes **every** holdout phase and age. Otherwise stop this
proposal. Changing cadence, horizon or limits requires another study.

**Integration.** From each of the five branch states below, compare 300 s of
degree-two RK4 at 5, 10, 30 and 60 s against DOP853 (maximum step 5 s,
relative tolerance 1e−13, absolute 1e−10 km and 1e−13 km/s). Select the
largest step whose maximum final position and velocity norm differences
are ≤0.05 m and ≤0.5 mm/s (1% of nominal fix σ). Report maximum absolute
entry difference of the Cartesian STM in the specified coordinates.

**Gaps.** Use the [61-sample synthetic full-force arc](../test/fixtures/full_force_pv.csv)
and `Filter.run/4` with default DOP853, degree two, `:every_update`,
inertial SNC at 60 s, default editing and all tick outputs. Draw six normals
per epoch in state order with `:exsss` seeded by `{317, 419, i}`. Reuse
the entire noise sequence across alternatives, including skipped epochs.
Use the first noisy fix as prior with P = R and never assimilate it again.
Run continuously through branch time s, after at least ten further fixes.
Withhold fixes until s + A. Measure errors on a separate prediction trace,
then test the fix there and three further uninterrupted fixes.

- Calibrate i = 1…32 at s = 600, 1800, 3000 s and A = 300 s. Try q =
  1e−12, 1e−11, 1e−10, 1e−9, 1e−8. Select the smallest passing all phases.
  Report a grid-floor pass without extending. If none pass, use the maximum
  for diagnostics only.
- Hold out i = 33…96 at s = 1200, 2400 s and A = 60, 300 s for that one q.
  Use these seeds also at s = 600 s for uncapped ground diagnostics at
  A = 900, 1800 s. These cannot authorize longer validity.
- Score each phase and age separately. Require ≥95% (31/32 or 61/64) for
  each of three counts independently. All six pre-update errors must fall
  within their marginal 3σ bounds, the returning fix must be accepted, and
  position uncertainty √trace(Prr) must be ≤10 m at the third further fix.
  An edited branch fix fails all three counts. Include every raw pre-update
  error in the RMS of vector norms, limited to 50 m and 0.3 m/s respectively.
  These research limits are ten and six times the respective axis noise.
  Recovery is anchored near the single-fix 8.66 m position uncertainty.
  Fusion can do better. No guidance requirement is inferred.

**Conditioning and cost.** At s = 600 s and after 1800 s without fixes,
check finite positive pivots and report the worst lower bound 1/‖L⁻¹‖F
on σmin(L) and upper bound ‖L‖F ‖L⁻¹‖F on κ₂(L) from six forward solves.
The latter overestimates by at most six in these fixed units. Compare
retained result words and median of nine warm single-scheduler wall times
after one warmup on the complete arc (seed 33) for history, final only,
RTS and batch. Future single-thread release medians must meet 10 µs
prediction and 20 µs including correction. Reserve 8 KiB caller data
(including 512 B persistent and 2 KiB scratch), 2 KiB incremental stack
and 32 KiB code and constants. Require no allocation or reachable panic.
Keep the later 1 ms hardware goal separate from the [target trial](../../orbital_attitude/docs/target_trial.md)
budget of 300,000 virtual instruction equivalents. At shift five, 1 ms of
virtual time represents just 31,250 instruction equivalents.
