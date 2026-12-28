# Scope after the guidance, estimation and wheel fault studies

For current decisions see the [integration review](shared_rust_gnc_integration_review.md).

**28 December 2026.** Permit two independent host studies, in priority
order. Test the attitude estimator in a separate recording and evaluate
orbit derivatives at guidance epochs. Keep the existing observation as
the baseline. Moving nadir tracking requires a positive navigation review.

This updates the [earlier review](shared_rust_gnc_review.md) under the
[shared Rust decision](shared_rust_and_flight.md#expansion-after-review).
Elixir/OTP retains distributed execution. Preserve ground APIs, artifact
identity, retry and resume. Shadow recommendations have no effects.
The [activation gate](v4_activation_gate_decision.md) and command authority
are unchanged. No hardware readiness or mission integration follows.

## Decisions

| Question | Decision and evidence | Remaining work |
| --- | --- | --- |
| Three-axis plant | **Keep in use.** The [recorder](../../packages/orbital_bench/native/observation/src/record.rs) advances the shared plant with true stops in `axial(false)`. The analytic path is the oracle. All [2,048 loaded recordings](../../packages/orbital_bench/dev/wheel_faults.md#results-and-decision) replayed exactly. | The reference stayed fixed. Test moving tracking [after navigation review](#moving-nadir). |
| Generated references | **No replacement.** [Geometry and cost passed](../../packages/orbital_bench/dev/guidance.md#results-and-decision) with synthetic derivatives and immutable clearance. | Supply synchronous derivatives, bind clearance to actual inputs and verify tracking through collection. |
| Attitude estimate | **Candidate test only.** The [filter](../../packages/orbital_attitude/docs/attitude_estimation.md#results-and-decision) reported a median statistical radius of 5,223 µdeg at one tick. A bias step escaped for 12 valid seconds. | [Test a separate grant](#attitude-estimation) and bound drift over the window. |
| Paired gyros (M3) | **No standalone integration.** [Both monitors](../../packages/orbital_attitude/docs/gyro_faults.md#results-and-decision) caught large primary steps. M3 missed common steps and suppressed a healthy primary on secondary faults. Coasting breached 0.05° during the 20 s outage. | Require a paired diagnostic in the estimator study. Disagreement alone cannot [identify the failed unit](https://ntrs.nasa.gov/citations/19770026259). |
| Precise rotor and drive flag (K-precise) | **Defer policy review.** Only the [precise combination](../../packages/orbital_bench/dev/wheel_sensing.md#results-and-decision) passed all three screens. An assumed exact drive flag detected stops. | [Verify delivery, health and precision](#recovery-and-timing) and repeat tracking under those limits. |
| Recording latency | **Keep the host screen.** [Contention trials](../../packages/orbital_bench/dev/recording_latency.md#decision) found 499 overruns in 60,000 loaded calls. Neither historical miss has a known cause. | Capture counters [at the next miss](#recovery-and-timing). Measure target deadlines separately. |
| Orbit navigation | **Reopen for derivatives only.** [Minute estimates](../../packages/orbital_estimation/docs/navigation_contract.md) cannot satisfy the nadir sample times. | [Check causal queries](#orbit-navigation) without extending validity or broadening the receiver model. |
| Onboard autonomy | **Hold.** [Tracking](../../packages/orbital_bench/dev/wheel_sensing.md#tracking-replay) changed all 256 complete torque-loss recommendations to defer and preserved the other 7,040. | [Verify knowledge and drift](#shadow-decisions) beyond the synthetic identity hold. |

## Sensor assumptions

Sweep declared simulation envelopes. Commit low, nominal and high values,
units, basis and citations with the study and fixture constants. Mark each
as a sourced range or a stress assumption. Exercise nominal and interacting
corners. Report adjacent passing and failing values or no crossing in
range. Do not infer an interpolated threshold. Libraries never fetch data.
No vendor sheets, catalog changes or device claims are needed.

- For gyros use IEEE 952 Allan variance terms (angle and rate random walk,
  bias instability). Include scale, quantization, saturation and latency.
- For [star trackers](https://ecss.nl/wp-content/uploads/2019/05/ECSS-E-ST-60-20C_Rev.2%2815May2019%29.pdf)
  separate bias, low-frequency spatial error and temporal noise across
  boresight and about it. Specify cadence, latency and availability.
- Convert encoder resolution and sample period to momentum error using
  rotor inertia. Include off and stuck sensors, drive flags stuck high
  or low, delay and shared loss of delivery.

The [small-spacecraft survey](https://www.nasa.gov/wp-content/uploads/2025/02/5-soa-gnc-2024.pdf)
(tables 5-5 and 5-9) gives context. Examples pair 6, 15 and 30 arcsec
cross-axis accuracy with 40, 150 and 200 arcsec twist under mixed sigma
conventions. Angle random walk examples include 0.01, 0.07 and 0.15 °/√h.
The [test inputs](../../packages/orbital_attitude/docs/attitude_estimation.md#sensor-stand-ins)
assume isotropic 11.5 arcsec noise. Propagating one independent midpoint
reading per second gives about 0.0397 °/√h (rate sigma × √(1 s) × √(3600 s/h),
converted to degrees). The 2.06 °/h prior standard deviation describes
initial bias uncertainty. It gives no measure of bias stability.

## Study rules

Freeze assumptions, inputs, numerical tolerances, availability criteria,
timing and memory budgets before scoring. Only the simulator and independent
scorer see truth. Retain failures and the first divergence. Require exact
same-build replay and [exact discrete outcomes across profiles](shared_rust_and_flight.md#numerical-identity).
For each candidate observation compare identical recordings standalone,
locally and on two BEAM workers. Require zero permissive differences against
independent ground scoring. Each study ends with a separate go/no-go
decision. Passing a study does not adopt its candidate.

## Attitude estimation

**First priority.** [Test the bounded attitude estimator][estimator] in a
regenerated observation feeding control and the shadow evaluator. Preserve
the baseline recording and grant. The [supplied bound](../../packages/orbital_bench/dev/observation.md#tracking-evidence)
of 50 µdeg (0.18 arcsec) and grant ceiling of 100 µdeg are synthetic.

For a separate experimental grant, allocate absolute knowledge error (AKE)
alongside control error, sample age, rate and drift. The 0.05° absolute
performance error (APE) limit alone cannot determine AKE. State each
[error index](https://ecss.nl/wp-content/uploads/2008/11/ECSS-E-ST-60-10C%2815November2008%29.pdf),
frame, axis, statistical interpretation, confidence and evaluation period.
Re-derive both allowances in the [tracking calculation](../../packages/orbital_bench/native/observation/src/tracking.rs).
It adds 50 µdeg and 10 µdeg/s on **every** future hold.

Compare M3 with no monitor on matched nominal, primary, secondary, common
and small steps and delayed returns. Preserve the twelve-second escape.
Measure detection delay, false-valid exposure, false suppression, pointing
and recovery. Assume independence only where declared. Do not select a
healthy channel from a disagreement.

Require unknowns to fail closed and useful nominal availability. Always
deferring fails. Score continuous containment, exceedance rates and drift
through collection. Neither Gaussian quantiles nor zero observed violations
establish deterministic bounds. Compare cost per tick with the existing walk,
including allocations, state and frame sizes. Decide whether replacement
warrants approval within the measured envelope.

## Orbit navigation

**Proceed to a separate host experiment only.** The
[force fidelity study](../../packages/orbital_estimation/docs/force_fidelity.md#results-and-decision)
found that 16×16 gravity and the correlated filter passed the four synthetic
arcs against a 20×20 field. Keep the recorded observation unchanged.
Check clearance and tracking through corrections before wider use.

**Earlier J₂ result.** The [independent full-force study](../../packages/orbital_estimation/docs/receiver_envelope.md#results-and-decision)
found no passing region. At 550 km the combined normal acceleration
from omitted forces produced 1.398 µdeg/s of rate error at identical
position and velocity. Separate gravity truncation from drag, radiation
pressure and third-body effects before reconsidering receiver changes. Keep the recorded baseline and the original host evidence
limited to its synthetic dynamics.

**Earlier study outcome.** The [synchronous queries](../../packages/orbital_estimation/docs/navigation_derivatives.md#results-and-decision)
passed both white receiver cases. Proceed to a separate moving-nadir host
experiment. Carry forward the loss of coverage after gated fixes and
the rate and availability failures under correlated errors. Keep the
baseline observation unchanged.

**Second priority, independent of estimation.** The guidance study meets
the [earlier reopening criterion](shared_rust_gnc_review.md#orbit-navigation)
for per-tick derivatives. The independent study above tests literature-based
scales. Solution correlation times remain stress assumptions.

[Test synchronous derivatives][derivatives].
Navigation owns read-only queries from the latest causal commit using its
[J₂ dynamics](../../packages/orbital_estimation/native/navigation/src/kernel.rs).
Compute acceleration from position and jerk from the gravity gradient times
velocity. Never interpolate toward a future fix. Preserve minute outputs
bit for bit and expiry at 300 s from last acceptance.

Supply J2000 position, velocity, acceleration and jerk in km and seconds at
every one-second nadir tick, both endpoints and exact diagnostic requests.
Require valid `RecordedEstimate` provenance, sample equal to now and inclusive
expiry covering now. Test correction jumps at joins, rejection, missing data,
nonfinite inputs and expiry. Return explicit invalid status without usable
derivatives when the contract fails.

Compare with [high-precision integration](../../packages/orbital_estimation/native/navigation/dev/oracle.py)
and a Kepler limit. Score full nadir attitude, rate and angular acceleration
under white and correlated errors, including position effects on h/r² and
roll tilt from normal velocity error. Report ns per query, allocations and
frame size. Decide whether the stream can support moving nadir.

[Mean terminal NEES](../../packages/orbital_estimation/docs/navigation_step.md#paired-receiver-trials)
rose from 6.01 to 8.53 and 14.01 with correlated fixes. This diagnoses
overconfidence and supplies no error multiplier. The new comparison uses independent
arcs. A measured temporal error envelope is still needed for adoption.

## Moving nadir

**Go for acquisition only under the original matched J₂ assumptions.** The
[matched study](../../packages/orbital_bench/dev/nadir_convergence.md#results-and-decision)
required two accepted corrections before the 180 s join. Both closed-loop
blocks passed with 254 and 255 executions out of 256. Keep the baseline
and reject collections spanning another join pending a continuous bound.

**Earlier no-go.** The [separate recording](../../packages/orbital_bench/dev/moving_nadir.md#results-and-decision)
passed physical tracking, availability and replay. Two pre-correction
rates missed the acquisition screen at 120 s.

**Permitted for independent synthetic receiver errors.** Regenerate a candidate
hold, slew and nadir sequence with three-axis feedback and a labelled
supplied estimate unless the estimator has independently cleared review.
Bind ground clearance to the actual inputs across intervals. Reject
uncovered between-tick crossings, changed acquisition states, correction
jumps that invalidate clearance and infeasible joins.

The baseline adapter accepts only the identity hold with zero derivatives.
Keep unsupported pointing unknown. Re-derive relative speed and growth
using reference rate and acceleration. Score reference accuracy separately
from physical tracking, settling, saturation and wheel margins. Require
continuous containment, replay and cost checks before reviewing adoption.

## Recovery and timing

The tracking veto closes one gap for the fixed hold under torque attenuation.
Reopen recovery review only with a rotor and drive envelope testing B at
≤0.00001 N m s error and its sample timing, independent D2 health and
delivery, latency, stuck states and shared gaps. Report crossing brackets
and repeat tracking under those bounds. Require measured limits before
changing policy. Keep the [recovery adapter](../../packages/orbital_attitude/docs/capacity_recovery.md)
test-only. Defer unloading and the executive.

Require full-grid p99.9 ≤5 ms and median ≤5 ms over 100 isolated repeats
of each miss. Disclose every miss and capture CPU time, context switches
and page faults at occurrence. Both historical cases passed isolated
retests. Profile unexplained CPU increases before changing allocation.
Measure scheduling, contention and missed deadlines on a representative
target before making timing claims.

## Shadow decisions

Reconsider [shadow scope](../../packages/orbital_resources/docs/shadow_decision_contract.md)
when the candidate supplies a knowledge bound with explicit statistical
meaning and a drift envelope through collection. Moving references also
need the moving tracking checks above. Verify outward rounding and
independent containment. Battery and recorder loads remain assumptions.
Test reversal, runaway and disturbances before extending fault coverage.
Any increase in authority requires [independent reserve protection](../../packages/orbital_resources/docs/shadow_observation.md#independent-safeguards),
fault and power protection, verified time and lease integrity and separate
approval.

## Reproduction

At review base `6a2c2c926` the observation tests passed and the release
nominal output matched byte for byte. Run from the repository root.

```sh
cargo test --locked --offline -p orbital_bench_observation
cargo build --release --locked --offline -p orbital_bench_observation
dir=packages/orbital_bench/native/observation/fixtures
target/release/orbital_bench_observation nominal "$dir/input.bin" | cmp - "$dir/output.bin"
```

The linked studies supply placement and performance evidence. This review
did not repeat those measurements.

[estimator]: https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue%20in%3Atitle%20%22Test%20the%20bounded%20attitude%20estimator%20in%20a%20regenerated%20observation%20under%20a%20declared%20sensor%20envelope%22
[derivatives]: https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue%20in%3Atitle%20%22Supply%20synchronous%20orbit%20derivatives%20at%20control%20ticks%20from%20the%20navigation%20estimate%22
