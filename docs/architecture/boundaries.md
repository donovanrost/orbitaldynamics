# Existing engineering boundaries

**Recommendation.** Keep the workspace, portable kernels and distributed ground
contracts. Test new scientific interfaces at the point where callers currently
supply an unwritten convention. Start with a typed orbit, a resource history
and one dependency cut in shadow geometry. These exercise three different
risks before any decision to reorganize libraries or publish new names.

This is a source and manifest review of the [baseline](https://github.com/donovanrost/orbitaldynamics/tree/9e61177247be518885a53608015a1e13d95c45c1).
The experiments below are proposals. The [scientific API requirements](../rust_foundations.md#scientific-api-requirements)
and [ground and flight decision](../feature_set/shared_rust_and_flight.md)
define the constraints.

## What the dependency graph tells us

The [workspace](../../Cargo.toml) and [owner register](../../crates/members)
agree on 57 members. Excluding the observation harness and test support
leaves 13 portable and 42 host libraries across 17 Mix owners.

| From | To portable | To host |
| --- | ---: | ---: |
| Portable | 10 | 0 |
| Host | 18 | 40 |

To reproduce the table, group the register's portable and host rows by
package name from their Cargo manifests. For each member count one edge per
direct entry in `[dependencies]` to another of those libraries. Exclude build
and development dependencies. Compare the second register column at both
ends to count the 32 of 68 edges crossing Mix ownership. Count each dependent
once when following paths transitively. This measures build relationships.
Execution frequency, binary size and public API exposure need separate evidence.

Two findings change how to approach consolidation.

- **A dependency count can hide an application.** Eleven libraries have no
  incoming or outgoing edge in that graph, including filter updates, targeting
  and contact routing. All eleven have direct consumers among the 41
  `packages/*/native/*/Cargo.toml` manifests. For example, the
  [estimation adapter](../../packages/orbital_estimation/native/estimation/Cargo.toml)
  composes multiple libraries. Across those 41 manifests, 35 reference at
  least one engineering library directly, collectively reaching 49 distinct
  libraries in one step. This includes optional builds and research paths.
  Check actual production dispatch separately.
- **A widely reused crate can pull in unrelated models.** Twelve engineering
  libraries directly depend on trajectory. Through all paths, 15 depend on
  orientation and 14 on J2. In particular, the [attitude force model](../../crates/orbital_attitude_simulation/src/forces.rs)
  asks trajectory for foreground disk geometry in its radiation pressure
  calculation. The [trajectory library](../../crates/orbital_trajectory/src/lib.rs)
  also supplies orbit clocks and zonal coasts. Consequently the simulator
  depends transitively on both Earth orientation and J2 even for an application
  supplying its own orbit. The runtime cost remains unmeasured.

## Follow the actual callers

### Propagating an orbit

[Ground sampling requests](../../packages/orbital_astro/lib/orbital/astro/propagators/numerical.ex)
enter through `Numerical.propagate_at/4`. Elixir validates the offsets,
descriptor, initial state and maneuver plan. [StateArc.collect/4](../../packages/orbital_astro/lib/orbital/astro/propagators/numerical/state_arc.ex)
selects prepared DOP853 arcs without maneuvers under explicit grid and
representation limits. Unsupported cases can return to scalar collection.
The [native adapter](../../packages/orbital_astro/native/numerical/src/lib.rs)
decodes inputs and drives a cursor on a dirty CPU scheduler. An integration
error must remain visible. A silent scalar retry could change the failure
class or published controller evidence. Ground reconstruction restores
the seed's metadata and adds each requested offset.

The [host solver](../../crates/orbital_astro_numerical/src/lib.rs) receives
a Cartesian pair of arrays with units in the field names. The force callback
may revisit or move backward in time during a trial. A model that advances
a mutable clock or charges a battery on every evaluation will produce
incorrect results. Keep frame, epoch and scale validation at entry. Permit
packed inner loops and commit coupled state only on accepted progress.
Keep independent scenario placement, original indexes and selected retry
batches in [ScenarioRunner](../../packages/orbital_astro/lib/orbital/astro/scenario_runner.ex).

### Projecting resources

[Campaign](../../packages/orbital_campaign/lib/orbital/campaign/planner/build_orchestration.ex)
and [replacement selection](../../packages/orbital_replanning/lib/orbital/replanning/repair_replacement_selection.ex)
call [ResourceProjection.report](../../packages/orbital_resources/lib/orbital/resources/resource_projection.ex).
OTP resolves eligibility, aliases and chronological order.
[Ordered.project](../../packages/orbital_resources/lib/orbital/resources/resource_projection/ordered.ex)
handles an empty history locally. For nonempty histories it packs produced
volume, offered volume and energy change into three consecutive doubles per
row and switches to dirty scheduling above 256 rows. The [binding](../../packages/orbital_resources/native/resources/src/projection.rs)
maps these values into the portable [projection](../../crates/orbital_resources_projection/src/lib.rs).

A watt-hour value can currently occupy a decimal megabyte slot without
a Rust type error. Even after distinguishing those dimensions, production
and offered service still have the same units. Preserve named roles and
test the packing order. The caller renders the successful prefix before
raising an arithmetic failure, so an earlier evidence error can take
precedence. Keep unknown state distinct from zero and planned service
distinct from confirmation.

## Provisional dispositions by family

These groupings describe responsibilities. They do not commit to crate
names, new dependencies or a release layout.

| Family | Disposition and reason |
| --- | --- |
| Time, rotation and frame data | Retain [checked rotations](../../crates/orbital_foundation_rotation/src/lib.rs) and [estimate tags](../../crates/orbital_foundation_estimate_tag/src/lib.rs). Refactor conversions at shared boundaries. [Orbit clock labels](../../crates/orbital_trajectory/src/ephemeris.rs) count 86,400 UTC labels per day. Treating their difference as physical elapsed time across a leap loses information. |
| Propagation, ephemerides, forces and access | Retain prepared providers and existing solver checks. Develop typed public state construction, then test the shadow geometry split. Preserve independent scalar and Nx comparisons. |
| Attitude, navigation, propulsion and advisory control | Retain bounded kernels and caller-owned clocks. Keep host plant, measurement generation and decision inputs separate. [Fixed observation evidence](../feature_set/fixed_advisory_integration.md) covers simulated advice only. |
| Power, thermal and storage | Retain model-specific solvers. Evaluate the [power loop](../../crates/orbital_mission_analysis_power_loop/src/lib.rs) proposal and commit protocol as a composition pattern. It already distinguishes midpoint forcing from initial temperature and defers durable changes. Test discarded proposals before extending this pattern. |
| Estimation, maneuver design and conjunction | Keep portable navigation distinct from host fits and filters. Review [collision integration](../../packages/orbital_conjunction/native/pc3d/Cargo.toml) separately. Its binding uses nalgebra and libm. Reusing these dependencies in workspace members requires explicit changes to the [dependency audit](../../tools/orbital_workspace_tools/test/orbital/workspace/cargo_test.exs) and offline provisioning. |
| Coverage, payloads, links and radiation | Evaluate embedded scans against the [native register](../feature_set/engineering_inventory.md#native-bindings-and-experiments). Extract independently verified physics while preserving optional builds, calibration and data provenance. |
| Contacts, scheduling, optimization and replanning | Keep discrete ordering, exact capacity debits and rejection evidence visible through the [contested calendar](../../examples/contested_schedule_consumer/README.md). Retain approvals, locks and publication in OTP. Do not impose derivative support on discrete selection. |

## Three reversible experiments

1. **Typed orbit.** Compare a thin checked entry point with generic arithmetic
   restricted to the smooth gravity law. Use the [dated replay](../../examples/propagation_replay_consumer/src/main.rs)
   and ground propagation as consumers. Reject reversed static transforms at
   compile time and inconsistent dynamic epochs at runtime. Include duplicate
   samples, a leap boundary and a singular input. Check analytic sensitivities
   separately from step selection. Retain the current cursor and history reader.
2. **Typed projection.** Construct validated quantities in the [external caller](../../examples/resource_projection_consumer/src/main.rs)
   and at native decode while retaining the existing binary layout. Test
   0, 1, 256 and 257 rows, reversed production and offer, malformed nested
   inputs and overfull initial storage. Verify successful prefix, first error
   and report identity. Compare preparation memory and full workflow time.
3. **Shadow geometry.** Compare leaving trajectory intact with sharing a
   smaller geometry implementation through the existing exports. Use the
   attitude force model and [solar generation](../../crates/orbital_mission_analysis_solar/src/lib.rs)
   as witnesses. Compare grazing, coincident, partial and invalid disks,
   visibility, torque and failure order. Measure clean build time, dependency
   closure and linked size. Keep the current placement if separation offers
   no meaningful gain in reuse or cost.

Before switching any production caller, declare tolerances and resource
budgets. Require exact same-build replay and exact discrete outcomes across
approved profiles. Exercise local and two-worker runs with reordering,
worker loss, selected retry and mismatched build rejection. Preserve the
previous route and checkpoint reader until rollback is verified. Run the
[affected checks](../../CONTRIBUTING.md#dev-loop), standalone consumers
and applicable portable target checks. Record each unsupported variant in
the owning issue. A regression in decisions, evidence or compatibility
blocks the switch.
