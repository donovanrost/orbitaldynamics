# Shared Rust algorithms for distributed ground planning and flight research

**Implementation priority.** Follow the [GitHub roadmap](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Rust+engineering+migration+with+distributed+Elixir%2FOTP+execution%22)
and [component inventory](engineering_inventory.md) for new work. The scope
reviews below describe research eligibility. The current priority is migrating
engineering algorithms that still execute in Elixir and making the same
computations usable directly from Rust.

**Pilot decision — proceed within the tested envelope.** Keep the shared attitude
controller in ground propagation, standalone replay and isolated target research.
Elixir/OTP continues to own local and distributed execution. The
[pilot review](shared_rust_pilot_review.md) records the measurements, failed
cases and tested ground rollback.

The [integrated host replay review](shared_rust_gnc_review.md) found agreement
on one recorded observation across standalone, local and two loopback workers.
The [integration review](shared_rust_gnc_integration_review.md) keeps the recorded
baseline and supplied estimates and references. Moving tracking passed
with supplied attitude under moderate loads. The independent camera check
passed only on a fixed hold under an assumed datum. Hold combined replay
pending a usable tracking bound and attitude evidence on the move.

The local adapter met its paired budgets. Matching builds agreed across BEAM
placements on one host. Individual full-history memory budgets remain open for
the coordinator and both workers. Two emulated builds reproduced the recorded
outputs. Hardware timing remains unknown. Simulation exposed pointing loss
with aging estimates and unreliable recovery at wheel capacity. Keep the
measurement policy experimental. No operational use follows from this decision.

Use the [GitHub tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+label%3Aepic+%22Share+portable+Rust+GNC%22+in%3Atitle)
for dependencies, progress and review evidence. Keep durable decisions here.
A boundary change needs a documented rationale, compatibility impact, verification
plan and rollback path.

## Numerical identity

The [vector and rotation decision](../rust_math_conventions.md) fixes the arithmetic and measurement gates before extraction.

Require exact scientific results within a build. Reject mismatched workers and
retain checkpoint compatibility checks. End-to-end bitwise identity between
ground builds is unnecessary for this use. Compare different math profiles
under the [frozen tolerances](../../packages/orbital_attitude/docs/dynamics_baseline.md#comparisons)
with exact discrete outcomes. A tolerance comparison never authorizes mixing builds.

For identical prepared inputs and operation order, require bitwise control
outputs under binary64, round to nearest with ties to even, gradual underflow
and separate multiplies and adds. Review other profiles explicitly before use
and declare continuous bounds in advance. Neither `no_std` nor a dependency-free
build establishes equivalence. See the [cross-build evidence](shared_rust_pilot_review.md#numerical-identity).

## Scope and ownership

| Owner | Responsibilities | Boundary |
| --- | --- | --- |
| Ground applications and Elixir/OTP | Planning workflows, public APIs, persistence, scenario partitioning, supervision, concurrency limits, retry policy, artifacts, lineage and operator evidence | Users can run on one host. A cluster can distribute independent work without a central native service. |
| Portable Rust | Bounded GNC, estimation, spacecraft models, resource accounting, autonomy, validated parameters, fixed conventions, numerical errors and diagnostics | No Rustler types, process identity, implicit clock, global mutable state, hardware I/O or internal worker pool in the shared controller. |
| Host Rust | High-fidelity physics, propagation, simulation, optimization and scheduling algorithms for standalone and ground callers | Host math and allocation are allowed. No embedded or flight claim follows. |
| Phoenix | Editing, visualization and presentation | Use supported ground APIs for calculations and workflow state. |
| Ground adapters and experiments | Decode inputs, convert units, batch calls, model sensors and retain history | Allow high fidelity, allocation and alternate backends. Simulation truth stays on the plant side of the measurement interface. |
| Standalone research target | Supply timestamped estimates, references and feedback, drive ticks, handle invalid inputs and log bounded outputs | Isolated test harness only. Flight scheduling, device drivers, independent fault protection and command authority need separate mission decisions. |

Keep [Cadence ownership](product_thesis.md) of operational workflow, approvals,
command/contact execution and durable audit. An onboard decision in this pilot can
only affect a simulation. Preserve the [V4 activation gate](v4_activation_gate_decision.md).
No product rename, universal rewrite, mandatory embedded profile for ground code,
or change to the supported planner entry points follows from this decision.

## Current implementation

[Prepared measurements](../rust.md#prepared-estimation-measurements) use host
Rust for GNSS frame transforms and complete non-carrier station observations.
OTP owns epoch and frame policy, station preparation, arbitrary callbacks,
carrier and ionosphere models, ordered execution and report identity.

The [batch fit](../rust.md#batch-orbit-fitting) uses the same Estimation
binding for a host Gauss–Newton iteration. Rust whitens and edits rows,
accumulates the scaled design, solves it and returns the decision and
terminal covariance. OTP supplies variational samples and settles pending
work before each custom callback. Continuations are private to the local
fit. Workers retain the pinned inputs and retry the study from the start.

The [ground filter update](../rust.md#ground-filter-updates) uses variable
dimensions and host storage. One observation per call preserves callback
order and independent replay of recorded inputs. It leaves the portable
minute navigator, inclusive 300 s expiry and evidence boundary unchanged.

[Adaptive gravity](../rust.md#adaptive-cartesian-arcs) and [prepared environmental arcs](../rust.md#prepared-environmental-arcs) move a whole
state-only DOP853 integration into one dirty CPU call. The packed history
can travel between workers as an ordinary binary. Ground code owns model
validation, split output epochs, evidence and retries. Compare controller
decisions, sampled states and retained queries against scalar propagation
on matching builds. To roll back, route new calls to the scalar collector
and keep the packed reader until existing histories expire.


- [Earth orientation](../rust_foundations.md#where-precision-changes) checks
  typed search keys during Rust construction. Ground frame and access
  batches reuse the immutable daily rows checked by Astro. Trajectory
  batches reuse validated daily, Sun and anchor times. Independent callers use
  checked constructors. Astro's orientation_wire adapter also borrows the
  selected reverse chronological leap publication. To repeat validation
  per batch, pass the same borrowed records to `Days::new`, `Samples::checked`
  and `Leaps::new`. Repeat the wire and scalar parity tests.
  [Prepared terrestrial states](../rust.md#earth-state-preparation) share
  split time conversion, interpolation rates and passive kinematics with
  standalone Rust. OTP selects the source and keeps scalar evidence, error
  replay and independent round-trip verification.

- [Solar generation](../rust.md#solar-generation) shares fixed-panel physics
  between prepared ground batches, the optional platform replay and standalone
  host callers. Rust prepares physical string inputs once and updates node
  temperatures per sample. The optional platform supplies already conditioned
  strings to preserve the ground translation and direct-bus curves. OTP owns
  provider order, event splits and scalar recovery. The extracted host
  [power loop](../rust.md#power-loop) pairs replaceable generation and
  storage on each accepted fixed-array interval. A borrowed electrical
  candidate permits rollback before a coupled commit. The [orbit generator](../rust.md#orbit-generation)
  samples structural scenes and commits durations on acceptance. The adapter
  maps prefix stops and whole-run refusals and preserves wire tie tags.
  [Direct bus replay](../rust.md#direct-bus-replay) keeps the midpoint
  current curve through regime transitions. Host Rust solves the shared
  voltage and OTP controls latch resets and scalar continuation.
  The scalar path remains available for unproved coverage or coupled state.

- [Fixed-site searches](../../crates/orbital_events_access/src/lib.rs) share
  inertial Hermite geometry, elevation and boundary searches between Cargo
  and the ground products and detectors. Standalone scans also accept any compatible position ephemeris. OTP owns source and orientation
  selection, optional diagnostics, catalog order, retries and evidence.
  See the [search limits](../../packages/orbital_events/README.md#fixed-site-searches).
- [Contact network](../../crates/orbital_contacts_network/src/lib.rs) assigns
  terminal pools and routes directed service. A booking ledger belongs to one
  immutable plan. Elixir resolves deferred inputs, orders flows and publishes
  evidence. [Standalone replay](../../examples/contact_network_consumer/README.md)
  uses ordinary rows and explicit reconstruction.
- [Contact contention](../../crates/orbital_contacts_contention/src/lib.rs)
  groups prepared windows and ranks candidates on the host. Sharing the sweep
  removes quadratic pair enumeration and lets standalone callers use the same
  recommendations. OTP supplies policy values, formats identities and keeps
  approvals and publication. See [checks, signed-zero impact and rollback](../rust.md#contact-contention).

- [Repair objectives](../rust.md#repair-objectives) use one host call per
  completed repair. [Replacement ranking](../rust.md#replacement-ranking)
  uses one earlier host call per ordinary nonempty set of eligible offers.
  OTP protects commitments, interprets pressure evidence, preserves
  exceptional arithmetic and records each decision before processing the next.
  Strategy consumes the signed schedule penalties before comparison.
- [Strategic branch scoring](../rust.md#strategic-branch-scoring) batches
  typed activity metrics and weighted terms in Campaign. OTP retains risk
  classification, ordered repairs, exceptional arithmetic, policy, score
  identity, comparison and publication. Retry the complete unpublished
  request on a matching worker.
- [Campaign feasibility](../rust.md#campaign-feasibility) batches charge
  and downlink checks before ranking. Ground code binds validated evidence,
  preserves exceptional integer arithmetic and retains all policy and
  recovery decisions. The standalone caller supplies its own source data.
- [Deterministic search generation](../rust.md#deterministic-search-generation)
  runs one host batch per neighborhood and bounded pages per burn grid.
  OTP validates inputs, constructs scenarios, runs callbacks and publishes
  results. Certificate and campaign trace checks replay scalar generation
  independently. Monte Carlo remains in Elixir.
- [Local search ranking](../../crates/orbital_optimization_ranking/src/lib.rs)
  reduces named contributions and ranks evaluated alternatives on the host.
  OTP invokes callbacks, handles exceptional arithmetic and builds reports.
  The ground adapter matches the executing runtime's integer conversion
  profile. See [verification and rollback](../rust.md#candidate-ranking).

- [Station packing](../../crates/orbital_contacts_capacity/src/lib.rs) runs one
  host batch per allocation with eligible groups. OTP retains contention
  policy, report ordering, approvals and reporting. The result grants no reservation
  or command authority. See [ground checks and rollback](../rust.md#station-capacity-packing).

- The [SGP4 host model](../../crates/orbital_sgp4_model/src/lib.rs) shares
  immutable near-Earth and deep-space coefficients across independent calls.
  The [dated wrapper](../../crates/orbital_sgp4_ephemeris/src/lib.rs) binds split UTC
  and borrows Earth orientation for TEME to GCRF. Station searches use the
  GCRF view. The two host libraries meet in the application.
  Ground code retains TLE and OMM decoding, split UTC, frame conversion,
  mixed OEM catalog handling and scheduling. See the [verification and
  rollback](../rust.md#host-sgp4). This change adds no target capability.
- [Prepared ephemerides](../rust.md#prepared-body-ephemerides) share the
  geometric evaluator between coarse ground batches and standalone ordered
  differential gravity. OTP retains provider selection, serializable records,
  provenance, retry and the independent scalar force path.
- [Prepared surface forces](../rust.md#prepared-drag-and-solar-pressure) share
  the exponential drag law with evidence calls. Solar pressure takes one
  supplied geometric Sun and evaluates contact surfaces. The host solver locates
  continuous pressure contacts and the host composition shares geometric
  stage positions. OTP retains provenance, fallback and the scalar oracle.
- [Static gravity](../../crates/orbital_astro_gravity/src/lib.rs) shares the
  body-fixed evaluation loop with the [optional adapter](../../packages/orbital_astro/native/gravity_field/src/lib.rs).
  Rust callers can prepare coefficients independently. Ground preparation,
  orientation, tides and propagation keep their existing owners. This
  extraction supplies no new evidence for field selection or navigation.
- [Trajectory](../../crates/orbital_trajectory/Cargo.toml) and its
  [Rustler adapter](../../packages/orbital_astro/native/trajectory_nif/Cargo.toml)
  share the same host calculation across callers. The adapter owns BEAM binary
  decoding and fixed-frame report encoding. The [class and path audit](../rust.md#selection-and-expansion)
  keeps host dependencies out of portable libraries and the target replay.
  The [orbit capabilities](../rust.md#orbit-queries) separate position
  from full state in trajectory and Events. Orbit time and axes belong
  to the provider. OTP retains coverage policy, batch placement and retries.
  Host errors distinguish missing coverage from numerical failure and
  exhausted budgets. Only complete finite RK4 steps update the caller’s
  state. The ground adapter discards failed batches and keeps the
  existing public reasons. The simulator still owns its separate forcing tape.
- [Directional wheel limits](../../crates/orbital_attitude_agility/src/lib.rs)
  evaluate prepared body axes for zero-total-momentum slew candidates.
  [Host wheel envelopes](../../crates/orbital_attitude_envelope/src/lib.rs)
  size phases with stored momentum or disturbance and diagnose fixed commands.
  Both paths use portable limit reductions. [Host slew planning](../../crates/orbital_attitude_slew/src/lib.rs)
  emits direct phases, evaluates fixed arcs and selects a bounded detour.
  Elixir keeps fan preparation, endpoint binding, layout policy, moving
  providers, torque vetoes, momentum integration and evidence assembly.
  The [standalone caller](../../examples/attitude_slew_consumer/src/main.rs)
  uses one [vehicle](../../crates/orbital_attitude_vehicle/src/lib.rs) and fixed allocation
  for a pyramid detour, control and ideal simulation. Hardware excludes policy,
  gains, initial state and storage limits. The caller passes
  `Transition::reference_at` straight to the portable tracking tick.
  Rotation owns the radian reference so control remains independent of host
  planning. The tick still validates raw replay rows at consumption. Ground
  guidance packing, distributed execution and checkpoint rules are unchanged.
- [Attitude dynamics](../../packages/orbital_attitude/DYNAMICS.md) runs a
  whole propagation through a [dirty-CPU NIF](../../packages/orbital_attitude/native/dynamics/src/lib.rs).
  The [host simulator](../../crates/orbital_attitude_simulation/src/lib.rs)
  owns the integrator, modeled wheel momentum and cumulative diagnostics so
  standalone Cargo applications can run the same plant. A statically dispatched
  torque model receives simulated truth and interpolated forcing only for
  external physics. The adapter owns packed rows and ground constants. No
  stage evaluation advances sensors or controllers. Built-in tracking assumes
  perfect plant knowledge. This provides no estimation evidence and changes
  no recorded inputs or decision authority. The portable step still owns
  tracking, allocation and limiting. See the [host extraction](../rust.md#host-attitude-simulation)
  and [controller compatibility evidence](../../packages/orbital_attitude/docs/dynamics_baseline.md#ground-adapter).
- [Studies](../../packages/orbital_studies/README.md) distributes propagation via
  task supervisors. [Checkpoint checks](../../packages/orbital_studies/lib/orbital/studies/runner.ex)
  restrict resume to local supported modes. The [attitude trial](../../packages/orbital_bench/dev/attitude_trial.md)
  exercises independent scenarios separately.

The attitude package owns the [sample contract](../../packages/orbital_attitude/docs/tick_contract.md).
Its [controller](../../crates/orbital_attitude_control/src/lib.rs) and other
reusable libraries live in `crates/<Cargo package name>/`. The root workspace
owns the standalone lock and build directory. Independent Rust CI tests all
[downstream examples](../rust.md#use-from-another-cargo-project) without Erlang.
The [host FIFO](../../crates/orbital_data_storage_ledger/src/lib.rs) owns dynamic
lots, delivery attribution and latency across a fleet. It shares the bounded
recorder formulas. OTP retains source validation, ordering conventions, policy
and identity. [Compatibility and rollback](../rust.md#fifo-budgets) cover
the signed 128-bit integer limit and runtime-dependent conversion.

[Mission timeline replay](../rust.md#mission-recorder-timeline) gives standalone
applications and the sampled ground runner the same host history of admitted
bits, exclusive playback, signed margins and terminal inventory. OTP consumes
speculative rows only after ordered provider and budget checks. The scalar
path preserves unknown and invalid inputs, short runs and missing bindings.
The independent plan checker and the optional platform ABI are unchanged.

The [energy step](../../crates/orbital_resources_energy/src/lib.rs) applies signed Wh
changes once per activity with caller storage. The ground trace batches these
after policy checks and retains discarded energy as evidence. This adds no
circuit dynamics. [Regulated power replay](../rust.md#regulated-battery-replay)
separately uses a portable power balance and a host circuit solver. OTP keeps
input callbacks, budgets and ordered evidence. See [checks and rollback](../rust.md#lumped-battery-energy).

[Fixed propulsion](../rust.md#fixed-propulsion) reuses portable body vectors.
Ground batches selected modes and tank conditions separately. OTP owns
selection, sourced reserve policy and evidence. Portable debits accept a
caller-sized demand. [Host budget replay](../rust.md#maneuver-budget-replay) sizes
each burn at the current mass and checks unit limits. Ground admission,
plan verification, report identity and approvals stay separate. A computed
budget grants no authority.

For [ordered activity projections](../rust.md#ordered-resource-projection),
Resources sends one matched history to portable Rust. The recorder limits
delivery against available data. Used battery energy can exceed capacity
and later generation first repays that deficit. OTP determines eligibility,
attribution, pressure and approval. The hypothetical result never supplies
a confirmed resource sample to an advisory evaluator.

The [portable recorder](../../crates/orbital_data_storage_recorder/src/lib.rs) also runs
as a complete activity history in the ground resource trace. It owns the decimal MB
scale used by Campaign feasibility. Both Rust paths divide supported bits by
8,000,000 in one operation. The independent Elixir unit definition checks
that boundary. OTP prepares status and link
effects, preserves audit evidence and schedules independent traces. Keep the Thumb linker and release profile separate. Mix builds each local
adapter on demand with its own lock and isolated outputs. Sharing adapter
directories gave no measured warm build benefit. The
[observation replay](../../packages/orbital_bench/dev/observation.md) remains
a development harness under bench. Follow the [migration evidence and rollback](../rust.md#migration-evidence-and-rollback)
and respect [package layers](../../packages.exs).
Do not introduce a studies-to-attitude dependency for the demonstration.

The [host pass solver](../rust.md#fixed-clock-downlink-service) computes
potential fixed-clock service. Ground callbacks supply geometry and RF in
their original order. OTP owns allocation and evidence. Only assigned
segments can feed recorder playback. This is planning evidence only.

[Host thermal replay](../../crates/orbital_mission_analysis_thermal/src/lib.rs)
takes prepared heat histories and samples heaters at the left edge. The
[ground runner](../../packages/orbital_mission_analysis/docs/mission_planning/thermal_network.md#batch-replay)
retains input callbacks, battery pairing, evaluation accounting and checkpoint
publication. Precomputed suffixes carry no authority to advance a checkpoint.
The [electrothermal host step](../rust.md#combined-resource-replay) joins
the power cursor and thermal network without making either depend on the other.
The mandatory resource binding shares row encoders for independent and paired
calls. The optional platform uses a distinct [compact screen](../rust.md#screened-replay)
that proposes circuit heat before integration and checks simple storage
afterwards. OTP owns checkpoint publication and scalar crossing evidence.

[Articulated replay](../rust.md#articulated-replay) extracts the optional
platform joint and battery loop into host Rust. Attitude owns drive motion
and pointing bounds. Mission Analysis commits tracking and energy together.
OTP checks terminal energy before skipping any tail. The scalar verifier,
wire format and retry behavior stay unchanged. This host math profile
makes no portable or flight claim.

### Ground maneuver targeting

[Host targeting](../rust.md#maneuver-targeting) uses immutable evaluation
requests so the same correction loop can serve a Cargo model and existing
Elixir goal callbacks. OTP owns propagation dispatch, retry and serialized
evidence. A request stays local to its solve. The [injection replay](../../examples/maneuver_targeting_consumer/README.md)
checks a supplied estimate and independently verifies the resulting coast
and mass. This adds no navigation profile, onboard authority or live command.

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

The [host measurement loop](../../crates/orbital_attitude_simulation/src/measured.rs) isolates decision inputs from plant diagnostics and limits raw requests against physical wheel momentum. It has no operational authority.

Keep the ground adapter responsible for mapping errors and encoding results.
Require bounded work and caller-owned storage on the target path. Verify capacity,
stack, panic behavior and allocation on the chosen build. A successful no_std
compile alone establishes neither timing nor suitability for flight.

The [reflector and stationary holds](../rust.md#reflector-and-stationary-holds)
are host calculations extracted from existing Rust. The reflector consumes
typed fixed observations and trajectory sources. Mission Analysis owns the
shared resource mesh, stationary wheel projection and limb checks. These
prescribed rows do not model a controlled vehicle. Optional adapters retain
wire layouts and local handle lifetimes. Ground keeps fallbacks and evidence.

[Shared site demand](../rust.md#shared-site-demand) runs in a host library.
The coordinator supplies group-local service balances, validates accepted
activities and controls publication. A proposed route grants no reservation.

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
| [Exit review](shared_rust_pilot_review.md) | Require all preceding evidence. Publish the tested envelope, unresolved risks and a proceed, revise or stop decision. Keep the ground path available if the target trial fails. |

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

The [Rust interface proposal](../rust_interface_proposal.md) describes proposed
work on orbit access and attitude simulation. It does not change this decision.

The [foundation review](../rust_foundations.md) traces the recorded observation and keeps further shared interfaces conditional.

The [dated integration review](shared_rust_gnc_integration_review.md)
sets the dependencies and exit criteria for host studies when scheduled.
Passing a study does not authorize adoption. The
[follow-on epics](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+label%3Aepic+%22for+shared+Rust+GNC%22+in%3Atitle)
remain outside pilot completion.

| Area | Decision | Next permitted work |
| --- | --- | --- |
| Orbit navigation | Keep the minute filter and 300 s expiry. | [Check field fidelity](shared_rust_gnc_integration_review.md#orbit-navigation) once independent data are approved. |
| Guidance | Keep supplied references and ground clearance authority. | [Derive a moving tracking bound](shared_rust_gnc_integration_review.md#moving-reference) for estimated attitude. |
| Attitude determination | Keep supplied estimates and diagnostic gyro pairing. | [Test camera coverage on the move](shared_rust_gnc_integration_review.md#attitude-knowledge) alongside the tracking study. |
| Plant | Keep unloaded controls and tested moderate cases. | [Test directional loads](shared_rust_gnc_integration_review.md#plant-and-loads) before expanding the envelope. |
| Integration and fault recovery | [Hold combined replay](shared_rust_gnc_integration_review.md#combined-replay) until both tracking and camera studies pass. | [Bound wheel fault response](shared_rust_gnc_integration_review.md#wheel-faults-and-timing) independently. |
| Fixed inertial observation | [Simulated verified release](fixed_advisory_integration.md) with independently attested resource samples. | Retain the supplied profile, single grant and host simulation. General evidence, persistence and execution require separate review. |
| Onboard autonomy | Shadow only. | [Check containment through collection](shared_rust_gnc_integration_review.md#shadow-decisions) in any combined trial. |

Recorded inputs let each approved investigation progress independently. An
integrated result can claim only the components actually exercised. Compare each
shared algorithm locally, on distributed BEAM workers and on a standalone target
using the same scientific inputs and declared budgets.

The [fixed observation review](shared_rust_disconnected_review.md) checks
advisory containment and restart separately from the held moving study.
The [single-slot replay](../../packages/orbital_resources/docs/shadow_continuity.md)
checks simulated restart using caller-attested storage and time. It cannot
authorize a command or update actual resources.
Keep shadow recommendations free of operational effects. Review conditional
execution in simulation, selection among authorized alternatives, resource-aware
repair and bounded scheduling separately before each increase in autonomy.
Ground workflows retain shared reservations and optimization policy. Host Rust
is the target for campaign search and scoring.

Mission integration needs a separate review of hardware interfaces, real-time
scheduling, independent fault protection, restart behavior, command authority,
verification and qualification. No mission target, deadline, readiness level or
certification is implied by the pilot or follow-on research.
