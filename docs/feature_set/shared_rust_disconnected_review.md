# Disconnected fixed observation review

1 January 2027 · Host simulation · [Research decision](shared_rust_and_flight.md#expansion-after-review)

**The supported fixed case is ready for separate integration review.**
We found no permissive difference, duplicate release within the model,
plant-truth leak or operational effect. This result authorizes no expansion.
The check exercises a single advisory grant, a supplied inertial hold and the
unloaded axial plant. It does not establish active coverage through an outage,
validate a moving reference, or authorize execution. No recommendation changes
the schedule, contact allocation, spacecraft resources or control requests.

## What the plan can establish

Campaign's [timeline ranking](../../packages/orbital_campaign/lib/orbital/campaign/planner/timeline_ranking.ex)
and [build](../../packages/orbital_campaign/lib/orbital/campaign/planner/build_orchestration.ex)
and Replanning's [branch evaluation](../../packages/orbital_replanning/lib/orbital/replanning/strategy_branch_evaluation.ex),
[repair](../../packages/orbital_replanning/lib/orbital/replanning/repair_orchestration.ex)
and [replacement selection](../../packages/orbital_replanning/lib/orbital/replanning/repair_replacement_selection.ex)
call Resources' [report](../../packages/orbital_resources/lib/orbital/resources/resource_projection.ex).
OTP validates summaries, selects activities, orders by start, end and id
(missing times last, stable on full ties), applies policy and renders evidence.
[Ordered](../../packages/orbital_resources/lib/orbital/resources/resource_projection/ordered.ex)
packs each nonempty history for the [portable calculation](../../crates/orbital_resources_projection/src/lib.rs).
That switch replaced Elixir arithmetic in production. Neither shadow replay
nor the measured simulation replaces a production ground calculation.

The [five plans](../../packages/orbital_resources/test/fixtures/projection.txt)
start at 95 of 100 decimal MB and 9 Wh used on a 10 Wh battery. The image
adds 10 MB and costs 3 Wh. Reported contact delivery is zero.

| Prior contact | Final MB used | MB lost | Wh used |
| --- | ---: | ---: | ---: |
| None | 100 | 5 | 12 |
| 30 MB allocated or allocation unspecified | 75 | 0 | 14 |
| 30 MB tentative | 100 | 5 | 12 |
| Throughput absent | 100 | 5 | 14 |

Ignoring tentative service also ignores its energy cost. Approval cannot
turn an offer into delivery. [Replanning from samples](../../packages/orbital_resources/test/support/projection_cases.ex)
omits the hypothetical contact. With 95 MB confirmed the loss remains 5 MB,
even if the 2 Wh cost is confirmed. With 65 MB confirmed the image fits.
Absent usage without fallback stays unknown. Zero is a measurement. Initial
excess counts once. Imaging before service on a tie loses 5 MB and ends
at 70 MB. Reversing a full tie ends at 75 MB without loss.
From 14 Wh used, generation of 6 leaves 8 Wh used. A separate
[remaining-charge trace](../../packages/orbital_resources/test/projection_service_test.exs)
clips depletion to zero first and ends at 6 Wh remaining.

**Missing interface.** The trace accepts an initial epoch. Projection has
no sample-age admission and cannot distinguish equal summaries of different
ages. Resources and the integrating caller must bind separately confirmed
measurements, epoch, quality, uncertainty and provenance, and resolve
conflicts before constructing a view. There is no projection-to-shadow
conversion. The [fixed plan](../../packages/orbital_bench/dev/support/observation_plan.ex)
uses a different 100 Wh battery, with 49–51 Wh remaining, and 49–51 MB
recorded. Never pass planning debt as remaining energy.

## Containment and recovery

The [post-run checks](../../examples/fixed_observation_consumer/src/review.rs)
consume both real frames after simulation. The observer still calls the
[SHDW v2 evaluator](../../packages/orbital_resources/docs/shadow_decision_contract.md)
directly. Raw replies are audit data. Only an independently verified
successor can release a simulated recommendation in the continuity check.

| Challenge | Result and boundary |
| --- | --- |
| Freshness and capacity | Each resource accepts age 2 s, defers at +1 ns or missing, and rejects inverted or over-capacity bounds. At 30 Wh remaining, 95 MB used defers. Falsely labelling an optimistic 65 MB as measured permits execution. The evaluator cannot authenticate samples. |
| Input bounds | One grant, one slot, nine channels, 16-byte ids and 32-byte digests. Excess grants also conflict. The host port rejects a non-1,032-byte packet length before reading the body. The 418-byte reply is separate from orbit coverage. There is no general event queue. |
| Local ledger | Provision grant `grant`, digest `A`, sequence 8 and generation 1 independently. Verify the exact 67-byte consumed successor and independent high water 2 at the same simulated instant. Generation can reach its maximum once and cannot wrap. |
| Interruption | Before either write a trusted restart can retry. Either half written fails closed. After both writes a lost release stays lost. Ambiguous or unchanged readback closes the session. Reconnection cannot clear quarantine. |
| Redelivery | Reassembled consumed evidence inhibits. Stale ledger bytes, changed binding, wrong consumption or slot-only rollback fail closed. The [checkpoint caller](../../examples/shadow_continuity_consumer/src/main.rs) checks version independently of frame version. |
| Time | Retain clock high across admitted refusals and before writes. After the 360 s + 1 ns refusal, 360 s regresses even after restart. Missing clock inhibits. A missing retained floor can admit that older frame. |
| Trust failures | Joint rollback permits another release. Fabricated matching readback can release without a write. Serialization, immutable content, fresh reads, monotone time, independent high water and a complete revocation lease are caller assumptions. No durable storage or exactly-once actuation was tested. |

The [separate catalogue](../../packages/orbital_resources/docs/shadow_continuity.md)
covers 14 histories and 43 steps. Its 100 decisions give 66 agreements,
34 conservative differences and zero permissive differences. The
[worker check](../../packages/orbital_dynamics/test/support/replay_workers.ex)
reverses placement on two loopback peers, discards a completed result,
observes worker loss and explicitly retries the whole identified input.
It rejects duplicate, missing and mismatched results. Scenario replay can
reproduce the same bytes. This differs from restarting a grant inside a
history. No worker-local checkpoint or cross-machine guarantee is assumed.

## Independent observation checks

The [ground witness](../../packages/orbital_dynamics/test/support/fixed_observation.ex)
rebuilds both frames from the plan and checks every reply byte, including
labels, ages, unknown masks, limits, drift, signed margins and proposed
slot. The [ground comparator](../../packages/orbital_resources/test/support/shadow_study.ex)
uses complete activity preconditions, a manual time gate, trace limits
(within 0.001 mWh and byte) and continuous tracking. Across eight regenerated
and six recorded cases all 14 early assessments deferred at 300 s. At 360 s
there were eight verified executes, four inhibits and two defers. Six
differences were conservative and none permissive.

* The minute navigator updates before control and assessment. With the last
  fix at 60 s, expiry at 360 s is inclusive. Adding 1 ns to clock high or
  omitting all fixes inhibits. Orbit coverage ends at the decision clock
  for this check. It need not reach 370 s.
* Freeze the axial inputs before consulting replies. For recorded packets
  read quaternion w and z and gyro z at byte offsets 41, 65 and 89 in each
  309-byte input row (first row at byte 2658, zero-based).
  For regenerated runs inspect the same estimate fields at entry to
  [assess](../../examples/fixed_observation_consumer/src/observer.rs).
  Scaling 2|z/w| and absolute gyro rate by 57,295,780 gives about 23.532
  and 3.239 at 300 s, 12.839 and 0.329 at 360 s, including the fault case.
  Round up and add 10 to speed for sensor error. With the 50 µdeg allowance
  the [growth recurrence](../../packages/orbital_bench/dev/observation.md#tracking-evidence)
  gives (angle, speed, growth) of (24, 14, 94) and (13, 11, 84).
  The extra ns requires eleven holds and growth 109. Stale pointing
  suppresses control and defers with unavailable margins.
* Starting at 0.04 rad and zero rate, integrate applied axial torque over
  each hold using inertia 5 kg m². Check both endpoints and interior
  zero-rate extrema without resetting to plant state. Absolute limits are
  1e−12 rad, 1e−14 rad/s and 1e−15 N m s for individual wheel momentum.
  Peak error was 19.766 µdeg nominally and 20.396 µdeg with tracker loss,
  below 4,373 projected and the strict 50,000 ceiling. Score the original
  interval even if release is lost. Seconds 363–365 lack active holds.
  The half-second extension ends at 370.5 s. Terminal samples issue no hold.
* The [sensor](../../examples/fixed_observation_consumer/src/sensors.rs)
  sees truth. The observer receives labelled estimates, fixes and plans.
  Removing it preserves motion. Replaying identical packets with different
  hidden momentum and rate preserves frames and decisions while final angles
  differ by 0.37 rad. Hidden replay, the edited rate and recorded stale
  motion after 360 s are sensitivity checks only. Regenerate observations
  for physical claims. The host tick omits a general estimator bound and
  expiry handoff. Attitude simulation owns that gap before any change to
  the fixed 50 µdeg and 1,000 ns assumptions.
* The fault schedule tests missing, late, invalid and
  out-of-order feedback, the inclusive two-second cache limit and recovery.
  A missing tracker is distinct from a missed publication or scheduler
  deadline. The host cannot inject those latter events.

The first regenerated difference from the recorded projection occurred at
1 s, command byte 17. Maximum command difference was 1.63 × 10⁻¹⁸ N m
against 10⁻¹⁵. The first truth difference was 1.39 × 10⁻¹⁷ rad at 1 s.
The [recorded comparisons](../../examples/fixed_observation_consumer/README.md#reference-comparisons)
use separate tolerances for truth and impulse reconstruction. Any new
frame or reply mismatch reports the first byte and scenario instant.
Stop and preserve the input, build, expected result and observed state
before changing a calculation.

## Cost and remaining work

On Apple silicon with Rust 1.100.0 release, five warmed 100,000-call
restart, assessment and conditional verification runs had medians of
291–292 ns and p99 of 375–833 ns. The largest sample was 276,875 ns.
The isolated library allocation check passed with zero allocations.
Prepared input, session, pending and release occupied 16, 80, 464 and
448 bytes. The allocating host self-test took 0.25 s including startup
and used 3,063,808 bytes maximum RSS. These are descriptive measurements.
The [earlier assembly inspection](../../packages/orbital_resources/docs/shadow_continuity.md#cost-screen)
estimated 1,424 host and 1,280 Thumb bytes on the assessment path, excluding
caller, runtime and interrupts. Thumb compilation here supplies no execution
evidence. Separate [controller emulation](../../packages/orbital_attitude/docs/target_trial.md) does not cover this replay.
Hardware, independent monitors and real-time deadlines remain untested.

The [ordered projection](../rust.md#ordered-resource-projection) switches to
dirty CPU above 256 rows. This is a scheduling threshold, with no total
history bound. Earlier measurements found 27.242 ms median for 1,024 rows,
mostly benefiting from OTP preparation reuse. Eight 128-row histories
raised sampled process peak from 3.15 to 5.09 MB, excluding native and
off-heap storage. Resources owns retention profiling and the compatibility
decision for non-map throughput or capacity models. Preserve the existing
chronological exception and failed-prefix ordering until then.

The [interface review](../rust_interface_proposal.md) is complete. Attitude
still owns the [two-worker torque timing signal](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+two-worker+W3)
and [controller measurements](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+W3+W4).
Warm torque wall and kernel ratios exceeded 1.10. Controller W3 controls
were unstable and W4 worker wall and coordinator RSS variation remained
open. Repeat on quiet hosts with the original budgets.

Track work on the [GitHub roadmap](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Rust+engineering+migration+with+distributed+Elixir%2FOTP+execution%22) and record implementation evidence in the [component matrix](engineering_progress.md).
Components retains mass and mode loads, Attitude moving laws and clearance,
Astro and Lifetime propagation variants, Estimation and Maneuver Design
prediction and station keeping, Conjunction screening, Imager and Radiation
payload calculations, Mission Analysis relay and inventory, and Campaign
and Replanning candidate filters and feedback. Existing native extractions
and optional paths count separately from production ports.

## Integration handoff

This handoff records the state before composition. See the
[combined review](fixed_advisory_integration.md) for local evidence and
the remaining hosted verification.

1. Expose only a verified continuity release from the application loop.
   The current observer emits raw evaluator output for the audit.
2. Bind the battery and recorder channels to independently confirmed state
   with an explicit attestation policy. No projection-to-shadow path exists.
3. Agree with Resources on how summaries carry freshness evidence and how
   the caller rejects stale, conflicting or missing measurements.
4. Match the standalone run through public ground callers locally and on
   two workers with changed placement, explicit retry and measured costs.
5. Verify that revision in hosted builds and tests.
6. Reconcile the [inventory](engineering_inventory.md) and record the final
   verdict for production callers, standalone variants and outstanding ports.

Keep camera and moving studies on hold. Require separate review for any
new authority, device interfaces, persistence, protection or qualification.
Roll back these review tests, example checks and documents together.
No artifact, worker protocol or stored state migration is required.

## Reproduce from the repository root

Use each supported Rust toolchain (1.91.0 and 1.100.0) for the external
checks with only its binaries and system linker tools on PATH. Git mode
pins local HEAD. The checker stages hashed data and builds offline after
provisioning. TestPlan selects Cargo and Dynamics for the fixed example.
Run the integration tests explicitly for loopback evidence.

```sh
tools/check_rust_consumers
tools/check_rust_consumers --git
tools/check_portable_targets
SHADOW_TIMING=1 cargo test --release --locked --offline -p orbital_resources_projection -p orbital_resources_shadow_observation -- --nocapture
tools/test --jobs 1 --only-changed orbital_resources -- --include integration test/projection_service_test.exs test/projection_workers_test.exs test/projection_baseline_test.exs test/projection_binding_test.exs test/shadow_continuity_test.exs test/orbital/resources/shadow_host_test.exs
tools/test --jobs 1 --only-changed orbital_dynamics -- --include integration test/fixed_observation_test.exs
```
