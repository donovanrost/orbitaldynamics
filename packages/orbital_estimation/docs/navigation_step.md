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

The [orbit estimate contract](navigation_contract.md) maps committed outcomes
to the shared estimate tag and distinguishes sample time from expiry.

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
  and returns the finite prediction and current tag with invalid health.
  Both numerical failures are terminal. Subsequent calls return
  `restart_required` until restart. Only `accepted` resets age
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

## Ground results

**Go for a bounded host experiment only**, with h = 30 s and q = 1e−11
km²/s³. The two tests isolate integration error and model mismatch. The gap
study used ground DOP853 throughout. The combined RK4 filter remains untested.

From `packages/orbital_estimation` run the [study](../../orbital_bench/dev/navigation_step.exs)
with the repository toolchain. No full-force provider build is needed.
The ground scenario accepts TAI, so the study converts GPS to TAI through
`Epoch` and checks exact 60 s offsets. No elapsed-time rescaling is needed.

```sh
ERL_FLAGS='+S 1:1' mix run ../orbital_bench/dev/navigation_step.exs
```

| RK4 step (s) | Max position (m) | Max velocity (mm/s) | Max STM entry error |
| ---: | ---: | ---: | ---: |
| 5 | 0.0000197 | 0.0000221 | 9.61e−9 |
| 10 | 0.000315 | 0.000354 | 1.54e−7 |
| 30 | 0.02574 | 0.02871 | 1.26e−5 |
| 60 | 0.41714 | 0.45984 | 2.05e−4 |

At 3000 s the lowest q established 31 branches, covered only 30 and
accepted and recovered 31 each. Every other calibration cell scored 32
on all four counts. The table gives the worst RMS across the three phases.

| q (km²/s³) | Position (m) | Velocity (m/s) | All phases pass |
| ---: | ---: | ---: | --- |
| 1e−12 | 15.74 | 0.06110 | No |
| 1e−11 | 18.10 | 0.06640 | Yes |
| 1e−10 | 25.14 | 0.08797 | Yes |
| 1e−9 | 30.17 | 0.10558 | Yes |
| 1e−8 | 31.15 | 0.10942 | Yes |

Larger q gives noisy recent fixes more weight. The rising worst-case
RMS is consistent with propagating noisier velocity estimates into the gap.

Each row below scored 64/64 for establishment, coverage, acceptance and
recovery. Both longer outages still exceeded the position budget. Good
coverage can coexist with excessive absolute error.

| Sample | Start (s) | Age (s) | Position RMS (m) | Velocity RMS (m/s) |
| --- | ---: | ---: | ---: | ---: |
| Holdout | 1200 | 60 | 6.32 | 0.03564 |
| Holdout | 1200 | 300 | 14.64 | 0.04268 |
| Holdout | 2400 | 60 | 6.99 | 0.03769 |
| Holdout | 2400 | 300 | 15.98 | 0.04664 |
| Diagnostic | 600 | 900 | 50.84 | 0.08745 |
| Diagnostic | 600 | 1800 | 144.30 | 0.17277 |

A separate comparator check ran `Filter.run/4` with
`integrator: {Numerical.RK4, max_step_s: 30}` for seed 33, start 1200 s,
age 300 s through recovery. It accepted all 24 supplied observations
with minimum relative gate margin 0.40866 (rounded down). This checks
ground support for matched discretization only.

The 64 seeds vary only receiver noise. Held-out phases sample different
model errors on the same one-hour orbit arc, with one epoch and one force
realization. The counts give no population guarantee. Real receiver bias,
timing errors, maneuvers and other orbits require fresh evidence.

All inspected pivots were finite and positive. At 600 s the factor had
σmin ≥ 1.372e−5 and κ₂ ≤ 388. After another 1800 s without fixes the
bounds were ≥3.952e−5 and ≤8106. These mixed-unit bounds depend on scaling.
Retain the factor as authoritative. In the [ground conditioning tests](../test/filter_consistency_test.exs)
a dense Joseph path lost a constrained direction under repeated precise
range observations while orthogonal updates continued. See the
[measured errors](../README.md#sequential-estimation) and
[Navigation Filter Best Practices](https://ntrs.nasa.gov/citations/20250002787).

### Work and storage

Ground measurements on M1 Pro, OTP 29 / Elixir 1.20.4, include preparation
and result construction for 60 observations after initialization. Sizes use
`:erts_debug.size/1` with eight-byte words, excluding process peak and inputs.

| Ground path | Median (ms) | Retained words | Bytes |
| --- | ---: | ---: | ---: |
| Classical EKF with history | 20.961 | 26904 | 215232 |
| Classical EKF final only | 20.843 | 1435 | 11480 |
| Classical EKF with RTS | 22.386 | 36088 | 288704 |
| Batch with same prior | 11.347 | 9094 | 72752 |

Final-only drops most retained data but still prepares the full observation
list and schedule. History adds nodes and records per epoch. RTS also keeps
backward conditionals and traverses the arc again. Batch uses deterministic
dynamics, repeats the arc and fits the initial state. It converged after
three updates with 57 accepted and three edited. Its time does not price
online corrections. No portable runtime or speedup was measured.

A proposed tick has constant work independent of arc length. Two RK4 steps
take eight acceleration and gradient evaluations and eight 3×3 by 3×6
products (432 multiplies and 288 adds total for those products). Dense ΦL
adds 216 multiplies and 180 adds before one 6×12 prediction reduction.
A fix adds one six-dimensional Cholesky (six roots, 15 divisions, 35
inner-product terms), one 12×12 reduction, one six-row triangular solve
and, on acceptance, a 6×6 matrix-vector product. With unpivoted Givens QR
the dense upper counts are 51 and 66 plane rotations respectively, counting
entries below the diagonal after transposition. Zero entries can save work.

State plus L occupies 216 B before tags, counters and health. A fix with
full R takes 336 B plus tag. Reuse scratch between propagation and QR.
Four 42-value arrays for initial, stage, derivative and weighted sum take
1344 B. A 12×12 reduction takes 1152 B in place, versus 576 B for prediction.
These payloads leave room for temporary values within the proposed partitions.
Verify alignment, actual live buffers, stack and linked size independently.
Operation counts cannot predict division, square root, spill or validation costs.

## Host implementation proposal and acceptance

Prototype only this profile under orbital_estimation ownership. Validate
configuration and prior once, then share the fixed-size gravity and gradient,
variational RK4, discrete noise factor, orthogonal predict and update,
Cholesky, gate, health and estimate contract in portable Rust. Follow
[workspace admission](../../../docs/rust.md) before adding a member. Use
caller-owned memory and explicit time. Require locked offline tests, the
declared resource ceilings and the following comparisons before expansion.

1. For empty forces compare exact rectilinear Φ (position advances by Tv)
   and Q with an independent high-precision square-root information batch
   solve over all states, prior, process increments and fixes. Check each
   prefix. Replay the [independent sequential PV reference](../../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_sequential/README.md)
   in test-only central gravity mode with its prior, noise, units and 30 s
   cadence, using 5 s substeps. Compare filtered rows only. Neither test
   validates J₂.
2. Independently differentiate the positive potential
   μ/r [1 − J₂ (R/r)² (3z²/r² − 1)/2] for acceleration. Use ≥80 decimal
   digits, Taylor integration and centred perturbations of all six initial
   components for the STM. Halve perturbations and integration tolerance
   until changes are below 1% of comparison limits. Check all five starts
   against the integration limits above and ≤2e−5 absolute STM entry error.
   Use these transitions and a high-precision dense Joseph update for a
   separate one-tick posterior reference.
3. For drift require ≤1e−8, for the external central case ≤1e−4 and for
   J₂ ≤0.05 in maximum absolute state error divided by reference marginal
   σ and factor entry error divided by reference row σ. Replay held-out
   ticks before expiry against ground RK4 at 30 s and separately DOP853.
   Require identical decisions when |NISground / 20.06 − 1| exceeds 1e−9
   for matched RK4 or 0.01 for DOP853. The latter allows for integration
   error. A 0.026 m offset at 5 m innovation σ can shift NIS near the
   threshold by roughly 2 × √20.06 × 0.026/5 ≈ 0.047 (0.23%).
   The 1% allowance is a test choice, not a bound on accumulated error.
   Publish each minimum margin and every near-tie. Score continuous
   differences on matching decision histories, replaying with a common
   acceptance mask after any split. Repeat the holdout gates unforced
   with the combined kernel.
   Log the first divergent tick, errors, uncertainty growth, NIS, edits and
   recovery. Identical prepared inputs across shared callers require bitwise
   agreement, including threshold cases.
4. Exercise age zero through 300 s, expiry at 360 s even with a good fix,
   persistent restart refusal and explicit restart. Cover every reason above,
   overflow, repeated tags and missing ticks. Check unchanged state on tick
   rejection and bitwise equality of predicted state and factor with an
   empty tick on fix rejection. Inject innovations along a whitened axis
   with squared length 20.06 × (1 ± 1e−6), test equality at the comparator,
   and inject 5σ and 100σ bursts through expiry.
5. Compare subtractive, Joseph and orthogonal updates with the information
   reference after a 300 s gap, with a 10 km prior and 1 cm position noise,
   and with same-axis PV correlation 0.999999. Require positive finite
   factor pivots, independent SVD directional variance checks within 1e−5
   relative to reference along each reference principal axis, and symmetry
   error and negative eigenvalue magnitude ≤1e−12 times the spectral norm
   on dense expansion. Record failures of the dense alternatives separately.
6. Start truth at fixture row zero for 1000 independent matched J₂ trials.
   Use T = 60 s, q = 1e−11 km²/s³ and filter h = 30 s. Use the independent
   high-precision Taylor propagator from step 2 for truth. Seed `:exsss`
   with `{617, 719, i}` for i = 1…1000. Draw six independent standard
   normals in state order per vector, multiplying by the positive-diagonal
   lower Cholesky factor of the indicated covariance. First add an R draw
   to truth for the prior mean with covariance R. At each tick propagate
   truth, add a discrete Q draw, then add a fresh R draw to that truth
   for the fix. Pair draws across methods. Disable editing. Over ten ticks use
   one terminal posterior NEES (squared state error whitened by L) and one
   fifth-tick pre-update NIS per trial. Require each mean in
   [5.787197, 6.216592], the marginal 95% χ²(6000) interval divided by 1000.
   These are approximate EKF checks with multiple comparisons, without a
   joint 95% claim. Separately drive stationary Gauss–Markov receiver errors
   with coefficient exp(−T/τ), innovation covariance (1 − exp(−2T/τ))R
   and τ = 60, 300 s. Report changes in NEES and edits on gated replays.
   Temporal correlation remains unsupported even at spacing τ.

Keep batch fitting, RTS, histories, windowed propagation, DOP853, UKF,
higher-fidelity forces, parameter estimation, multi-epoch clones, station
models, Earth-orientation transforms, Monte Carlo and evidence on the ground.
Receiver-to-inertial conversion on a disconnected target remains unverified.
Elixir/OTP retains supervision and local and distributed scheduling. Later
compare standalone, local and two-worker replay of whole independent arcs
before a separate target trial. Preserve ground entry points and allow
discarding the prototype without migration.

Attitude estimation needs its own evidence. A unit quaternion with a
[three-component multiplicative error](https://ntrs.nasa.gov/citations/20020060647),
gyro propagation and bias, and direction or star-tracker observations change
the state geometry, observability and update rates. The [attitude outage study](../../orbital_attitude/docs/outage_prediction.md)
saw its original two-second-window baseline fail all 256 ten-second outages.
A five-minute orbit result cannot establish attitude freshness or stability.

## Host experiment

Freeze the [v1 contract](navigation_contract.md) and all six acceptance tests
above before comparison. Require every numerical and resource gate to proceed.
Use 90-digit or better arithmetic for independent Taylor and information
references. Halve the Taylor tail tolerance from 1e−22 to 5e−23 in state units
and halve centred perturbations from 0.001 km and 1e−6 km/s, refining again
if needed. Apply the three conditioning stresses in drift so the batch
reference is linear. Score dense alternatives separately.

Include pre-return predictions and posteriors. Limit normalized state and
factor differences to 1e−6 against matched RK4 and 0.05 against DOP853.
Log the first bit difference, decision split, error above 1e−9 and limit
violation. After a split use the intersection of accepted fixes with both
gates off for continuous comparisons. Keep unforced scores separate.
Pair the correlated trials with a gated white baseline and report expiries.

Count profile and navigator together as persistent storage. Measure warm
single-thread release medians and ranges over at least nine batches with a
copy baseline. Require zero allocator calls. Audit an aborting host release
link with LTO, opaque inputs and an undefined panic sentinel for linked
size, stack including any red zone, square root and unfused arithmetic.
A pass permits proposing further research only.

### Host decision and reproduction

**Proceed to review of distributed replay only.** The combined 30 s RK4
filter passed the frozen host gates. Keep expiry after 300 s and the white
receiver assumption. Correlated fixes produced overconfident estimates even
at one correlation time between fixes. No operational, target or receiver
conversion claim follows. Ground estimation, scheduling and builds are
unchanged. Removing the [experimental crate](../../../crates/orbital_estimation_navigation) and its
workspace registration needs no ground data migration.

Run the following from orbital_estimation with the repository toolchain.
The first command runs the [ground comparisons](../../orbital_bench/dev/navigation_host.exs)
and unforced scoring together (about 8.4 s). See the [reference notes](../../../crates/orbital_estimation_navigation/dev/README.md)
for offline prerequisites. The oracle regenerates the committed rows (2.1 s).
The paired trials took 7.4 s. The last two checks took under two seconds
each with a warm build. All times are observations on one host.

```sh
ERL_FLAGS='+S 1:1' mix run ../orbital_bench/dev/navigation_step.exs host
cd ../../crates/orbital_estimation_navigation
uv run --offline --no-project --python 3.12.16 --with mpmath==1.4.1 python -B dev/oracle.py
cargo test --release --locked --offline --lib -- --nocapture
uv run --offline --no-project --python 3.12.16 python -B dev/trials.py
NAV_TIME=1 cargo test --release --locked --offline --test resources
python3 dev/audit.py
```

### Independent checks

The 96-digit information solve whitens the prior, each process increment
and available fixes before QR over all epoch states. Marginalize with the
last six rows of the inverse upper factor. Drift checked every prefix and
the exact rectilinear transition. The central case used eight filtered PV
rows in km with the fixture's prior, 3 m and 0.015 m/s observation σ and
q = 1e−12 km²/s³. These profiles exist only in unit tests.

| Comparison | Max state / σ | Max factor / row σ | Limit |
| --- | ---: | ---: | ---: |
| Drift including conditioning | 7.32e−11 | 3.74e−11 | 1e−8 |
| Central | 6.09e−9 | 1.01e−15 | 1e−4 |
| One-minute J₂ Joseph posterior | 0.000617 | 7.23e−9 | 0.05 |

For all five starts numerical differentiation of the potential agreed with
the Taylor acceleration within 1e−90 km/s². The series uses 96 decimal
digits. Halving the perturbations and tail threshold left the states
unchanged and shifted the STM by at most 9.05e−15. Against this reference
the largest 300 s RK4 errors were 0.02574 m, 0.02871 mm/s and 1.265e−5
in any STM entry. The one-tick Joseph test uses nominal prior and fix
covariances and a fixed nonzero innovation.

The table gives maximum relative directional variance error over the six
reference SVD axes. The dense comparisons use 53-bit matrix operations
with a common gain. All orthogonal pivots were finite and positive. Dense
expansion of the Rust factors was symmetric with no negative eigenvalues.
The alternative forms had relative asymmetry at most 1.92e−14 and no
negative eigenvalues in the symmetric part. Subtraction failed the 1e−5
directional limit on the precise fix.

| Drift stress | Orthogonal | Subtractive | Joseph |
| --- | ---: | ---: | ---: |
| 300 s gap | 1.46e−15 | 7.09e−16 | 3.17e−16 |
| 10 km prior, 1 cm fix | 7.48e−11 | 1.79e−5 | 5.26e−17 |
| PV correlation 0.999999 | 2.54e−10 | 1.88e−10 | 1.60e−11 |

### Held-out replay

Each cell scored 64/64 for establishment, coverage, returning acceptance
and recovery. Uncertainty columns give maximum √trace(Prr) in metres at
branch, before return and three fixes after return. RMS includes every seed.

| Start / age (s) | RMS m | RMS m/s | Branch | Coast | Recovery | Max return NIS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1200 / 60 | 6.323 | 0.03563 | 5.73 | 7.70 | 5.32 | 14.41 |
| 1200 / 300 | 14.649 | 0.04266 | 5.73 | 24.35 | 5.41 | 9.93 |
| 2400 / 60 | 6.994 | 0.03769 | 5.31 | 7.36 | 5.31 | 13.95 |
| 2400 / 300 | 15.980 | 0.04665 | 5.31 | 24.14 | 5.41 | 11.03 |

Both ground methods agreed on every decision. Each comparison counted
eight edits including repeated prefixes of coast and recovery runs. No
near-ties or limit violations occurred. A separate check simulated a split
on the first accepted fix of the first recovery trace. Dropping it on both
sides with gates off gave matched maxima of 3.22e−11 and 1.11e−15 for
state and factor. In traversal order
the first bit difference for both was seed 33, start 1200 s, age 60 s,
coast trace, tick 1. Matched RK4 state agreed there and the normalized
factor difference was 3.79e−16. It never exceeded 1e−9 in either measure.
DOP853 crossed 1e−9 at that first tick with normalized state and factor
errors 0.0005114 and 5.66e−9.

| Ground method | Minimum relative gate margin | Max state / σ | Max factor / row σ |
| --- | ---: | ---: | ---: |
| RK4 | 0.0252713 | 5.92e−10 | 2.05e−15 |
| DOP853 | 0.0257721 | 0.002204 | 3.49e−8 |

The [binary replay test](../../../crates/orbital_estimation_navigation/tests/replay_navigation.rs)
matched direct calls bit for bit, including refusals, malformed covariance,
gate edges, both outlier bursts, expiry and restart refusal. The comparator
accepts equality. An overflowing finite outlier was gated with infinite
NIS and a good fix succeeded one minute later. Numerical failure before prediction commit preserved
the old tag and counts. Correction failure retained the advanced prediction.

### Paired receiver trials

All 1000 trials per row reached the terminal sample without expiry.
Only the unedited white row is scored against the marginal intervals.
Stationary receiver errors share the prior draw and all subsequent
innovations across methods. Stronger correlation lowered NIS while raising
NEES. Counting fewer edits would miss the loss of consistency.

| Receiver | Terminal mean NEES | Fifth mean NIS | Edits over 10000 ticks |
| --- | ---: | ---: | ---: |
| White, unedited | 6.00577 | 6.10399 | 0 |
| White, gated | 6.00803 | 6.12021 | 23 |
| τ = 60 s, gated | 8.53278 | 5.63976 | 9 |
| τ = 300 s, gated | 14.01020 | 4.29635 | 2 |

### Host cost

M1 Pro, arm64 Darwin, rustc 1.100.0, default Cargo release. Each warm
batch repeats 60 prepared J₂ states 500 times on one thread with opaque
inputs and observable results. Discard one batch, retain eleven. The
copy baseline stays in both timings. Ground history above averaged about
349 µs per observation including preparation and history on a different
integration path. No end-to-end speedup is inferred.

| Path | Median µs | Range µs |
| --- | ---: | ---: |
| Copy | 0.00715 | 0.00714–0.00716 |
| Prediction | 0.608 | 0.606–0.611 |
| With accepted fix | 1.405 | 1.393–1.444 |

Counting allocator calls across the prepared replay and rejection paths
gave zero. The navigator including profile used 360 B, scratch 1488 B,
total 2456 B including prior, fix, tag and report.

The [static audit](../../../crates/orbital_estimation_navigation/dev/audit.py) used a separate
optimized fat-LTO abort link with opaque inputs, hardware fsqrt and local
byte-copy and zero helpers. No undefined symbols remained. Injecting a
panic failed the link on the sentinel. Code and constants occupied 9640 B,
9768 B including unwind information. No fused operations or red-zone
accesses appeared. The largest conservative stack sum was 688 B along
tick (272), correction (208), commit (208) and factor validation (0).
These bounds cover that linked image only. Retest compiler, math and
resource assumptions on any other build.
