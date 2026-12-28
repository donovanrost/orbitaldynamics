# Shared Rust algorithms for distributed ground planning and flight research

**Accepted product direction. Pilot proposed.** Ground planning must continue to run
locally and across BEAM workers. A standalone research target should execute the same
selected guidance, navigation and control (GNC) algorithms without a BEAM, network
connection or ground service. The first decision to test is whether sharing one
attitude controller meets both needs at an acceptable cost.

Use the [GitHub tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+label%3Aepic+%22Share+portable+Rust+GNC%22+in%3Atitle)
for dependencies, progress and review evidence. Keep durable decisions here.
Start with the baseline issue. A change to a boundary below needs a documented
rationale, compatibility impact, verification plan and rollback path.

## Scope and ownership

| Owner | Responsibilities | Boundary |
| --- | --- | --- |
| Ground applications and Elixir/OTP | Planning, scenario partitioning, supervision, concurrency limits, retry policy, artifacts, lineage and operator evidence | Users can run on one host. A cluster can distribute independent work without a central native service. |
| Portable Rust | Explicit state transitions, validated parameters, fixed conventions, numerical errors and diagnostics | No Rustler types, process identity, implicit clock, global mutable state, hardware I/O or internal worker pool in the shared controller. |
| Ground adapters and simulator | Decode inputs, convert units, batch calls, integrate the plant, model sensors and actuators, retain history | Allow high fidelity, allocation and alternate backends. Simulation truth stays on the plant side of the measurement interface. |
| Standalone research target | Supply timestamped estimates, references and feedback, drive ticks, handle invalid inputs and log bounded outputs | Isolated test harness only. Flight scheduling, device drivers, independent fault protection and command authority need separate mission decisions. |

Keep [Cadence ownership](product_thesis.md) of operational workflow, approvals,
command/contact execution and durable audit. An onboard decision in this pilot can
only affect a simulation. Preserve the [V4 activation gate](v4_activation_gate_decision.md).
No product rename, universal rewrite, mandatory embedded profile for ground code,
or change to the supported planner entry points follows from this decision.

## Current seams and proposed extraction

- [Trajectory](../../packages/orbital_astro/native/trajectory/Cargo.toml) and its
  [Rustler adapter](../../packages/orbital_astro/native/trajectory_nif/Cargo.toml)
  illustrate separation. A standalone library still needs a target dependency audit.
- [Attitude dynamics](../../packages/orbital_attitude/DYNAMICS.md) runs a
  whole propagation through a dirty-CPU NIF. The [ground adapter](../../packages/orbital_attitude/native/dynamics/src/control.rs)
  owns modeled wheel momentum and cumulative diagnostics. It shares tracking,
  allocation and limiting with standalone replay through the portable step.
  See the [compatibility and rollback evidence](../../packages/orbital_attitude/docs/dynamics_baseline.md#ground-adapter).
- [Studies](../../packages/orbital_studies/README.md) distributes propagation via
  task supervisors. [Checkpoint checks](../../packages/orbital_studies/lib/orbital/studies/runner.ex)
  restrict resume to local supported modes. The attitude pilot needs its own
  distributed exercise. Existing study support alone cannot demonstrate it.

The [portable sample contract](../../packages/orbital_attitude/docs/tick_contract.md)
stays under the attitude package as the first [root Cargo workspace member](../rust.md).
Ground and target callers now share it. Independent Rust CI tests it without
Erlang. The workspace owns its standalone lock and build directory. Keep the
Thumb harness separate for its linker and release profile, and keep Mix adapter
locks and outputs isolated. Measured warm builds showed no advantage to sharing
adapter directories. Ground fixtures and target replay were unchanged. Follow
the [migration evidence and rollback](../rust.md#migration-evidence-and-rollback)
to restore the package lock and ExUnit check if needed. Respect [package layers](../../packages.exs).
Use a development harness in orbital_bench for cross-package experiments.
Do not introduce a studies-to-attitude dependency for the demonstration.

## One tick, three callers

1. Validate an immutable configuration before execution. Specify inertia, gains,
   wheel order, allocation rows, capacities, torque curves and supported sizes.
   Reject inconsistent lengths, invalid numbers and out-of-range configurations.
   Keep any tighter target limits out of the existing ground API.
2. Pass an explicit estimate, reference, wheel feedback and elapsed/hold intervals.
   Document the active Hamilton body-to-inertial quaternion, component order,
   body versus inertial rates, frame, epoch scale, units and conversion points.
   Keep ground degrees and internal radians distinct. The caller owns time.
3. Produce requested and limited wheel torques, body reaction, status and
   diagnostic increments. Distinguish predicted response from measured feedback.
   Return errors before committing partial state. Preserve passive, open-loop,
   tracking, final partial holds and the terminal diagnostic sample without an
   additional command. Keep modeled momentum integration in the simulator.
4. Reuse the same step in a standalone replay, inside a coarse ground simulation
   call and across independent scenarios scheduled by OTP. Do not cross the NIF
   boundary per tick. Do not split a stateful trajectory across workers without
   a separately validated continuation contract.

Keep the ground adapter responsible for mapping errors and accumulating results.
Require bounded work and caller-owned storage on the target path. Verify capacity,
stack, panic behavior and allocation on the chosen build. A successful no_std
compile alone establishes neither timing nor suitability for flight.

## Distributed execution contract

The [distributed attitude trial](../../packages/orbital_bench/dev/attitude_trial.md)
records placement, failure accounting, resource budgets and isolation criteria.

- Bind scenario index, initial state, inputs, seed, configuration, model and
  numerical build identity to the work. Check worker compatibility before accepting
  results. Keep worker placement, elapsed time and attempt diagnostics separate
  from scientific comparisons. Preserve existing artifact identity rules.
- Schedule independent cases through supervised BEAM tasks. Budget concurrency,
  native threads, bytes in flight and retained results per worker. Measure packing,
  transfer, kernel, aggregation and end-to-end costs separately. A dirty scheduler
  does not isolate a VM from a native crash. Evaluate a supervised executable if
  isolation or cancellation requirements exceed what the NIF can deliver.
- Assemble in original scenario order. A missing, duplicate, late or incompatible
  result must never silently become a successful run. Record affected indexes and
  failure causes. Exercise explicit rerun of failed inputs separately. Preserve
  [existing retry and resume semantics](capability_map/19_performance_and_distribution.md).
  Automatic distributed recovery and persistent queues are separate proposals.

## Evidence and decision sequence

| Stage | Required evidence before proceeding |
| --- | --- |
| [Baseline](../../packages/orbital_attitude/docs/dynamics_baseline.md) | Freeze deterministic inputs, current outputs and independent analytic cases. Declare numerical tolerances per observable and benchmark budgets before comparing candidates. Record hardware, toolchain, workload, repetitions, variance and memory measurement method. |
| Extraction | Build the library without Erlang. Run existing [dynamics tests](../../packages/orbital_attitude/test/dynamics_test.exs) and compare per-tick replay across the old path, new adapter and standalone caller. Preserve errors, output shapes and supported configuration range. |
| [Distributed trial](../../packages/orbital_bench/dev/attitude_trial.md) | Compare identical cases locally and on at least two distinct BEAM worker nodes. Vary chunk size, concurrency and completion order. Inject worker loss and build mismatch. Report throughput, peak per-node and aggregate memory, transfer volume and tail latency against baseline. |
| [Closed loop](../../packages/orbital_attitude/docs/closed_loop.md) | Replace direct truth with timestamped simulated measurements. Inject delayed, missing, stale and invalid samples and actuator clipping. Verify deterministic status, command suppression under the declared invalid-input policy and replay from the recorded inputs. |
| [Target trial](../../packages/orbital_attitude/docs/target_trial.md) | Select a representative processor, math profile, tick period and resource budgets with rationale. Cross-build and exercise the bounded path. Separate host, emulator and measured hardware results. Report timing distribution, worst observed latency, stack, static memory and missed deadlines. |
| Exit review | Require all preceding evidence. Publish the tested envelope, unresolved risks and a proceed, revise or stop decision. Keep the ground path available if the target trial fails. |

After extraction, the distributed, closed-loop and target trials can proceed in
parallel. Require exact scenario accounting, discrete decisions and error classes.
Compare rotations sign-independently and continuous values against predeclared
absolute and relative tolerances. Check transitions on both sides of limits.
One shared implementation can reproduce the same mistake in every caller.
Use independent torque balance, conservation and known-motion cases alongside
regression fixtures. Preserve failing seeds and the first divergent sample.

Run affected tests serially with `tools/test --jobs 1` and finish with
`tools/gate --affected`. Keep networked trials tagged `:integration` and supply
explicit reproduction commands for those trials and standalone Rust checks.
A skipped trial leaves its gate open. Revert the adapter switch on ground contract
or budget regression and replay the baseline. If a fix changes scientific results,
review validation, artifact compatibility and checkpoint reuse before rollout.

## Expansion after review

The [follow-on epics](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+label%3Aepic+%22for+shared+Rust+GNC%22+in%3Atitle)
are blocked by the attitude pilot. They sit outside its completion criteria.
Record a separate proceed, revise or stop decision for each area at the pilot
review. Start only the approved scope after the pilot closes. GitHub can clear a
dependency when an issue closes even if the review deferred that work.

The long-term demonstration is one observation planned on the ground, evaluated
while disconnected and reconstructed from recorded inputs. A distributed ground
study should reproduce the decision and explain which measurements, constraints
and permissions shaped it. These are research goals.

| Area | First demonstration | Evidence needed to expand |
| --- | --- | --- |
| Orbit navigation | Replay one incremental GNSS predict/update against [ground estimation](../../packages/orbital_estimation/README.md). Keep smoothing and full histories on the ground. | State error, covariance consistency, rejection reasons and recovery after gaps. |
| Attitude determination | Replace the pilot's supplied estimate with simulated gyro and absolute attitude observations. Keep truth in the scorer and plant. | Bias and attitude error, dropout drift, reacquisition, validity and effects on pointing. |
| Guidance | Reproduce a ground-planned hold, slew and nadir segment from [attitude profiles](../../packages/orbital_attitude/README.md). | Agreement at boundaries and between samples, explicit handling of stale geometry or invalid clearance, and achieved tracking under wheel limits. |
| Onboard autonomy | Evaluate one authorized activity in shadow mode against time, data freshness and [resource margins](../../packages/orbital_resources/README.md). | Reproducible execute, defer and inhibit recommendations. Expiry, uncertainty and restart must never widen authority. |
| Integration and fault recovery | Run a disconnected observation scenario with explicit timing, modes, simulated outputs and ground replay. | Traceable decisions through lost feedback, missed deadlines and restart. Separate measured target behavior from simulation and identify every stand-in. |

Recorded inputs let each approved investigation progress independently. An
integrated result can claim only the components actually exercised. Compare each
shared algorithm locally, on distributed BEAM workers and on a standalone target
using the same scientific inputs and declared budgets.

Keep shadow recommendations free of operational effects. Review conditional
execution in simulation, selection among authorized alternatives, resource-aware
repair and bounded scheduling separately before each increase in autonomy.
Ground planning retains shared reservations and campaign optimization.

Mission integration needs a separate review of hardware interfaces, real-time
scheduling, independent fault protection, restart behavior, command authority,
verification and qualification. No mission target, deadline, readiness level or
certification is implied by the pilot or follow-on research.
