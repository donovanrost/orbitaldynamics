# Fixed observation integration

1 January 2027 · [Application and reproduction](../../examples/fixed_observation_consumer/README.md) · [Research decision](shared_rust_and_flight.md#expansion-after-review)

**The supplied inertial observation passes local integration in simulation.**
Of 77 supported histories, 18 produced a verified execute recommendation.
None was more permissive than the independent physical comparison. The
application has no command interface. Hosted verification and the overall
migration verdict remain separate.

## From observations to a recommendation

The [measured loop](../../examples/fixed_observation_consumer/src/policy.rs)
updates minute navigation before evaluating the one-second controller.
Only instruments and independent scoring see the plant. The controller
receives a supplied reference, timestamped stand-in and cached wheel
feedback. The observer takes a labelled estimate, orbit tag and plan.
At 300 and 360 s the caller binds the two instrument samples before
assessment. Neither outcome nor ledger enters simulated torque, service,
schedule, approvals or resource updates.

Each grant has one 67-byte slot. The caller independently provisions
grant `grant`, digest `A`, sequence 8 and generation 1 (maximum minus one
for the exhaustion check). The [gate](../../examples/fixed_observation_consumer/src/advisory.rs)
retains clock high on admitted refusals and before writes, writes the
successor, advances a separate high-water cell and reads both back at
the same simulated instant. Only a verified Release can produce execute.
The 418-byte SHDW reply is generated separately for audit. No proposal or
raw reply appears in the recommendation stream.

A four-entry log admits two scheduled assessments and at most one
same-instant redelivery in these cases. Capacity and event order are
checked before assessment. A restart before either write can release
once. A single write, unavailable floor, stale binding or ambiguous read
fails closed. After both writes a lost release stays lost, even across
restart. The completed stream then reports defer and inhibit 128,
with no notice from the interrupted attempt. A delivered duplicate inhibits with mask 128. Reconnection at
365 s checks the existing session without clearing quarantine. Retaining
360 s + 1 ns across refusal blocks regression to 360 s. Generation can
reach the maximum once. Separate challenges exercise expired authority,
wrong version, corrupt evidence and rollback in the
[continuity catalogue](../../packages/orbital_resources/docs/shadow_continuity.md).

These are **caller attestations**. Joint rollback can repeat a release.
Forged readback can release without writing. Losing the floor and claiming
a fresh start can admit older evidence. Immutable grant content, a complete
lease, serialized decisions, trustworthy clock and independent fresh reads
are assumptions. No durable storage, authentication, exactly-once actuation,
general scheduler, independent fault monitor or device was tested.

## What the instruments establish

The [binding policy](../../packages/orbital_resources/docs/shadow_decision_contract.md#confirmed-samples-in-the-fixed-application)
admits at most two reports per channel and preserves independent sample
and arrival times. The nominal bounds are 49–51 Wh remaining and 49–51 MB
used. At age 2 s either channel still qualifies. Another nanosecond defers.
At 30 Wh the 10 Wh demand leaves the required 20 Wh. At 29.999 Wh it
misses by 1 mWh. Unconfirmed, malformed and conflicting readings cannot
substitute for an absent channel. The age of a legacy plan summary is
unknowable. The downstream application owns this attestation policy.
A second caller with the same policy would justify reviewing a reusable
Resources interface.

| Evidence | Planning or physical check | Advisory at 360 s |
| --- | --- | --- |
| Allocated 30 MB, zero delivered | Production projection predicts 65 MB before imaging and 75 MB after | Projection alone defers |
| Confirmed 95 MB, with or without the offer | 105 MB demand exceeds 100 MB by 5 MB and misses the free reserve by 25 MB | Defer |
| Independent receipt for 30 MB and a fresh 65 MB reading | State trace confirms 95 − 30 = 65 MB. Imaging leaves 25 MB free | Verified execute |
| Planning debt labelled confirmed | The wrong instrument, Wh-used unit and 10 Wh capacity fail validation | Defer, battery unknown |
| False confirmation of 65 MB when 95 MB is used | Physical check defers, demonstrating the trust failure | Audit-only negative control, rejected by the recommendation CLI |

The planning battery starts with 9 Wh used on a 10 Wh basis. Its 14 Wh
used after contact and imaging describes debt. The 100 Wh grant requires
a separate remaining-charge reading. A false recorder claim that matches
device, witness, unit and capacity passes these structural checks. Neither a plan nor a checkpoint
constitutes a measurement.

## Independent results

The [ground test](../../packages/orbital_dynamics/test/fixed_observation_test.exs)
hashes the executable and input files. It reconstructs both frames, every
reply byte, the binding and ledger records and the publication stream.
It calls Activity preconditions, ResourceStateTrace and ResourceProjection
locally and on two loopback peers. It reverses placement, loses a completed
result, observes worker termination and explicitly reruns the whole identified
scenario. A retry reproduces the same evidence. It does not resume a
worker-local grant. The peers share a machine and filesystem.

The earlier 14 histories retained 28 assessments, eight executes, six
conservative differences and zero permissive differences. All 23 legacy
binary selections matched their frozen bytes. In the additional supported
histories the 154 raw assessments gave 82 matching defers, 27 matching
executes, 42 conservative defers and three conservative inhibits.
Nine of those 27 raw executes never reached publication. The deliberate
false confirmation is excluded from those counts. The first ground
fixture attempt returned 95 MB and 9 Wh unchanged because its activities
lacked the summary's spacecraft id. Binding all three activities to the
same subject restored 75 MB and 14 Wh without changing the expected
values or any production code.

The [physical witness](../../packages/orbital_dynamics/test/support/fixed_observation.ex)
integrates applied torque from the original state through collection,
including interior extrema even after interrupted releases. Absolute limits
are 1e−12 rad, 1e−14 rad/s and 1e−15 N m s per wheel. Resource trace
limits agree within 0.001 mWh and byte. Discrete checks are exact.
The [original comparison](../../examples/fixed_observation_consumer/README.md#reference-comparisons)
records the first continuous difference. Peak error remained below
4,373 µdeg and the strict 50,000 µdeg ceiling. Missing tracker delivery
at 363–365 s means three inactive holds. The partial run ends at 370.5 s.
Orbit validity covers only the decision clock. Changing hidden state
while replaying the same packets preserves frame and recommendation
bytes. That check cannot establish physical tracking for changed motion.

## Measured limits

Apple M1 Pro, macOS arm64, Rust 1.100.0 release. Each row used 100 warmups
and 500 timed in-process runs from decode through pre-sized audit encoding.
The comparison used the original simulated profile in the same session.
New profiles include catalogue lookup. These are observations, with no
speedup or deadline claim.

| Run | Median µs | p99 µs | Maximum µs |
| --- | ---: | ---: | ---: |
| Original simulation | 268.542 | 433.709 | 436.208 |
| Integrated nominal | 271.792 | 386.792 | 393.583 |
| Confirmed 95 MB | 271.709 | 280.375 | 304.500 |
| Before-write retry | 272.125 | 282.250 | 298.333 |

A counting system allocator saw 32 calls including frees per run in each
case. The standalone self-test used 3,031,040 bytes maximum RSS. Five
warmed runs of 100,000 mixed pairs of bindings and assessments, including
session initialization, took 750–791 ns median and 1,083–1,084 ns p99 with
zero allocator calls. Maximum observed time was 83,125 ns. All screens
were below the investigation thresholds of 1.2 times baseline median,
1 ms full p99, 10 µs isolated p99 and 8 MB RSS.

Gate, one two-channel input and observer occupied 448, 368 and 1,872
bytes. Release assembly prologues reserved 9,424 bytes for the host tick,
1,264 for gate assessment, 2,448 for an attempt and 512 for recording.
These individual frames exclude deeper callees, runtime and interrupts.
The host allocates diagnostics. Thumb compilation checks portable libraries
only. The [prior stack estimates](../../packages/orbital_resources/docs/shadow_continuity.md#cost-screen)
do not measure this host application or target execution.

One complete ground check of the 78 additional jobs took 5.00 s including
peer setup, local execution, both placements and recovery. Local jobs
took 7.75–19.25 ms including separate audit and publication processes.
Coordinator VM memory sampled after assembly was 84.4 MB, excluding
children and peers. Encoded jobs and results were 448,631 and 15,081
bytes. These samples are neither peak memory nor physical network costs.

## Product review

The [inventory](engineering_inventory.md#package-coverage) covers all 48
Mix projects and 2,854 tracked library source files. The 41 package-local
native roots comprise 39 bindings or helpers and two research targets.
The workspace has 13 portable and 42 host libraries, test support and a
bench harness. The [progress matrix](engineering_progress.md) records
individual variants and the [native register](../rust.md#remaining-native-roots)
distinguishes optional builds, adapters and remaining embedded kernels.

The required production arithmetic switch here is the ordered projection
behind Campaign and Replanning. The [caller map](shared_rust_disconnected_review.md#what-the-plan-can-establish)
identifies the public report, OTP ordering, resource selection and evidence.
The minute navigator, supplied estimate, measured controller and simulated
continuity add standalone evidence only. OTP still owns distributed work,
charging, retries, artifacts and publication. Phoenix retains presentation.

The inventory and deferral reviews cover all seven domains. Each has
completed implementation slices and further work to scope. The first
substantial [mission planner](../../examples/mission_planning/README.md)
and this fixed simulation demonstrate downstream callability. The table
separates representative production switches from standalone or optional
paths. The progress matrix above lists the individual variants.

| Domain | Delivered scope | Remaining work, owner and reason |
| --- | --- | --- |
| Spacecraft resources and models | Production projections, recorder and declared power and thermal batches | Resources must preserve malformed-model failure order and profile high-fanout retention. Components mass and mode loads and Mission Analysis scalar coupling need callback ordering and detailed evidence. |
| Attitude planning and pointing | Production fixed-axis phases and directional limits. Measured control remains standalone | Attitude retains moving laws, clearance, motion preparation and articulation pending independent bounds. Preserve [two-worker torque and controller timing work](shared_rust_disconnected_review.md#cost-and-remaining-work). |
| Propagation and environment | Production adaptive arcs and catalog batches. Direct station search is standalone | Astro, Foundation, Orbit Data and Lifetime retain fleet, variational and discontinuous arcs, time and catalog variants, embedded MSIS and ocean loading, and lifetime ensembles pending provider and batch validation. Preserve RK4 and Nx references. |
| Estimation, maneuvers and conjunctions | Production fits, filter updates, targeting and budgets. Minute navigation remains standalone | Estimation, Maneuver Design and Conjunction retain prediction, process noise, smoothing, station keeping and screening pending covariance and admission evidence. Collision probability remains in its native binding. |
| Events, coverage and payload physics | Production fixed-site access and pass integration. Indexed reflector reuse is optional | Events, Mission Analysis, Imager, Link, Transceiver and Reflector retain dense detectors, discovery, footprints, beam paths, RF and atmosphere with provider callbacks. Events crosslink, Coverage grid, Link optical and Radiation dose kernels need separate extraction and fixtures. |
| Contact allocation and scheduling | Production station packing and shared demand. Network routing reuses extracted native code | Contacts and Mission Analysis retain relay selection, route frontiers, inventory and deadline accounting to preserve ordering, charging and proofs. Keep independent scalar scheduling checks. |
| Campaign optimization and replanning | Production generators, scoring, feasibility and repair ranking | Optimization, Campaign and Replanning retain exceptional arithmetic, stochastic generation, filters, observation matching and feedback pending reproducible ordering and acceptance evidence. Retain lifecycle and locking in OTP. |

The standalone application objective is demonstrated for this fixed case.
The wider migration remains partial. Keep moving-reference research paused
and the disturbed moving replay conditional on both tracking and camera
evidence. This result authorizes no new research, deployment or operational
authority. Roll back the application, test support, registrations and
documents together. No persisted artifact or worker protocol changes.
