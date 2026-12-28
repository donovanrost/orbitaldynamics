# Recorded observation replay

**Host simulation only.** A disconnected replay reproduced all command bits,
orbit estimates and shadow replies from one record. The nominal recommendation
was defer at 300 s and execute at 360 s. Losing orbit coverage by one nanosecond
inhibited the observation. A shadow reply never drives the plant or changes
a reservation, activity or ledger. Keep this experiment in bench until the
[component reviews](../../../docs/feature_set/shared_rust_and_flight.md) support expansion.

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
In parallel, integrate a 5 kg m² principal axis starting at 0.04 rad at rest.
Two axial wheels split demand equally. The other two axes must stay below
1e−15 N m. Reject projection errors at that tolerance, momentum residuals
at 1e−12 N m s and wheel magnitudes at 0.2 N m s. Hold the achieved torque
constant each second. Supply measured angle with 10 microdegrees bias and
±30 microdegrees noise, rate noise within 1e−7 rad/s, opposing axial
feedback biases of 1e−7 N m s and an identity inertial reference. The integer
knowledge bound is 50 microdegrees. Simulator state never enters the replay.

Regeneration is intentional only. To refresh the ground plan, set
`UPDATE_OBSERVATION_PLAN=1` on the focused bench test, review plan.bin,
then run `UPDATE_OBSERVATION=1 cargo test --locked --offline -p orbital_bench_observation --bin orbital_bench_observation regenerate`.
A changed plan will fail the old tape comparison until regeneration. Review
all four files and rerun without update flags. Ordinary tests reconstruct
and compare the recorded bytes.

## Order and failure cases

At each second update [navigation](../../orbital_estimation/docs/navigation_step.md)
on the minute grid, starting with initialization. Map the committed tag through
ScenarioEpoch. Next run [control](../../orbital_attitude/docs/tick_contract.md)
on synchronous messages. Invalid or stale attitude suppresses the command
and zeros wheel torque. Future delivery or malformed ordering ends replay.
The final diagnostic sample at 370 s issues no hold. At 300 and 360 s assess
the [shadow frame](../../orbital_resources/docs/shadow_decision_contract.md)
using that tick's committed knowledge. No guidance or prediction bridges a gap.

The plan requires current orbit knowledge as a remaining timeline precondition.
Require valid quality, sample ≤ clock low and expiry ≥ clock high. When covered,
cap conditions validity by orbit expiry. Otherwise downgrade valid conditions
to invalid. Preserve missing or invalid quality, original sample, arrival and
value, including blocked and review. Label the composite as a reference
stand-in. Orbit lapse yields discrete_unknown and an unchanged slot. SHDW v1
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

Only the original record is a closed loop. Fault edits keep later measurements
fixed. The [ground check](../test/observation_replay_test.exs) reconstructs
angular impulse, trapezoidal angle and wheel momentum from the command stream.
It checks Activity preconditions, resource traces and manual gates, plus hand
expectations for reasons, limits, deadlines and slot proposals. All execute
recommendations fit true resources and the attitude bound. No permissive
difference occurred. The two orbit failures inhibit and stale attitude defers
where the complete facts permit execution. Mutating the evaluator's orbit
position at 360 s fails the 50 m nominal study screen without changing replay.

## Private binary layout

All multibyte fields are little endian. Times are unsigned scenario ns except
signed GPS ns. Physical scalars use binary64. Model revision 1 fixes ordering,
units, wheel allocation, gains (0.1 rad/s, damping 0.8),
synchronous reference and feedback stamps, and the final zero hold.
Revision 1 fixes diagonal covariance from `SIGMA` for all fixes. Only PV and
time are recorded per fix. An integration error discards the entire prefix.
The tested range errors occur at initialization or tick 1.

| File | Fields in order |
| --- | --- |
| plan.bin | GPS origin then two 1008-byte SHDW requests at 300 and 360 s. |
| input.bin | OBS, five bytes for format, tag, navigation, shadow and model versions (all 1), source byte 2 for attitude, reference and feedback stand-ins. Period and GPS origin, prior GPS tag and last acceptance, six J2000 PV components (km, km/s) and 21 packed lower factor entries. Six GPS-tagged fixes of six doubles each, both plan frames, then 371 records of 209 bytes. |
| Tick | Now, attitude sample and inclusive expiry, quality byte, arrival, u64 bound in microdegrees, Hamilton body-to-inertial quaternion (scalar first), three body rates, four wheel momenta, ten reference doubles (quaternion, inertial rate and acceleration). |
| output.bin | OUT and version byte 1, then 371 rows. Each starts with mode byte (active, terminal, stale, invalid from zero), body and predicted reaction vectors, four requested and four limited torques in N m, four clip bytes (rating, envelope, momentum from low bit). Append navigation on minutes and assessment on request ticks. Errors replace the entire result with ERR, version 1 and IntegrationError code. |
| Navigation | 284 bytes. Attempt and committed report each have status, NIS presence and NIS. Version, health, mapped quality and source bytes, three u32 counts (accepted, rejected, missing), scenario sample and expiry, GPS sample and last acceptance, PV and packed factor. |
| Assessment | Coverage byte (covered, uncovered, invalid from zero), then the complete 393-byte shadow reply. |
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

Five release runs of 1,000 observations after 100 warmups gave median
127.58–128.03 ns/tick including navigation and assessment, and 58.21–58.42 µs
per observation including decoding and encoding. Screens were 1 µs/tick
and 2 ms respectively. The portable walk counted zero allocator calls.
State with scratch occupied 2,176 B, or 6,664 B counting tick, fix, two frames,
prepared frame and output against 16 KiB. Separate arm64 release prologues
(`otool -tvV target/release/orbital_bench_observation`) reserved 2,288 B
for step, 272 B for navigator step, 400 B for control evaluation and 416 B
for decision. These are individual frames, excluding host buffers and nested
calls. In-place composition reduced the step frame from 3,216 B. The host
replay frame grew from 5,664 to 6,576 B because the caller supplies a writable
copy of each request. No target stack or deadline inference follows.

Ten indexes per batch including two nominal replicas and two range errors.
Rates include executable startup, handshake and verification on running VMs.
All exceeded 10 cases/s. Latencies are for the dispatch containing each index.
ETF counts are job and scientific output bytes, excluding distribution framing.

| Placement, lanes per node × chunk | Wall ms | Cases/s | p50 / p99 ms | Job / output B |
| --- | ---: | ---: | ---: | ---: |
| Local 1 × 1 | 32.76 | 305 | 3.09 / 3.45 | 803740 / 369566 |
| Local 2 × 2 shuffled | 19.25 | 520 | 6.34 / 6.48 | 401875 / 369566 |
| Two peers 1 × 1 | 26.48 | 378 | 4.14 / 6.61 | 803940 / 369566 |
| Two peers 2 × 2 shuffled | 17.39 | 575 | 7.98 / 8.29 | 401975 / 369566 |

Port startup through readiness took 2.13–2.84 ms locally and 2.35–3.28 ms
on peers. With one warm Port per node, 1,000 serial nominal exchanges per
node yielded 10,134/s locally and 7,898 and 7,440/s on concurrent peers,
excluding dispatch. Post-loop RSS snapshots in KiB were 212448 local,
208304 coordinator, 89216 and 88736 peers and 1936 per child. These are
single-host observations without a speedup or peak memory claim.

The [observation review](../../../docs/feature_set/shared_rust_gnc_review.md) distinguishes permitted studies from longer-term gaps.

| Exercised | Stand-in or gap | Next evidence |
| --- | --- | --- |
| GNSS filter and tag expiry | One simulated orbit and independent noise | Repeat with correlated receiver errors and independent arcs. |
| Shared controller | Bounded noisy attitude and feedback | Validate a timestamped estimator under outages and recovery. |
| Reference tracking | Fixed inertial rows without guidance | The [guidance study](guidance.md#results-and-decision) needs synchronous orbit derivatives and clearance bound to the supplied inputs. |
| Torque and impulse | One analytic axis and ideal actuators | Compare three-axis wheel dynamics with saturation and feedback errors. |
| Shadow and resource checks | Synthetic grant, sampled conditions, declared loads and integer bound | Verify independent reserve veto and drift. Test exact outward rounding before accepting floats. |
| Local and distributed host replay | No executive, persistent lease protection or hardware | Review clock, restart and authenticated delivery faults separately. Measure stack and latency on a representative target before expansion. |

To remove the experiment, revert the bench caller, fixtures, workspace entry
and reviewed edges together. The existing kernels, planner and ground contracts
are unchanged.
