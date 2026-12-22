# Checkpoint-faithful motion replay

Current validation follow-up: [moving resource validation](moving_resource_validation.md)
now covers saved moving-wheel histories and changing phase power. Earlier partial
results below remain historical; current regenerated examples pass the declared
resource-accounting scope. Orbit/pointing geometry and continuous feasibility
remain outside that scope.


An unchanged execution checkpoint now follows the accepted parent's saved motion.
It does not plan a new return to idle. The state at the checkpoint includes the
actual modeled attitude, angular rate, battery, wheel and temperature state along
that route. Moving the planning boundary is not itself a spacecraft maneuver.

This fixes the integrated illumination example's earlier checkpoint artifact:
the 330-second and 350-second cases now both complete all six services, with value
150. Previously the synthetic terminal return caused the later checkpoint to lose
one service. The older assessment observation remains a historical record; new
results are in `checkpoint_replay_observation.json`.

## What execution preserves

Replay retains exact placements for completed work and executed activity prefixes,
and clips the saved incoming/inter-activity/terminal motion to the checkpoint.
Clipped phases keep their original evaluation clocks, angular acceleration and
mode. Repeated checkpoints do not restart a slew, insert braking or settling, or
change which electrical/thermal mode applies to the already executed prefix.
Path, torque and resource checks still run against the saved motion; copying a
route does not waive constraints or convert unsupported physics into support.

`execution_boundary` is a finite endpoint carrying the declared attitude and
angular rate between activities. Like an activity checkpoint, it may carry
nonzero rate only at an exact boundary. It is not permission to hold a rotating
spacecraft indefinitely. Actual activity checkpoints retain their existing
`activity_boundary` behavior and original request clock.

The study's optional `saved_motion` stores compact kinematic intervals, their
modes and a content-bound source snapshot identity. It contains no copied path
sample reports. Original phase clocks remain flat across repeated slicing rather
than nesting complete historical reports. Existing JSON/input size bounds still
apply; an oversized or unsupported representation cannot become a usable child.

## Committed motion and tentative demand

A contiguous motion block already underway must finish under its original
profile. If that block is acquisition ending at a service, the destination
activity keeps its exact asset, start and end as a protected reservation. A new
outage or mismatched boundary state requires review instead of silently aborting
or replacing it. Completion credit and static costs still occur at the activity
boundaries, not when acquisition begins.

A braking block followed by an idle hold commits only the braking block. It does
not automatically commit a later acquisition separated by that hold. Work whose
acquisition has not begun remains tentative. Matching saved future routes can be
reused when their endpoints still match; changed tentative placements use the
ordinary constructive feasibility checks. An ongoing terminal return preserves
its remaining motion before newly planned work can start.

State updates explicitly confirm following saved motion with
`motion_source_snapshot_id`, which must equal their parent snapshot identity.
Prediction and scripted execution stamp this for the spacecraft that follow the
parent at the boundary. A trailing skip excludes its owner from confirmation.
If every spacecraft recovers to its declared terminal, the script omits the field.
An unconfirmed maneuver on any other spacecraft yields
`in_progress_motion_unconfirmed`.
Confirmation is a declared fact, not an authenticated command acknowledgment.
Freshness/quality gates and attitude/rate continuity checks remain in force.
An acquisition already committed at an earlier boundary cannot later be declared
unexecuted without a separate abort contract.

## Explicit deviations and numerical scope

An unchanged step uses `follow_saved_parent_motion`. A step with skips uses
`follow_saved_parent_motion_except_declared_skip_windows`. Each skip means the
spacecraft never attempted the service. Group consecutive skips on each
spacecraft into one interval, starting at its preceding service end or the
replay start. A maneuver already committed at that start must finish first.

If a later service has begun by the checkpoint, the planner computes a new
approach to its exact start and resumes the saved route there. A service
starting exactly at the checkpoint still belongs to the future. Without a
later executed or running service, the spacecraft must reach its declared
terminal by the checkpoint. An infeasible recovery gives `invalid_step`.
Only this last case discards that spacecraft's saved future motion. Other
spacecraft keep their committed maneuvers and destination reservations.

Resources are integrated over the resulting joint replay. Rejoining the saved
attitude profile does not reset energy, wheel momentum or temperature. The
same checkpoint with and without a skip has identical per-spacecraft motion
and state evidence on unaffected assets, excluding fleet totals and identities.

Motion checkpoints may fall between saved resource samples; in-activity
checkpoints still require an exact saved pointing sample.

The numerical invariant is preservation within stated tolerances, not bitwise
identity of all sampled reports. Geometry-dependent power and disturbance inputs
still use finite resource integration cadences; splitting an interval can change
quadrature error. Tests include phase-specific electrical loads, signed wheel
momentum, repeated boundaries, a checkpoint between original samples, unequal
inertia and a non-principal-axis slew with a rotated initial attitude.

Independent chain validation reconstructs interval ownership, mandatory
destinations, source identities and execution inputs from parent artifacts without
producer motion/history helpers. Its separate Hamilton phase evaluator checks
checkpoint attitudes and rates (quaternion components within 1e-12 and rates
within 1e-8 deg/s). A coherent rehashed child-source phase mutation can pass
standalone scope checks but fails parent-derived chain validation. This still does
not independently establish full orbital/path physics or moving-wheel dynamics.
Varying phase-load battery histories also remain outside the existing independent
constant-power envelope; supported stationary cases continue to pass.

## Reproduce

```sh
MIX_ENV=test mix orbital.mission.operations \
  --scenario priv/studies/motion_checkpoint_operations.json \
  --output-dir tmp/motion_checkpoints
MIX_ENV=test mix orbital.mission.validate \
  --operations-dir tmp/motion_checkpoints --output-dir tmp/motion_checkpoints_check
mix test.fast test/orbital_dynamics/mission_analysis/operations/motion_checkpoint_test.exs
```

The eleven-checkpoint fixed-attitude example passes native lifecycle checks and
has explicitly partial independent validation for its moving/phase-load physics.
To rerun the integrated comparison, use the assessment command in
[constellation_assessment.md](constellation_assessment.md). Hardware parameters
remain synthetic. Successful original-profile continuation is supported; abort,
controller recovery and partial-service credit remain separate future contracts.
