# Recorded observation replay

**Host simulation only.** A disconnected replay reproduced all command bits,
orbit estimates and shadow replies from one record. The nominal recommendation
was defer at 300 s and execute at 360 s. Losing orbit coverage by one nanosecond
inhibited the observation. A shadow reply never drives the plant or changes
a reservation, activity or ledger. Keep this experiment in bench until the
[component reviews](../../../docs/feature_set/shared_rust_and_flight.md) support expansion.

The [standalone consumer](../../../examples/fixed_observation_consumer/README.md) checks the fixed recording and separately regenerates observations with the measured host plant.

The [estimator candidate](estimator_observation.md) has its own grant and
sensor tapes. It leaves this replay and its supplied estimate unchanged.

## Reproduce from the repository root

```sh
cargo test --locked --offline -p orbital_bench_observation
cargo build --release --locked --offline -p orbital_bench_observation
dir=packages/orbital_bench/native/observation/fixtures
target/release/orbital_bench_observation nominal "$dir/input.bin" | cmp - "$dir/output.bin"
OBSERVATION_TIME=1 cargo test --release --locked --offline -p orbital_bench_observation --test observation_cost
OBSERVATION_TIME=1 tools/test --jobs 1 --only-changed orbital_bench -- --include integration test/observation_replay_test.exs
```

Read the bench log in the runner's log directory for timings. Omit the environment
variable to skip timing and RSS probes. The tagged trial starts two loopback nodes
with the [attitude runner](attitude_trial.md). Each supervised job runs whole
observations. Both workers run the nominal case. The handshake compares SHA-256
of the executable and input, and the adapter and runner module identities.
The recipe binds the selector list and tape to each index. Compare deterministic
ETF digests of the raw output against the standalone command, including error
records. Worker assignment, time and memory stay outside scientific results.
The Port accepts a big-endian four-byte length followed by the selector, a zero
byte and the input tape. A zero-length packet probes readiness. The reply has
the same length framing. No external service is used. On macOS both file and
packet modes reproduced the golden output under
`sandbox-exec -p '(version 1) (allow default) (deny network*)'`.

The [plan](support/observation_plan.ex) uses the resources catalogue's nominal
grant and explicit synthetic channel values. The CSV uses UTC seconds since noon 2000-01-01 UTC. The inertial J₂ step
uses elapsed intervals, so the absolute scale only fixes the origin here.
Convert UTC seconds 820929600
and the window endpoints with Epoch.convert! to GPS before subtracting.
Scenario zero is 820929618000000000 ns since noon 2000-01-01 GPS. The grant
opens at 360 s, closes at 390 s and requires 10 s. Expiry is 400 s.
Keep the samples and the simulated complete facts separate.

The [recorder](../native/observation/src/record.rs) perturbs the first seven
[full-force PV rows](../../orbital_estimation/test/fixtures/full_force_pv.csv)
with seeded normal draws, rounded to a billionth of a standard deviation.
The prior and six fixes use independent 5 m and 0.05 m/s axis errors.
In the axial control, run the [three-axis plant](wheel_faults.md) with 5 kg m² on each axis starting at 0.04 rad at rest.
Two axial wheels split demand equally. The other two axes must stay below
1e−15 N m. Reject projection errors at that tolerance, momentum residuals
at 1e−12 N m s and wheel magnitudes at 0.2 N m s. Hold the achieved torque
constant each second. Supply measured angle with 10 microdegrees bias and
±30 microdegrees noise, rate noise within 1e−7 rad/s, opposing axial
feedback biases of 1e−7 N m s and an identity inertial reference. The integer
knowledge bound is 50 microdegrees. Simulator state never enters the replay.

The recorder encodes the signed axial truth angle as twice the degree-11
alternating arctangent series at qz/qw. This avoids platform-dependent
last bits from atan2. The maximum absolute ratio is 0.020002668 rounded
up at the initial 0.04 rad attitude. The truncation error there is below
1.27 × 10⁻²³ rad. The recorder enforces |qz/qw| ≤ 0.021 and tests against
atan2 to 2 × 10⁻¹⁷ rad across that range including roundoff. The encoded
angle never feeds the three-axis plant or its measurements.

Regeneration is intentional only. To refresh the ground plan, set
`UPDATE_OBSERVATION_PLAN=1` on the focused bench test, review plan.bin,
then run `UPDATE_OBSERVATION=1 cargo test --locked --offline -p orbital_bench_observation --bin observation_record regenerate`.
A changed plan will fail the old tape comparison until regeneration. Review
all four files and rerun without update flags. Ordinary tests reconstruct
and compare the recorded bytes.

## Order and failure cases

At each second update [navigation](../../orbital_estimation/docs/navigation_step.md)
on the minute grid, starting with initialization. Map the committed tag through
ScenarioEpoch. Next run [control](../../orbital_attitude/docs/tick_contract.md)
on current estimates and references. Cache only the newest delivered wheel
sample for at most two seconds inclusive. Missing, invalid, stale or
out-of-range feedback suppresses control, with two consecutive usable
ticks needed to resume after acquisition. Never clamp excess readings. Invalid or stale attitude suppresses the command
and zeros wheel torque. Bad tick or estimate ordering ends replay.
A wheel sample after arrival or arrival after now sets the clock cause,
discards the delivery, preserves the cache and suppresses that tick.
Once tracking has begun, any feedback cause restarts recovery even
with stale or invalid attitude. Estimate faults alone pause the count
without starting or resetting it. This differs from the full closed-loop
caller. When estimate validation blocks preparation, wheel values receive
no range check that tick. Delivery flags and freshness still apply.
The final diagnostic sample at 370 s issues no hold. At 300 and 360 s assess
the [shadow frame](../../orbital_resources/docs/shadow_decision_contract.md)
using that tick's committed knowledge. No guidance or prediction bridges a gap.

The plan requires current orbit knowledge as a remaining timeline precondition.
Require valid quality, sample ≤ clock low and expiry ≥ clock high. When covered,
cap conditions validity by orbit expiry. Otherwise downgrade valid conditions
to invalid. Preserve missing or invalid quality, original sample, arrival and
value, including blocked and review. Label the composite as a reference
stand-in. Orbit lapse yields discrete_unknown and an unchanged slot. SHDW v2
does not evaluate orbit accuracy. Pointing separately requires an attitude
estimate sampled now and covering clock high.

| Selector | Change and expected result |
| --- | --- |
| nominal | Six accepted fixes. Window closed at the first check, ready at the second. |
| exact | Only the first fix arrives. The prediction still covers 360 s inclusive. |
| lapse | Same outage with high increased by 1 ns. Inhibit on unknown conditions. |
| expired | No fixes. Prediction expires at 360 s. Inhibit on unknown conditions. |
| before / overflow | Prior before origin / GPS addition overflow. Distinct errors, no decision. |
| stale | Age the attitude sample by a second. Suppress control and defer for unknown pointing. |
| fix | Increase the first measured x by 1 m. First navigation difference at 60 s. |
| rate | Increase measured z rate by 1e−4 rad/s at 17 s. First difference in body torque z. |

These selectors edit only the axial tape. The [braking study](wheel_faults.md#results-and-decision) regenerates later measurements separately. Selector edits keep later measurements
fixed. The [ground check](../test/observation_replay_test.exs) reconstructs
angular impulse, trapezoidal angle and wheel momentum from the command stream.
It scores axial truth at both hold endpoints and any interior zero of
angular velocity, independently of the projected envelope.
It checks Activity preconditions, resource traces and manual gates, plus hand
expectations for reasons, limits, deadlines and slot proposals. All execute
recommendations fit true resources and the attitude bound. No permissive
difference occurred. The two orbit failures inhibit and stale attitude defers
where the complete facts permit execution. Mutating the evaluator's orbit
position at 360 s fails the 50 m nominal study screen without changing replay.

## Tracking evidence

The [shadow gate](../../orbital_resources/docs/shadow_observation.md#tracking-through-collection)
keeps the 100 µdeg knowledge requirement and adds the braking study's
50,000 µdeg tracking ceiling. Equality with the tracking ceiling defers.
At 300 and 360 s assess a hypothetical immediate ten-second collection.
Only the latter is inside the grant. The fixed plan holds identity throughout.
Reject tapes with other poses (either quaternion sign is valid), nonzero
reference derivatives or invalid reference values. A direct assessment with
unsupported reference evidence marks pointing unknown. No later measurement
or future command contributes to the decision.

The [adapter](../native/observation/src/tracking.rs) uses the principal
rotation angle 2 atan2(‖qᵥ‖, |q₀|) against identity. Bound it by the smaller
of π and 2‖qᵥ‖/|q₀|, using π at a half turn. Apply next_up after each
rounded positive product, sum, square root and division, then multiply by
57,295,780 > 180,000,000/π, round upward again and take the integer ceiling.
Cap at 180,000,000 µdeg. This may charge a microdegree even at zero.
The same norm and scale bound measured body speed. Add 10 µdeg/s for
√3 × 10⁻⁷ rad/s component noise in aggregate. Require at least 50 µdeg
for the attitude sample. These are synthetic error limits.

For the [5I plant](../../orbital_attitude/docs/closed_loop.md#model-and-checks),
the gyroscopic term is orthogonal to angular velocity in
[Euler's equation](https://ocw.mit.edu/courses/16-07-dynamics-fall-2009/5e1d8699338146e5127080b880b906d6_MIT16_07F09_Lec28.pdf).
Speed increases by at most applied torque magnitude divided by five,
including from rest. Begin with X = estimated separation + knowledge bound
in µdeg and V = speed bound in µdeg/s. For each one-second hold use

    a = ceil((X + 50)/100) + ceil(26(V + 10)/100) + 1
    X′ = X + V + ceil(a/2)
    V′ = V + a

The [controller](../../../crates/orbital_attitude_control/src/evaluate.rs)
uses 2 sin(θ/2) ≤ θ, proportional gain 0.01 and damping 0.16.
Measured stored momentum contributes at most √(0.2² + 0.2² + 0.4²)/5
times measured speed, below 0.10. Allow the same future sensor errors and
one extra µdeg/s² for roundoff. The axial allocation splits Z equally.
Limits, stops, suppression, missed publications and any independent wheel
gain from zero to one can only reduce each applied component magnitude.
This covers partial or complete loss during a hold. It excludes runaway
or reversed torque, external impulses during collection, changes to gains,
sensor errors beyond the model and moving references. No monitor or abort
path follows from the projection.

Advance through the last possible end, rounding the number of holds up.
Use the largest (last) a as the speed growth bound for the entire interval.
Arithmetic overflow or more than eleven holds makes pointing unknown.
The scorer separately takes the maximum actual body torque magnitude over
each hold's stop-split segments. From true initial speed v and true angle
θ by atan2, speed throughout is bounded by v + torque/5 and angle by
θ + v + torque/10 in one-second units. Require containment by the recurrence
for every hold of both windows and strict tracking clearance on every
execute. See [grid results](wheel_sensing.md#tracking-replay).

## Private binary layout

All multibyte fields are little endian. Times are unsigned scenario ns except
signed GPS ns. Physical scalars use binary64. Model revision 2 fixes ordering,
units, wheel allocation, gains (0.1 rad/s, damping 0.8),
synchronous reference and explicit feedback stamps, and the final zero hold.
Revision 2 fixes diagonal covariance from `SIGMA` for all fixes. Only PV and
time are recorded per fix. An integration error discards the entire prefix.
The tested range errors occur at initialization or tick 1.

| File | Fields in order |
| --- | --- |
| plan.bin | GPS origin then two 1032-byte SHDW requests at 300 and 360 s. |
| input.bin | OBS, five bytes for format, tag, navigation, shadow and model versions (4, 1, 1, 2, 2), source byte 2 for attitude, reference and feedback stand-ins. Period and GPS origin, prior GPS tag and last acceptance, six J2000 PV components (km, km/s) and 21 packed lower factor entries. Six GPS-tagged fixes of six doubles each, both plan frames, a precision byte (like 0, precise 1), then 371 records of 309 bytes. |
| Tick | Now, attitude sample and inclusive expiry, quality byte, arrival, u64 bound in microdegrees, Hamilton body-to-inertial quaternion (scalar first), three body rates, four wheel momenta, feedback sample and arrival, feedback byte (absent, valid, invalid from zero, absent uses zero payload), missed publication byte, ten reference doubles (quaternion, inertial rate and acceleration). Repeat the feedback layout for the independent rotor. Append four motor impulses and the drive limit mask (16 with zero payload for absent). |
| output.bin | OUT and version byte 4, then 371 rows. Each starts with mode byte (active, terminal, stale, invalid, suppressed, recovering from zero), body and predicted reaction vectors, four requested and four limited torques in N m, four clip bytes (rating, envelope, momentum from low bit). Append four bytes for feedback causes (missing, stale, bad, clock from low bit), discard, remaining recovery ticks and miss, then selected sample and age (both u64 maximum if absent). Append five [alarm masks](wheel_sensing.md#measurements-and-alarms) in table order and five coverage masks, low bit first by wheel. Append navigation on minutes and assessment on request ticks. Errors replace the entire result with ERR, version 4 and IntegrationError code. |
| Navigation | 284 bytes. Attempt and committed report each have status, NIS presence and NIS. Version, health, mapped quality and source bytes, three u32 counts (accepted, rejected, missing), scenario sample and expiry, GPS sample and last acceptance, PV and packed factor. |
| Assessment | Coverage byte (covered, uncovered, invalid from zero), then the complete 418-byte shadow reply. |
| truth.bin | Seven true PV rows, then 371 sets of angle, rate and four wheel momenta in rad, rad/s and N m s. Only recorder tests and the ground evaluator use this file. |

## Evidence and limits

Apple M1 Pro arm64, macOS 26.6.2, Rust 1.100.0 default release, OTP 29.0.5
and Elixir 1.20.4. All nine selector outputs matched byte for byte on Rust
1.91.0 and 1.100.0, debug and release. Both use nearest-even binary64,
gradual underflow, separate operations and correctly rounded square root.
For another math profile require exact discrete outcomes and shadow bytes,
the [control limits](../../orbital_attitude/docs/dynamics_baseline.md#comparisons)
and [navigation J₂ limits](../../orbital_estimation/docs/navigation_step.md#host-implementation-proposal-and-acceptance)
(0.05 reference row σ for PV and factor entries), with absolute NIS difference
≤ 1e−9 × max(1, reference NIS). No other profile was tested.

Nominal position errors at whole minutes were 7.54, 8.08, 7.44, 10.49,
8.35, 5.43 and 6.57 m. Velocity errors ranged from 0.0241 to 0.0859 m/s.
Peak collection tracking error was 0.00001975 degrees. Maximum knowledge
error was 39.92 microdegrees. One pass establishes no covariance coverage.

The [current host timings and placement evidence](wheel_sensing.md#tracking-replay)
include both the feedback and tracking gates. The plan, input and output
use the revised shadow layout. Truth, window and declared resource loads
are unchanged.
The original analytic trajectory remains an independent test oracle.
The first divergent events for exact and lapse are navigation at 120 s,
expired at 60 s, stale mode at 360 s and header errors for before and
overflow. Nominal matches all bytes.

The [study review](../../../docs/feature_set/shared_rust_gnc_study_review.md) distinguishes permitted studies from longer-term gaps.

| Exercised | Stand-in or gap | Next evidence |
| --- | --- | --- |
| GNSS filter and tag expiry | One simulated orbit and independent noise | Test [synchronous derivatives](../../../docs/feature_set/shared_rust_gnc_study_review.md#orbit-navigation) under independent and correlated receiver errors. |
| Shared controller | Bounded noisy attitude and feedback | Test the [bounded estimator](../../../docs/feature_set/shared_rust_gnc_study_review.md#attitude-estimation) in a separate regenerated recording. |
| Reference tracking | Fixed inertial rows without guidance | The [guidance study](guidance.md#results-and-decision) needs synchronous orbit derivatives and clearance bound to the supplied inputs. |
| Torque and impulse | [Three-axis stops and feedback faults](wheel_faults.md) | Verify [rotor accuracy and independent drive health](wheel_sensing.md#results-and-decision) before changing recovery. |
| Shadow and resource checks | Synthetic grant, sampled conditions, declared loads and tracking envelope | Verify independent reserve veto and drift. Test exact outward rounding before accepting floats. |
| Local and distributed host replay | No executive, persistent lease protection or hardware | Review clock, restart and authenticated delivery faults separately. Measure stack and latency on a representative target before expansion. |

To remove the experiment, revert the bench caller, fixtures, workspace entry
and reviewed edges together. The existing kernels, planner and ground contracts
are unchanged.
