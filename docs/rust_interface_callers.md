# Rust interface proposal · caller map

Part of the [proposed contract](rust_interface_proposal.md). Each row maps today's
entry point to the proposed one or identifies a check that stays independent.
Paths are relative to the repository root. Expand braces as alternatives.
`C/x` means `crates/orbital_x`, `N/p/x` means `packages/orbital_p/native/x`,
`E/x` means `examples/x_consumer/src/main.rs`. Within each group, module names
are relative to its `src/` and end in `.rs` unless a different path is shown.

## References and vehicle data

The reference and vehicle migrations are complete. Arrows here record the changes.
All typed tracking callers import `Reference` from rotation. Control owns
`decode_reference` and the ten-word row. The observation axes oracle takes
only a quaternion so independent plant body rates never acquire an inertial label.

| Location | Current use → migration |
| --- | --- |
| C/attitude_vehicle · lib | Borrowed locked inertia, ordered wheels and separate allocation. Shared hardware and row checks preserve consumer-specific admission. |
| C/attitude_simulation · lib, plan, simulation | Model borrows vehicle and allocation. The dynamics adapter keeps its wire layout and owns backing rows. |
| C/attitude_slew · motion, tests/{motion,reference}.rs | Named degree sample for pointing. The radian reference feeds control at joins and in motion through a dev dependency. |
| C/attitude_slew · lib, vehicle, search, tests/{motion,arrays}.rs | Triad construction, direct and detour sizing, fixed endpoint momenta → prepare the shared array once and return ordered per-wheel values. Keep prepared search variants and independent clearance checks. |
| C/attitude_control · lib, evaluate, config | Shared rotation reference and control row decoder. Wheel spec → shared hardware view. Keep tracking math and validation order. |
| C/attitude_control · tests/{allocation,contract,contract/{config,evaluation,fixtures},replay,support/mod}.rs | Constructors, field mutations and row reads → new fields, views and explicit row decoder. Keep invalid inputs and allocation assertions. |
| C/attitude_control · tests/closed_loop.rs and tests/closed_loop/{reader,policy,replay,estimator/monitor,sim/{mod,bench,score,study,plant,determination/{checks,consistency,faults,timing,trials},capacity/{mod,metrics,timing}}}.rs | Message values, wheel setup and scoring → migrate typed fields and imports, retain sample order, independent plant, faults and scoring. |
| N/attitude/control_target · build.rs at root, main, stress, runtime, words | Both build and runtime already depend on rotation and control. The generator and replay decode radian rows. Stress uses const typed derivatives. Retain configuration forwarding, word encoding, over-limit cases and target bounds. |
| E/attitude_control, E/attitude_slew | Slew feeds a positive tracking tick. A pyramid uses the same hardware and rows for a detour, control and ideal simulation. The triad retains independent pointing checks. |
| C/attitude_agility · lib, prepare, envelope, tests/{limits,envelope}.rs · C/attitude_envelope · lib, tables, optimum · E/attitude_{agility,envelope} | Prepared limits and projections → retain low-level batches and test new vehicle preparation against them. |
| N/attitude/dynamics · agility, envelope, slew | Prepared fans, stored models, phase rows → retain batch constructors, emit and search independently of high-level plan, and degree output. No reconstruction of hardware from reduced rows. |
| examples/mission_planning/src/{input,lib,radio}.rs and tests/mission.rs | Use the shared body triad with conserved inertial momentum. Bind the common mount once for poses, sensor boresight and radio axes. Each pass checks the degree sample against zero rate. |

### Observation harness

All paths below are under `packages/orbital_bench/native/observation`.
Change imports and field access only where needed. Leave recorded words,
independent derivatives, plant dynamics and experiment holds intact.

| Location | Current use → migration |
| --- | --- |
| lib, tape, record, tracking, candidate | Typed tick reference, tape codec and fixed-demand checks use explicit radian fields. Wheel constants → shared views. Forward the same typed demand. |
| guidance, moving, axes_oracle, nadir, nadir/{score,envelope}, nadir/envelope/{diagnostics,forces,moving_field}, nadir/envelope/moving_field/{disturbed,disturbed/check} | Generated references and comparisons use the shared value. Independent derivations remain local. |
| tests/{guidance,guidance/{fixture,navigation,oracle,policy},nadir_cost,observation_cost}.rs | Fixtures and comparisons retain independent expected values and cost probes. |

The other control consumers in `src/{crosscheck,experiment,experiment/score,experiment/verified/camera,study,study/detection}.rs`
use estimator, observation or plant data. Keep their independent checks.

## Host simulation

| Location | Current use → migration |
| --- | --- |
| C/attitude_simulation · simulation · E/attitude_simulation | Ideal tracking decodes each radian row at consumption. The external hold constructs the typed rotation reference directly. |
| C/attitude_simulation · lib, plan, forces | Model with shared vehicle, flags, run mode and orbit rows → prepared torque model and controller selection. Keep stage forcing local. Move packed rows to the dynamics adapter. |
| Same crate · simulation, control, step, math | Propagation, output and portable tick → static stage and diagnostic calls, isolated ideal observations and measured inputs. Keep integration and rotation kernels. |
| Same crate · tests/{acquisition,allocation,physics,replay}.rs | Model literals and prepared runs → built-ins with explicit constants and shared wheel views. Preserve included control support, analytic checks, replay and allocation limits. |
| N/attitude/dynamics · lib · E/attitude_simulation | Wheel view, reference rows, mode and force flags → shared input and explicit built-ins. Keep coarse dirty call, error mapping and history shape. Extend the example beyond its idle fourth wheel. |

## Orbit and access

The [orbit capabilities](rust.md#orbit-queries) now serve Source, ReferenceArc
and Events Anchors. Platform and illumination encode typed `ground_report` results
through trajectory_nif. Astro's orientation_wire supplies borrowed records
to the trajectory, frame and access adapters.
Coverage binds phased members before scanning. Sizing consumes positions.
Platform translates contact reports and falls back on search errors.
Solar, platform and simulation use `foreground` with named disk radii.
The numerical solver re-exports J2's `Gravity` for adaptive stages. Batch
and timeline reconstruction use a prepared `Coast` for RK4.
The anchor-specific Arc composes Anchors and orientation. The [replacement
example](../examples/ephemeris_consumer/src/main.rs) exercises both traits.
The table retains the baseline and subsequent adapter and search migrations.

| Location | Current use → migration |
| --- | --- |
| C/trajectory · timeline (including tests), contacts, reference_arc, lib | Source position → position capability. Keep Sun and orientation separate. Endpoint probes rely on upstream continuous coverage, unavailable for arbitrary sources. Six-column knots → relative full-state view. Keep row and invalid-stencil tests. |
| N/astro/trajectory_nif · lib · N/mission_analysis/platform · lib · N/reflector/illumination · search (including tests) | Decode handle and consume packed state → build typed source and pack ground report in adapter code at the separate layout migration. Neither packed caller needs velocity. Full Source state is a new capability. Keep byte order, cache keys and error mapping. |
| N/mission_analysis/platform · arrays, lib, thermal, circuit/bus, electrical/shadow/search, hold | Position plus Sun → position query plus environment. Retain hold's direct reconstruction on supplied rows. |
| N/reflector/illumination · interval/screen, sizing · N/coverage/coverage · lib, geometry | Screen retains adjacent-anchor access. Sizing asks for position, coverage for position and velocity → bind member phase and origin once. Retain last-query preflight before unwrap, independent frame cadence and sizing bad-argument mapping. |
| C/events_access · lib, ground, sampled, tests/geometry.rs | Access borrows a position provider and binds its orientation. Migrate look and cached grid separately from segment refinement. Keep both search families in parity tests. |
| N/events/access · lib · E/access_windows | Ground and sampled NIFs and standalone grid → bind orientation and anchors once per batch. The standalone case queries SGP4 directly through C/sgp4_ephemeris. |
| examples/mission_planning/src/{orbit,lib,radio}.rs and tests/mission.rs | Bind Anchors and Access for grid, look and RF with explicit local clock and rotation. Retain ordered mission and visibility checks. |
| C/sgp4_model · lib, vallado, tests/verification.rs · N/sgp4/sgp4 · lib · E/sgp4 | Keep TEME propagation, catalog adapter and verification independent of new wrapper. Compare both time paths. |
| C/orientation · lib, time · C/j2 · lib · E/astro | Keep table resolution, position shortcut and ERFA checks. Test frame conversion against independent states. |
| C/mission_analysis_solar · lib, electrical · N/mission_analysis/platform · motion, wheels, electrical/shadow | Geometry or vector helpers only → no ephemeris conversion. |

## Ground checks and build inputs

Paths below retain their current public behavior. Recheck on each migration base.

| Location | Current use → migration |
| --- | --- |
| `packages/orbital_astro/lib/orbital/astro/trajectory.ex` and `packages/orbital_coverage/lib/orbital/coverage/source.ex` | Keep UTC and frame provenance. A shell's UTC-zero calibration cannot date the observation frame table. |
| `packages/orbital_events/lib/orbital/events/access.ex`, `packages/orbital_events/test/access_{parity,reference,workers}_test.exs` | Preserve packed admission, scalar retry, independent event evidence and worker parity. |
| `packages/orbital_sgp4/test/api_test.exs`, `packages/orbital_astro/lib/orbital/astro/frame_transform/{tree,prepared}.ex` | Retain ground composition and independent PyERFA values. |
| `packages/orbital_attitude/lib/orbital/attitude/{dynamics/inputs,motion/agility,motion/allocation}.ex`, `packages/orbital_attitude/test/dynamics_test.exs`, `packages/orbital_dynamics/test/mission_replay_test.exs` | Keep units, preparation order and ground histories as checks. C/attitude_wheel_plant · plant remains an independent four-wheel integrator. |
| `crates/members`, `tools/check_rust_consumers`, `tools/orbital_workspace_tools/lib/orbital/workspace/test_plan.ex` | Register new members, external inputs, selection tests, locks and normal, build and dev edges. Update synthesized example dependencies including the simulation override. No reverse test edges. |

## Verification across callers

For access exercise unequal split and projected widths, both sides of ±8 s, negative
epochs, ±1 ns at large epochs, repeated and reversed deep-space queries, near-Earth
passes, off-grid failures, nonzero poles and LOD, and zero input velocity. Check
both ITRF and GCRF against the nine
[frame rows](../packages/orbital_sgp4/test/fixtures/frames.json). Those rows cannot supply
continuous coverage. Budget one propagation and dated transform per uncached trial.

Replay identical packets against changed hidden truth and require identical requests
before limiting. Test acquisition, nonzero commands, saturation, curve clips,
reversal and recovery. Require all four skew wheels active, correct binding,
reaction, tracking and conservation.

Freeze inputs, hashes, continuous bits and absolute allocation counts first.
In simulation `tests/replay.rs`, the exact flag adds solver counts to tolerance checks.
Equal short and long counts in `tests/allocation.rs` alone cannot catch a constant
increase. Require same-build bits and exact discrete results, error order and
artifacts. Preserve independent test and bench dynamics as oracles. Only
orchestration and tape plumbing are candidates for reuse after comparison. Run
offline external consumers, affected adapters, local and two-worker batches
including retry, affected tests and gate. Register paths, dependency kinds and
inputs in the Cargo audit and TestPlan. Keep portable libraries allocation-free and
`no_std` with Thumb, stack and storage checks. Compare paired release costs under
the [rotation gates](rust_math_conventions.md#migration-gates-and-rollback) and
[simulation budgets](../packages/orbital_attitude/docs/dynamics_baseline.md).

Repeat the 51-case ground corpus, acquisition digests, passive, disturbed,
diagnostic and measured runs, short and day-long multi-site searches. Separate
setup, propagation, trial rotation, full-state rates and encoding. Use the
[paired verdict](../packages/orbital_attitude/docs/dynamics_baseline.md#candidate-verdict)
including noise limits. Earlier exceptions do not transfer. Retain the first
divergence. Revert a failed boundary with adapters, registrations, examples and
locks. Resume only compatible checkpoints.
