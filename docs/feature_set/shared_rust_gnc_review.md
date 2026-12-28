# Scope after the integrated observation replay

For current decisions see the [integration review](shared_rust_gnc_integration_review.md).

**28 December 2026.** The [decision and study tracker](shared_rust_and_flight.md#expansion-after-review)
permits three host simulations in priority order. Each must end with a
go/no-go review. Keep the [pilot boundaries](shared_rust_pilot_review.md)
and existing ground APIs, artifact identity, retry and resume rules.
Elixir/OTP owns distributed ground execution. Shadow recommendations have
no effects. No change to the [activation gate](v4_activation_gate_decision.md),
command authority, hardware readiness or mission integration follows.

## What the replay established

The [recorded observation](../../packages/orbital_bench/dev/observation.md#order-and-failure-cases)
reproduced the scientific output for nine selectors standalone, locally and
on two loopback workers. At 300 s the nominal shadow reply deferred. At
360 s it recommended execution. In the outage case, moving the upper clock
bound one nanosecond past orbit validity inhibited the observation.
Stale attitude separately suppressed control and deferred the recommendation.
Ground checks found no permissive difference.

Only the original recording closed the loop. The fault edits reused later
measurements. The replay checked orbit coverage without judging orbit accuracy
or deriving attitude from orbit. One host and one simulated pass limit the claim.

| Area | Decision | Evidence and gap | Next step |
| --- | --- | --- | --- |
| Guidance | Proceed on host | [Fixed inertial rows](../../packages/orbital_bench/dev/observation.md) bypassed reference generation and clearance. | [Study 1](#guidance) tests a preplanned transition to moving nadir. |
| Attitude determination | Proceed on host | [Prediction](../../packages/orbital_attitude/docs/outage_prediction.md#results-and-decision) missed rate and delay criteria. Supplied measurements give no bias estimate. | [Study 2](../../packages/orbital_attitude/docs/attitude_estimation.md#results-and-decision) tested one filter. Review bias faults and the observation bound before integration. |
| Integration and fault recovery | Proceed on host | [Wheel recovery](../../packages/orbital_attitude/docs/capacity_recovery.md#decision-and-failure-map) improved with a test adapter that can hide faults. | [Study 3](#integration-and-fault-recovery) regenerated feedback after faults. |
| Orbit navigation | Hold | [Host checks](../../packages/orbital_estimation/docs/navigation_step.md#host-experiment) and placement passed. Correlation degraded consistency. | [Reopening criteria](#orbit-navigation) |
| Onboard autonomy | Hold | [Shadow checks](../../packages/orbital_resources/docs/shadow_observation.md#host-replay-decision) and placement passed. Input bounds remain synthetic. | [Reopening criteria](#onboard-autonomy) |

Freeze inputs, acceptance limits, timing and memory budgets before each study.
Keep truth with the simulator and independent scorer. Preserve failing inputs
and the first divergence. Require exact same-build replay, exact discrete
outcomes and [predeclared continuous tolerances](shared_rust_and_flight.md#numerical-identity)
across math profiles. A missed gate leaves the existing path in place.

## Guidance

The [bounded host study](../../packages/orbital_bench/dev/guidance.md#results-and-decision)
passed the geometry and cost screens and establishes a concrete per-tick
derivative requirement for [navigation review](#orbit-navigation).
Navigation remains on hold pending a separate decision. Keep the observation unchanged
until navigation can supply synchronous derivatives and the integration
gaps are reviewed.

**Study 1.** The following checks make a bounded experiment possible.
Evaluate one ground-approved table containing an inertial hold, a preplanned
slew and radial nadir. Return time-tagged attitude, spatial angular velocity,
angular acceleration and explicit validity. Freeze epoch, frame, mounting,
units, interpolation and motion limits. Keep route search, optimization,
keep-out clearance and approval on the ground. Leave the ground kernel and
the observation unchanged.

1. **Independent geometry.** Check constant attitude and zero derivatives
   during hold. Derive the slew angle and derivatives separately for
   acceleration, cruise, braking and the terminal rate ramp. A rest-to-rest
   slew alone cannot join moving nadir. Use the ramp in the
   [ground transition](../../packages/orbital_attitude/README.md#transitions) to match
   the endpoint rate. For Keplerian radial nadir with velocity-referenced
   roll, use the [Hill frame equations](https://hanspeterschaub.info/basilisk/_downloads/87af13293f726db92be69efb4350e9b8/hillPoint.pdf).
   With radius r, radial speed ṙ and specific angular momentum magnitude h,
   the rate about the orbit normal is h/r² and its derivative is −2(ṙ/r)(h/r²).
   Supply labelled synthetic recorded estimates with consistent position,
   velocity, acceleration and jerk. Analytic acceleration of the velocity
   direction needs jerk.
2. **Boundaries and intervals.** Compare each segment with those solutions
   and separately with [Profile.reference_many](../../packages/orbital_attitude/lib/orbital/attitude/profile.ex)
   at endpoints, both sides of joins and between ticks. Require continuous
   orientation and rate, allowing acceleration jumps. The right segment owns
   each join. Include the final endpoint. Compare rotations independently
   of quaternion sign and exercise a planned half turn. Dense sampling
   [can miss events](https://naif.jpl.nasa.gov/pub/naif/toolkit_docs/C/req/gf.html).
   Construct an analytic keep-out crossing between clear endpoints. Reject
   the uncovered interval and never extend clearance beyond its tested
   inputs or times.
3. **Invalid inputs.** Reject missing derivatives, stale or expired orbit
   data, singular roll, nonfinite inputs and times outside the plan or
   clearance. Return explicit invalid status without extrapolation. The
   harness skips control and applies zero simulated torque. Preserve actual
   [controller errors](../../packages/orbital_attitude/docs/tick_contract.md).
4. **Cost.** Measure nanoseconds per sample, allocations and frame size.
   [W1](../../packages/orbital_attitude/docs/dynamics_baseline.md#ground-performance-reference)
   recorded 111 ms for guidance and 79 ms for the kernel. A separate
   [disturbed-day profile](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Acomments+%22guidance+preparation+at+about+109+ms%22)
   put preparation near 109 ms. The stage boundaries
   differ. Any ground savings claim needs paired workloads, stage timings
   and allocation measurements.

Require agreement within the frozen limits, correct status on every fault
and passing replay and resource checks. Report peak inertia times angular
acceleration (J·α in body axes) and momentum demand against the
[braking and storage limits](../../packages/orbital_attitude/docs/capacity_recovery.md#where-torque-is-lost)
as diagnostics. Specify the derivative cadence and validity navigation would
need to supply before reviewing use in the observation.

## Attitude determination

**Study 2.** With two-second freshness, reuse failed 256 of 256 nominal
ten-second gaps. Both predictors passed pointing in all 256 but failed
residual rate and delayed delivery checks. Neither qualifies for adoption.
On the [one-second grid](../../packages/orbital_attitude/docs/outage_prediction.md#freshness-and-delay),
bridging B missing ticks after D ticks of delay requires freshness W ≥ D + B.

Freeze one biased gyro and absolute quaternion sensor model. Test one
[multiplicative extended Kalman filter](https://ntrs.nasa.gov/citations/20020060647)
with bounded caller-owned state. Track each sensor's sample and arrival
times separately. Exclude future observations. Require hard age, delivery
latency and health checks alongside covariance. Exercise known rotations,
sign flips, noise, delay, reordering, dropout, reset and discontinuous return.

Require seeded limits on sign-independent angle, rate and bias errors,
normalized estimation error squared (NEES), false-valid time and reacquisition.
Compare pointing and wheel margins against reuse and spatial reference-rate
prediction in matched closed loops. Separate estimator failures from plant
and control limits. Report pointing uncertainty in microdegrees for shadow
review. Replacing the supplied estimate requires another decision.

## Integration and fault recovery

**Study 3 complete.** The [braking study](../../packages/orbital_bench/dev/wheel_faults.md#results-and-decision)
met the research trigger only through cached or delayed readings outside
the noise band. No margin error exceeded same-wheel headroom, and no
margin trial hit a stop or resumed falsely. The measured-headroom limiter
keeps ideal stop residuals within twice the noise bound, explaining all
4,498 missed observable cuts in stress trials. The [independent indication comparison](../../packages/orbital_bench/dev/wheel_sensing.md#results-and-decision)
supports a conditional host review only for a precise rotor unit paired
with an assumed exact drive flag. Shared delivery faults hid stops.
The [tracking replay](../../packages/orbital_bench/dev/wheel_sensing.md#tracking-replay)
changed all 256 complete torque-loss replies from execute to defer.
The other 7,040 recommendations stood. Independent ground scoring found
no continuous containment failure under the synthetic hold assumptions.
A single recording exceeded its host time screen. Repeats passed.
Require measured sensor bounds and drive fault containment before a policy
change. No detector, unloading or executive is approved.

The [stopped-wheel study](../../packages/orbital_attitude/docs/capacity_recovery.md)
is complete. At nominal 65° the baseline recovered in 229/256 runs under
the extended criterion. The test adapter recovered in 256/256 in every
in-spec cell but can mask excess readings up to 0.0001 N m s. Keep it
test-only pending sensor evidence and independent fault detection.
[Emulated deadline misses](shared_rust_pilot_review.md#bounded-target)
used fixed feedback.

The registered experiment required the observation with the [three-axis wheel plant](../../packages/orbital_attitude/docs/closed_loop.md#model-and-checks),
true stops and baseline feedback checks. Inject a missed hold and delayed
or lost feedback around braking. Regenerate subsequent measurements from
the resulting motion, then replay each recording separately. Require an
undisturbed axial case matching the analytic control, conservation checks,
retained negative controls and exact tape agreement standalone, locally
and on two BEAM workers. Score true capacity, false resumes, suppression,
recovery time and pointing against the declared limits. Review independent
fault detection next. Unloading, an executive and target work remain deferred.

## Orbit navigation

**No further investigation now.** Keep the independent-error model and
300 s horizon. The [holdouts](../../packages/orbital_estimation/docs/navigation_step.md#held-out-replay)
passed. In [paired trials](../../packages/orbital_estimation/docs/navigation_step.md#paired-receiver-trials)
gated mean terminal NEES rose from 6.01 to 8.53 and 14.01 at correlation
times of 60 and 300 s. Placement agreement cannot calibrate covariance.

Reopen review with a sourced range of receiver standard deviations and
correlation times plus independent arcs, or a concrete need for per-tick
state and derivatives or a longer horizon. A minute-grid estimate with a
valid tag alone cannot supply the guidance stream. For correlated fixes,
compare Gauss–Markov state augmentation with a covariance overbound using
seeded NEES and normalized innovation squared consistency tests.

## Onboard autonomy

**No further investigation now.** The [host evaluator](../../packages/orbital_resources/docs/shadow_decision_contract.md)
matched all 100 hand labels with zero permissive differences against ground facts.
One million widening pairs preserved permission order. The replay used a
synthetic grant, declared loads and separate knowledge and tracking limits.
The stricter check only vetoes shadow recommendations for a recorded
inertial hold. Keep autonomy at host replay. The estimate, speed growth
and fault bounds remain model assumptions. No command or recovery change
is authorized. To reproduce the earlier comparison use the prior matched
recorder, evaluator and fixtures together.

Reopen review when the estimator or a resource simulation supplies sourced
uncertainty and drift envelopes in declared units. Require exact outward
rational rounding at boundaries and independent containment checks through
the observation window, including drift since sampling. Any authority
increase still needs an [independent reserve veto](../../packages/orbital_resources/docs/shadow_observation.md#independent-safeguards),
fault and power protection, verified time and lease integrity, and separate
approval. Execution, repair and scheduling remain outside scope.

## Reproduction

At review base `5a211a862` the host tests passed and the release nominal
output matched byte for byte. Run from the repository root.

```sh
cargo test --locked --offline -p orbital_bench_observation
cargo build --release --locked --offline -p orbital_bench_observation
dir=packages/orbital_bench/native/observation/fixtures
target/release/orbital_bench_observation nominal "$dir/input.bin" | cmp - "$dir/output.bin"
```

Placement, timing and memory results come from the
[recorded trials](../../packages/orbital_bench/dev/observation.md#evidence-and-limits).
This review did not repeat those measurements.
