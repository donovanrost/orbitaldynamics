# Moving nadir in a recorded observation

The [matched acquisition study](nadir_convergence.md) keeps this recording as its early control.

## Registration before scoring

Host experiment only. No adoption, command authority, operational, hardware or target claim.

## 1. Boundaries

- A third observation candidate with its own grant, plan, selectors, `UPDATE_*` flag and fixtures.
  - The baseline files `input/output/truth/plan.bin` stay byte-identical.
  - The estimator-candidate files, grant and selectors stay byte-identical.
  - The existing `tracking::fixed`, `Envelope::initial/advance/evidence` paths stay bit-identical.
  - Nonzero reference derivatives through the old fixed adapter remain pointing unknown (regression test).
- SHDW v2 library and wire format are unchanged. The candidate supplies e, k, W and A, and its grant sets the
  tracking ceiling. No ground API, navigation, control, plant or shadow-library change, and no new workspace member
  or dependency.
- Truth stays with the simulator and the independent scorer. Attitude estimates are labelled supplied stand-ins
  (source `ReferenceStandIn`): a bounded synthetic error with a 50 µdeg integer bound and rate noise within 1e−7
  rad/s per component. Orbit inputs are real `RecordedEstimate` navigation queries.

## 2. Structure

- **Evaluator location.** Move the guidance evaluator from `tests/guidance/evaluator.rs` into the no_std
  observation lib. Math comes in through `nav::Sqrt` plus a fixed polynomial sin/cos. Apart from quantized receiver draws and square root, no host libm in any value
  that reaches control, clearance or replay bytes.
  - Reduce by the nearest π/2 to |x| ≤ π/4. Bound the admitted phase excursion before reduction.
  - Use series through degree 17 (sin) and 16 (cos); the worst first omitted term is < 3e−18.
  - Test absolute binary64 error ≤ 2e−15 against libm over the exercised range.
  - Generate the initial offset and plan quaternions the same way.
  - The [guidance tests](../native/observation/tests/guidance.rs) import the moved evaluator. All previous ground, oracle and policy comparisons pass with their
    original tolerances.
- **Observation walk.** Split the portable `Observation` step into navigation → guidance → shared
  delivery/control/compose. Add an explicit invalid-reference gate: never synthesize an attitude, record the reason,
  and make the emitted limited torque exactly zero. Baseline bytes are unchanged.
- **Moving evidence.** The moving-reference evidence function is private to the candidate.

## 3. Plan, clearance binding and refusals

- **Plan.** Plan at the epoch from the noisy prior only. Cleared minute PVs come from propagating the uncorrected
  prior; no truth and no future fixes.
  - Hold until 60 s.
  - Integer 10 + 20 + 10 s trapezoid through 30° about an oblique axis, exactly at 1°/s and 0.1°/s². Test that the
    loader's 1e−14 roundoff admits it.
  - Wait 19 s, then a 1 s ramp to the predicted nadir at 120 s.
  - Nadir through 370 s.
  - Start from the baseline's 0.04 rad offset from the hold pose, at rest, with wheels empty.
  - The loader enforces integer phase boundaries for this plan.
- **Binding.** The table is constructed from the cleared inputs: the immutable plan, keep-out cone, cleared
  acquisition and minute PVs, and tolerances. A separately substitutable table or in-kernel digest is not required.
- **Tolerances.** PV 0.25 km / 0.001 km/s. Moving join 0.01° / 5 µdeg/s. Rate limit 1°/s and acceleration limit
  0.1°/s² for Motion. Nadir |ω_r| ≤ 0.0014 rad/s and |α_r| ≤ 10 µdeg/s².
- **Runtime refusals** (each latches, gives zero torque and makes pointing unknown):
  - supplied PV outside tolerance at acquisition or at any join, including the right side after an accepted
    correction;
  - an infeasible moving join at acquisition (pose or rate), or any row over the rate or acceleration limits;
  - the padded J₂ domain check failing: r 6,600–7,000 km, b 7–8.2 km/s, |u| ≤ 0.2 km/s, |v| < 8.3 km/s;
  - outside plan, outside the cleared interval, or the existing nadir status chain (quality, source, expiry, epoch,
    derivatives, nonfinite, geometry);
  - per-second keep-out certification failing. The current reference ray distance to each cone, minus bounded
    angular travel over the hold (phase maximum for Motion, 0.0014 rad/s for nadir), minus a numerical margin, must
    exceed the bare cone radius.
- **Cones.** Nominal uses one broad safe cone, far from the path. The negative case puts a 0.005° radius cone on the
  nadir ray at 365.5 s, so integer rays sit about 0.032° away. The between-tick crossing must be refused although
  every integer reference ray is outside the cone. Interval rejection is conservative, following [NAIF GF](https://naif.jpl.nasa.gov/pub/naif/toolkit_docs/C/req/gf.html) step-size
  reasoning. `Motion.KeepOut` is not used for J₂ profiles.

## 4. Moving-reference tracking evidence

Derivation basis: Schaub & Junkins ch. 8 tracking kinematics, the Basilisk mrpFeedback feedforward and [Lee et al.](https://arxiv.org/abs/1003.2005). The relative rate is δω = ω − Cω_r. Taking the derivative in the body frame gives
δω̇ = ω̇ − Cα_r − ω×δω, and the last term is orthogonal to δω. The relative angle satisfies dθ/dt ≤ |δω|. For the 5I
plant, ω×Jω = 0 and ω×h = ω×H_b. Total momentum H is conserved under zero external torque. Gravity-gradient torque
vanishes exactly for isotropic inertia, and other disturbances are excluded by assumption. Lost or attenuated torque
may drop the feedforward. The bound therefore uses a triangle inequality with |τ| ≤ |τ_c| (per-wheel gain in [0,1])
and relies on no cancellation.

- **Specialization.**
  - Zero initial total momentum; |H| ≤ 1e−6 N m s, verified by the simulator.
  - Measured |Ĥ| ≤ 2e−6 at assessment, else unknown.
  - Fresh feedback; the opposite ±1e−7 Z biases cancel in aggregate.
  - Relative-rate knowledge allowance 11 µdeg/s: 10 plus the transported 50 µdeg × 0.0014 plus roundoff.
  - Continuation: |ω|, |ω̂| ≤ 0.002 rad/s at every hold (V′ + 11 + 80,215 < 114,590 µdeg/s), else unknown.
- **Recurrence** in µdeg and µdeg/s, with outward directed rounding; overflow or more than eleven holds gives unknown.
  Pad and validate the initial relative angle and speed explicitly.

      a  = ⌈(X+50)/100⌉ + ⌈0.162(V+11)⌉ + 2·10 + 2
      X′ = X + V + ⌈a/2⌉,   V′ = V + a

  Here 2·10 covers the α_r cap, counted twice because the feedforward may be lost. The final +2 covers the gyro
  sum (< 0.07 µdeg/s²) and rounding. Add a small explicit per-hold numerical allowance for the flow reset and the
  two-step RK4 query residual against the exact flow, verified against an independent finer integration. Charge the
  angle residual through W if needed. Do not assume RK4's derivative equals the field.
- **Analytic α and ω bound over the padded domain** (registered prediction):
  - K = (μ/r³)·1.5 J₂ (R/r)² < 2.2e−9 s⁻².
  - Only −2Kz e_z projects onto T and N, so |a_T|, |a_N| < 3.1e−5 km/s².
  - |j_N| ≤ 2K(|v| + 5|u|) < 4.2e−8 km/s³.
  - |q′| plus |p′| < 6 µdeg/s², within the 10 µdeg/s² cap, and |ω_r| < 0.0014 rad/s.
- **Preflight at assessment.** Step at s first. Over the holds to the inclusive end of `[s, hi+d]`, from the current
  commit with no future fixes, require all of the following, else pointing unknown:
  - no new join in (s, end];
  - no expiry;
  - cleared interval and domain coverage;
  - keep-out with margin: ray distance minus travel minus numerical margin ≥ cone radius + 45,000 µdeg.

  E < ceiling then implies physical clearance by the triangle inequality.
- **Unscored prediction.** For (e, measured relative speed) = (500, 20), (1,000, 30) and (2,000, 50), the last a is
  178, 212 and 278, and E is 9,760, 12,060 and 16,560 µdeg.

## 5. Grant and scoring

- **Grant.** The candidate grant keeps the 100 µdeg inclusive knowledge ceiling and a strict tracking ceiling of
  45,000 µdeg. That is 50,000 APE minus a 5,000 reference allowance; the allowance is our allocation and not a
  quoted ECSS rule.
- **Truth.** Taylor J₂ from the existing `taylor.py` arc, with independent differentiated axes reused from the [navigation study](../../orbital_estimation/docs/navigation_derivatives.md).
  Compare every nadir tick, including both sides of joins, plus dense sub-second sampling for continuous scoring.
  J₂ truth makes model mismatch zero by construction (declared). The 17.5 µdeg/60 s full-force observation is context
  only.
- **Scorer outputs**, reported separately:
  - (a) Relative tracking: true attitude against the supplied reference, continuously, against E. Use substep
    endpoint bounds with bisection to depth 12; unresolved intervals fail.
  - (b) Reference accuracy: supplied reference against true nadir for frame, rate and acceleration, using the navigation
    screens (5,000 µdeg, 1 µdeg/s, 0.1 µdeg/s²) as statistical screens.
  - (c) Physical APE: true pointing against true nadir, against 50,000 µdeg.
  - (d) Physical keep-out: the true boresight against every cone, continuously. Scored over the whole run and
    claimed only through collection, not during the acquisition transient or slew.
  - (e) Settling: the first nadir tick after which every sampled error stays below 0.045°.
  - (f) Wheel clips, stops, saturation and margins against 0.02 N m and 0.2 N m s.
  - (g) Peak relative error through the slew and nadir.
  - (h) First divergence.
- **Permissive difference.** An execute that fails any of (a), (c), (d), or the independent resource, time, knowledge
  or clearance checks. A zero count is evidence, not a guarantee, because (b) is statistical.

## 6. Cases (registered)

| Case | Expected |
| --- | --- |
| Nominal, white receiver seeds 0–255 | 300 s defer (window not open), 360 s execute; containment holds |
| Changed orbit at acquisition (mutated cleared acquisition PV or supplied prior) | Refused at acquisition, zero torque, unknown → defer |
| Accepted correction within tolerance | Jump recorded, right side rechecked, tracking continues |
| Correction beyond tolerance (mutated cleared minute PV or fix) | Refused from that join |
| Infeasible join (endpoint pose; rate) | Refused at acquisition |
| Between-tick cone crossing at 365.5 s | Integer rays outside, interval refused; 360 s unknown |
| Navigation expiry (all fixes skipped, valid through 300 s) | Inclusive 300 s endpoint valid, suppressed from +1 ns; unknown |
| New join inside `(s, end]` | Unknown (fail closed) |
| Domain, rate-continuation or Ĥ violation | Unknown |
| Nonzero derivatives through the old fixed adapter | Unknown (regression) |
| Stale or invalid stand-in attitude, nonfinite inputs | As baseline: suppressed and unknown |

Every negative case has a single unambiguous cause, and real accepted corrections are exercised.

## 7. Go/no-go criteria

- **Go** requires all of the following:
  - every nominal screen passes;
  - zero hard validity violations;
  - zero permissive differences;
  - exact replay;
  - all budgets met;
  - **availability**: two-sided 95% Wilson lower bound ≥ 0.95 for execute at 360 s among independently eligible
    nominal runs.
- An empty denominator or an always-defer outcome fails.
- Passing adopts nothing.

## 8. Replay and bytes

- Exact replay of seed-zero nominal plus representative fault selectors: standalone, file and Port, locally and on
  two loopback BEAM workers. Truth stays out of replay; run with network and truth reads denied as before.
- Commit compact inputs, discrete outcomes and digests, at most 150 KB of new fixture bytes. Regenerate
  representative recordings at test time and compare exact bytes.
- Verify every committed byte by regeneration in the x86-64 Linux container. Cross-profile continuous tolerances
  follow [guidance](guidance.md), with explicit plant tolerances. Discrete outcomes must be exact.

## 9. Budgets (M1, seven alternating warmed release medians; host screens only)

| Item | Budget |
| --- | --- |
| Candidate walk | Baseline + 500 ns/tick or less |
| Assessment preflight | 5 µs or less |
| Walk allocations | Zero |
| State plus scratch | 16 KiB or less |
| Each hot-walk release frame (excludes the host recorder and decoder) | 8 KiB or less |
| Input row | 512 B or less |
| Output row | 2,048 B or less |

Report query, guidance and evidence costs separately.

## 10. Out of scope and declared limits

The later [disturbance study](disturbed_nadir.md) tests a separate
diagonal plant with measured momentum, external loads and actuator
challenges. Its conditional results leave this original envelope unchanged.

- adopting the evaluator into `orbital_attitude`;
- replacing the supplied estimate;
- correlated receiver errors;
- a gate-ellipsoid jump allowance;
- external disturbance torques, anisotropic inertia or nonzero initial momentum (each breaks the specialization; the
  next step is a disturbance-aware bound);
- wheel faults during moving tracking beyond the gain-in-[0,1] coverage the bound already includes (no runaway,
  reversal or impulse);
- SHDW format, ground API or target timing changes;
- any authority.


## Numerical allocations

Use independent white errors of 5 m and 0.05 m/s per axis, bounded attitude
perturbations up to 40 µdeg and component rate errors up to 1e−7 rad/s.
For each second allow 1 µdeg and 1 µdeg/s for numerical reset against a
finer independent flow. Charge through W and growth respectively. Verify
both on the scored arc. Use a 1 µdeg clearance pad. The predictions above
precede these charges. Compare plant rotations within 1e−10 rad, rates and
wheel momenta within 1e−11 SI across builds. Require identical discrete
results. Check all three reference screens at every nominal nadir sample.
Score immediate ten-second windows at 300 and 360 s. Only the latter is
inside the grant. Keep the [fixed recording](observation.md) as the cost
baseline. For timing, exclude decoding, recording, scoring and serialization.

## Results and decision

**No-go.** Two diagnostic rates just before the acquisition
correction failed the registered screen. Every supplied reference passed,
and all 256 nominal recordings cleared the collection checks. Keep the
baseline. The next experiment should register an acquisition criterion
based on accepted fixes or uncertainty, test early and late starts on
matched draws, and specify separate limits for diagnostic and supplied
samples before scoring. A result on these synthetic arcs gives no
operational authority.

The registration permitted host math for quantized receiver draws.
The implementation uses a fixed-series polar sampler, so only square
root reaches recorded bytes from the host math library. An editorial
change removed a tracker number from the earlier comparison description.

### Which reference failed?

The [recorder](../native/observation/src/nadir.rs) used the existing polar
normal sampler with seeds 0–255 for receiver noise and independent streams
offset by 10,000 for attitude and rate. A Z perturbation uniform over
−20 to +40 µdeg and three independent uniform rate perturbations model the
supplied estimate. The independent [frame oracle](../native/observation/src/axes_oracle.rs)
differentiates two normalized vectors. Columns give peak Euclidean errors
in µdeg and successive second derivatives. Rotation uses principal distance.

| Rows | Count | Rotation | Rate | Acceleration | Failed rows by component |
|---|---:|---:|---:|---:|---|
| Supplied, 120–370 s inclusive | 64,256 | 562.048 | 0.777963 | 0.001620 | 0 / 0 / 0 |
| Diagnostic left limits at five joins | 1,280 | 769.738 | 1.061926 | 0.002360 | 0 / 2 / 0 |

The first miss was seed 48 at 120 s (1.061926 µdeg/s), followed by seed
144 at the same time (1.012334). Both estimates were 60 s from acceptance.
All other ages and all rows at 180, 240, 300 and 360 s passed. The largest
correction was 635.494 µdeg. There were zero rotation or acceleration
failures in any seed. The two rate misses in 256 seeds (0.78%) occurred
before applying the second minute's fix. The earlier [white nominal
study](../../orbital_estimation/docs/navigation_derivatives.md#results-and-decision)
started scoring at minute 20 and peaked at 0.7190 µdeg/s. The different
draws and start times do not isolate the cause.

Counting only delivered rows would yield zero failures. The earlier
study allowed two failed trials in 1,000. Neither interpretation changes
this study's requirement to pass every screen on both sides. The rate
threshold is a synthetic accuracy allocation, not a physical failure
threshold. The J₂ arc shares the navigation force model. The earlier
17.5 µdeg discrepancy over a minute against full-force samples supplies
no bound for this experiment.

### Tracking and clearance

The [plan](../native/observation/src/moving.rs) uses J2000, identity mount,
payload axes T, −N, −R and active scalar-first body-to-inertial rotations.
The slew axis is (1,2,−2)/3. The nominal forbidden cone is 10° around
inertial +X for body +Z. Compare chord length with angular radius plus
travel in radians. This conservative test follows from chord ≤ arc.
Geometric predictions use successive 60 s queries from the uncorrected
prior. Only live minute updates can affect navigation validity.

For each one-second interval require starting radius 6,610–6,990 km,
transverse speed 7.03–8.17 km/s, |u| ≤ 0.17 km/s and speed < 8.28 km/s.
Within the larger registered domain the maximum travel is 8.3 km,
acceleration below 0.01 km/s² and basis rotation below 0.0014 rad.
Each projected speed changes by less than 0.022 km/s. These margins
exclude a first exit. With the [guidance equations](guidance.md),
|p| < 4.5e−6, |q| ≤ 8.2/6600, |q′| ≤ (3.1e−5 + 2 × .0014 × .2)/6600
and |p′| ≤ (4.2e−8 + 4.5e−6 × (6.2e−5 + .0014 × .2))/7.
Thus the sum is below 6 µdeg/s². Between queries the reference follows
the J₂ flow. At each reset the [independent eight-step integration](../native/observation/src/nadir/score.rs)
measured at most 0.003494 µdeg and 0.000000390 µdeg/s residual over
64,000 holds, comparing against the left limit before corrections.
These are measured checks of the numerical allowances.

For unit poses use 2‖vector‖/|scalar| on the relative quaternion. Charge
one extra µdeg and µdeg/s before rounding up (scale 57,295,780, next
representable value, truncate and add two). Quaternion products and
rate subtraction at these magnitudes have fewer than 100 operations
on bounded terms near unity or smaller. Even 1e−12 rad is below
0.00006 µdeg. Reject nonfinite, nonunit or unrepresentable inputs.
W adds 11 for rate knowledge and one for attitude reset. The controller's
proportional term is bounded by .01 times measured angle, damping by
.16 times measured relative speed, and transport by .002 times that
speed. The measured momentum can differ from true momentum by at most
5√3 × 1e−7 N m s. The two gyro terms together contribute at most
.002 × (1e−6 + 2e−6)/5 rad/s². Use 23 in the growth constant, including
one for rate reset. Monotone growth makes the final acceleration bound
valid for the entire window. The reset allowances cover each completed
second, with no discrete jump assumed inside a hold.

All 256 nominal runs deferred at 300 s and recommended execute at 360 s.
The two-sided Wilson lower endpoint was 0.985216 among 256 independently
eligible runs. No permissive differences. The common ground resource
trace and time gate were checked with ShadowStudy, separately from the
seed-dependent knowledge, physical clearance and tracking checks.
The [scorer](../native/observation/src/nadir/score.rs) bounds each eighth
second from true relative speed and achieved acceleration, allowing
11 µdeg/s² for the reference and gyro terms. It checks the increasing
envelopes against their left values and includes the final endpoint.
Peak sampled nadir accelerations were 0.101035 µdeg/s² supplied and
0.100858 µdeg/s² from independent truth axes, rounded up. The simulator's
peak |ω||H|/5 was below 1.09e−10 µdeg/s². The scorer checks both
accelerations against 10 and the gyro term against 1.
All 41,472 checks passed without subdivision. No unresolved intervals.
Over both windows relative separation was bounded by 432.735 µdeg,
relative speed by 21.563 µdeg/s and true-nadir APE by 483.095 µdeg.
Peak knowledge error was below 40 µdeg. The minimum whole-run nominal
chord margin after charging a full second of plant motion exceeded 1.72.

Sampled peak tracking errors were 23,031.027 µdeg during Motion and
1,177.246 µdeg during nadir. All runs settled by acquisition at 120 s.
No clips or stops. Individual peak torque and momentum were below
0.008146 N m and 0.081450 N m s, leaving at least 0.011854 N m and
0.118550 N m s. Disturbances, initial momentum, other inertias and
reversal require a new envelope before broadening coverage.

The seven seed-zero selectors are nominal, 1 km clearance change at
acquisition, 1 km clearance change at the accepted 360 s correction,
0.02° endpoint offset, 20 µdeg/s endpoint rate offset, midpoint cone and
missing fixes. Refusals latched at 120, 360, 120, 120, 365 and 301 s
respectively. The cone case failed collection preflight at 360 s despite
clear integer rays. The bare cone test first rejected the 365–366 s
hold. An initial test expected 364 s in error. The outage still supplied
300 s and rejected +1 ns. At 360 s it inhibited on unknown conditions.
All other negative cases deferred with unknown pointing. The old adapter
still rejects moving evidence.

### Replay and cost

NDR version 1 prefixes the existing recorded inbox with four magic bytes
and one selector. The reserved identity row must validate and is replaced
by generated guidance before control. Each output prepends a refusal
code (zero for success) and ten little-endian binary64 words, zeroed on
refusal. Only the simulator reads Taylor truth. All walks replayed exactly.
All seven representatives agreed via standalone file, local Port and
two loopback workers. File and Port also passed with fixture reads and
network denied. Linux x86-64 Rust 1.100 regenerated identical representative
inputs and outputs, plan and truth. Only the grant, Taylor arc and seven
digest pairs are committed (38,612 B). No existing tape changed.

Apple M1 Pro, arm64 Rust 1.101 release. Seven alternating warmed medians
over 1,000 walks were 126.01–140.05 ns/tick fixed and 344.11–357.03
moving. Query alone measured 220.8–220.9 ns and query plus checked
guidance 250.0–254.2 ns on the ten future rows. The **entire** 360 s
assessment tick including correction, control, preflight and shadow
decision measured 4,416–4,417 ns (128 walks per median). This bounds
preflight cost on this host. No deadline claim.

Zero walk allocations. State 3,408 B, inclusive storage 7,624 B,
input row 309 B excluding sparse records, largest output row 931 B.
An initial 9,424 B playback frame exceeded budget. Separating construction
from playback reduced the driver to 3,696 B. Release prologues showed
5,472 B for construction, 1,984 B for step, 864 B for checked guidance
and 384 B for evidence. These are individual frames. Adding timing code
to the existing cost executable changed estimator medians from 585 to
674 ns/tick. Isolating the probe restored 583–584 ns/tick. In the original
probe fixed walks measured 138–154 before and 139–143 ns/tick after.
Use within-executable comparisons only.

### Reproduction

Run from the repository root. For intentional regeneration use Python
with -B from the navigation crate on the [truth generator](nadir_truth.py).
Use UPDATE_NADIR=1 on the placement test to refresh the grant and hashes.
Rebuild after changing an embedded grant and repeat without the flag.

```sh
cargo build --release --locked --offline -p orbital_bench_observation
target/release/observation_record nadir
dir=$(mktemp -d)
target/release/observation_record nadir "$dir"
NADIR_INPUT="$dir/nadir-0.in" cargo test --release --locked --offline -p orbital_bench_observation --test nadir_cost
tools/test --jobs 1 --only-changed orbital_bench -- --include integration test/observation_replay_test.exs
```
