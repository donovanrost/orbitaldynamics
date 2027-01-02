# Engineering migration inventory

Use this map to scope work on the
[GitHub roadmap](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Rust+engineering+migration+with+distributed+Elixir%2FOTP+execution%22).
It covers all 46 package libraries, the application and workspace
tools. The domain tables identify computational families and representative
source paths. They describe intended ownership at the component level. Each
implementation issue should identify and verify the exact callers, variants
and error paths it replaces.

**Count two different changes.** A port replaces a calculation that currently
executes in Elixir. An extraction moves Rust out of a binding so a Cargo
consumer can use it. A path with both implementations may need both changes.
Track the old Elixir call, the new Rust entry point, and the ground switch
separately. Verify the actual ground call path before counting a migration.

See the [component progress matrix](engineering_progress.md) for the current split between
standalone libraries, ground callers and remaining calculations.

## Continuous time

Foundation owns [Denbora](../rust.md#continuous-time-coordinates). The portable
crate shares exact TAI, TT and GPS arithmetic. The moving-frame example
now resolves TT noon through Denbora. The orbit clock example adapts a
navigation tag without changing the wire or the freshness decision.
Astro retains Orientation's Rust 1.86 reader and trajectory's dated and
local clocks. Foundation retains Elixir Epoch, TimeScale, GnssTime and
civil publications as independent ground paths. OTP owns publication
identity and replay. No ground calculation moved.

## Optional platform handoffs

The [shared UTC example](../../examples/platform_illumination_consumer/README.md)
exercises extracted Rust behind NativeGrid, NativeWheels, ReferenceResolution.Hold
and reflector discovery. The optional resource replays share the mesh. Ground
retains admission, callback order, tie tags, scalar recovery, charging and
publication.

1. [Orbit generation](../rust.md#orbit-generation) serves NativeBattery,
   NativeThermal and SolarArray.Shadow.Search. Host solar samples rated and
   regulated panels, groups shaded copies and checks fixed shadow grids.
   Host [screened replay](../rust.md#screened-replay) couples rated power,
   surface heat and heater draw to storage on the original mesh.
2. [Articulated replay](../rust.md#articulated-replay) connects NativeBattery
   to host Attitude joint motion and enclosure proofs through Mission Analysis.
   Ground keeps energy certification and exact continuation on the original mesh.
3. NativeBattery calls the extracted [direct bus replay](../rust.md#direct-bus-replay)
   for joint solar and battery voltage, polarization and ordered shedding.
   Ground retains segment latch resets, scalar handback and reporting.

## Standalone acceptance

From a fresh downstream Cargo project, pin the source revision and use only
public library APIs and supplied inputs. Build in an environment without
Erlang, Elixir, Mix, Rustler, a running service or a package build tree.
After provisioning, run offline. Do not import a bench harness or copy its
algorithm into the caller. Supply model data in documented formats with
provenance. Do not require a BEAM program to generate private inputs.

The [mission planning application](../../examples/mission_planning/README.md) combines these capabilities in one program.

1. Start from explicit orbit, spacecraft, station, target and environment
   inputs. Propagate a trajectory, find visibility and prepare a feasible
   pointing transition. Report why an alternative fails.
2. Compute energy and storage during collection, schedule partial downlink
   service and report the remaining inventory. Change one constraint so a
   previously feasible choice is rejected. Verify the governing margin
   independently and preserve the responsible constraint and epoch.
3. Run the same cases via public Elixir APIs on one host and on two BEAM
   workers. Compare ordered scientific outputs, reasons and artifacts.
   Vary placement and retry a failed job. Keep worker identity and timing
   outside scientific results. Record any loopback-only limitation.

The [external checks](../../tools/check_rust_consumers) run all five cases
with local and pinned Git dependencies. The [ground replay](../../packages/orbital_dynamics/test/mission_replay_test.exs)
checks the same decisions, then compares complete ground artifacts across two
loopback workers and an explicit retry. This composes existing libraries.
No library port, adapter extraction or new public workflow is counted.

Astro retains the independent ground RK4 and synthetic frame evaluation.
Events supplies the ground Hermite sampler. Attitude retains endpoint preparation,
momentum and policy. Link still evaluates RF and geometry callbacks in Elixir.
Resources assembles activity effects and Campaign validates evidence and
combines checks with caller policy. The [contested calendar](../rust.md#contested-calendar-replay) separately
checks station packing, actual network bookings, projections and FIFO replay. OTP retains placement, retry and evidence.
The [recorded minute replay](../../examples/navigation_replay_consumer/README.md)
reuses Estimation's portable navigator with supplied PV fixes. The independent
[Dynamics check](../../packages/orbital_dynamics/test/navigation_replay_test.exs)
calls the public ground filter with matched equations. OTP retains placement,
ordered evidence and whole-arc retry. This adds acceptance evidence only.
The [observation replay](../../packages/orbital_bench/dev/observation.md)
separately exercises navigation and shadow decisions. Neither grants operational authority.
Resources also owns [single-slot continuity](../../packages/orbital_resources/docs/shadow_continuity.md).
The [external consumer](../../examples/shadow_continuity_consumer/README.md)
supplies simulated storage and attested time and generation evidence.
The [fixed observation review](shared_rust_disconnected_review.md) checks
both frames through the simulated protocol after the host run. Ground
evaluation and OTP retry remain independent. Neither example replaces
production Elixir arithmetic.

The [integrated replay](fixed_advisory_integration.md) now binds two
independent instruments and verifies continuity during the run. The planning
comparison calls the same ordered projection as Campaign and Replanning.
Resources retains evidence admission and any future observed-summary contract.
The catalogue and simulated store belong to the downstream caller.

## How to move a calculation

* Choose one real batch and a negative case. Freeze inputs, independent
  checks, units, frame, time basis, rounding, tie order, invalid input and
  the public errors before replacing the existing implementation.
* Put bounded state transitions with caller storage in portable Rust.
  Keep dynamic searches, detailed physics and full histories in host Rust.
  Reuse the [reviewed workspace](../rust.md#crate-inventory) and respect
  [package reachability](../../packages.exs). Do not add a broad common
  crate or invent a new package dependency to avoid a layering decision.
* Exercise downstream path and pinned Git builds. Verify allocation, target
  links and stack for portable code. Keep scientific references independent.
  A solver may take prepared tables or a typed model. Do not call back into
  Elixir on each tick or sample. Preserve supported custom providers and
  identify unsupported variants explicitly.
* Let Mix build thin package adapters as needed. Validate shape and lifetime
  at the binding, dispatch a whole batch and translate errors. Leave process
  supervision, chunking, concurrency and durable state with OTP. Retain public
  APIs, artifact identity and compatible retry and resume behavior.
* Apply the [comparison rules](shared_rust_and_flight.md#numerical-identity).
  Require exact discrete outcomes. Measure end-to-end cost including packing,
  history size, worker memory and tail latency. Separate inconclusive timings
  from demonstrated regressions. Keep the reference available for validation.
  If a switch breaks the contract, restore the previous adapter and matched
  worker build, invalidate incompatible checkpoints and replay the case.
* Record the migrated callers, remaining Elixir calculations, validation
  evidence and known limits here and in the domain guide. Mark an epic done
  only after the external consumer and the supported ground path both work.

## Parallel work

Three possible starting points have separate input surfaces and can use frozen
fixtures independently. Each needs a small external program and a real ground
caller. An isolated arithmetic routine alone cannot retire a ground path.

| Candidate | Input and check | Integration boundary |
| --- | --- | --- |
| Recorder balance | Given storage, simultaneous traffic and limits, conserve bits and classify overflow versus rejection. | Start with a prepared interval batch. Feed the results to mission replay and check against frozen ledger outputs. |
| Directional agility | Given a prepared wheel configuration and candidate axes, reproduce limiting rates and accelerations. | Reuse typed vectors. Keep maneuver search and route policy outside this first comparison. |
| Contact packing | Given contention groups with fixed priorities, reproduce selected IDs and remaining capacity. | Hand results to scheduling in canonical order without granting reservations. |

Give each team an isolated worktree and its own fixtures. Coordinate root
Cargo changes, TestPlan edges and shared adapters through one integration
owner. Run a single Mix test job at a time. Keep the large fleet workload and
the combined observation outside these initial comparisons.

The recorder has a particularly useful dependency structure.
[Mission analysis](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/data_storage.ex)
and [resources](../../packages/orbital_resources/lib/orbital/resources/resource_state_trace.ex)
already depend on data storage. The [portable recorder](../../crates/orbital_data_storage_recorder/src/lib.rs)
now supplies the complete activity trace through that existing dependency. The independent [plan checker](../../packages/orbital_mission_verification/lib/orbital/mission_verification/plan_validation/checker.ex)
should continue checking exported results without calling production models.
For directional agility, [the batch API](../../packages/orbital_attitude/lib/orbital/attitude/motion/agility.ex)
now serves candidate axes. For contacts, start from [capacity packing](../../packages/orbital_contacts/lib/orbital/contacts/contact_planning/contact_allocation/capacity_packing.ex).
Decide the smallest reusable interface after testing a downstream call.

## Domain map

These are independent opportunities. Start with existing physics and recorded
inputs where another domain is still being migrated. Each suggested first batch
tests one boundary. The tracker records the selected work.

### Spacecraft resources and models

The [portable recorder](../../crates/orbital_data_storage_recorder/src/lib.rs)
applies bounded, simultaneous flows and atomic changes. It owns the decimal MB
conversion used by Campaign feasibility. Its
[standalone consumer](../../examples/data_storage_consumer/src/main.rs)
checks an interval sequence, the same decimal MB sequence as the ground trace
and a hand-traced FIFO with proportional loss and censored initial inventory.
The [scalar implementation](../../packages/orbital_data_storage/lib/orbital/data_storage/recorder.ex)
remains in use for scalar mission callbacks. Shared cases cover
sub-ULP overflow and [required delivery during a contact](../../packages/orbital_mission_analysis/test/orbital/mission_analysis/resource/data_storage_test.exs).

| Current computation | Rust destination | Elixir/OTP boundary and checks |
| --- | --- | --- |
| [Mass](../../packages/orbital_components/lib/orbital/components/mass.ex) and [electrical load](../../packages/orbital_components/lib/orbital/components/electrical_load.ex) | Host computes equipment growth, dry mass margin and mode power. Portable models consume compiled values. | Resolve catalog revisions, evidence, fidelity and operating conditions. Preserve allowance order. |
| [Recorder and ledger](../../packages/orbital_data_storage/lib/orbital/data_storage) | Portable handles balance, instantaneous changes and saturation splits. [Host Rust](../../crates/orbital_data_storage_ledger/src/lib.rs) replays whole fleets with checked signed 128-bit counts, FIFO attribution and bit-weighted latency. OTP supplies map order for replay identity. See [tests, costs and limits](../rust.md#fifo-budgets). | Validate asset inputs and render budgets. Distinguish write rejection from overflow and empty playback. |
| [Timeline storage](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/data_storage.ex) | [Mission host replay](../../crates/orbital_mission_analysis_timeline/src/lib.rs) splits ordered spans at contact changes and applies the portable recorder, exclusive reservations, losses and margins. [Standalone and worker checks](../rust.md#mission-recorder-timeline). | Runner retains grid preparation, provider calls, budgets and reports. Scalar initial, short, compact contact-free, unknown or invalid, mismatched mesh and missing binding paths stay with mission analysis. Data storage owns FIFO. Verification remains independent. |
| [State trace](../../packages/orbital_resources/lib/orbital/resources/resource_state_trace.ex) and [projection](../../packages/orbital_resources/lib/orbital/resources/resource_projection.ex) | Portable Rust applies recorder and [battery](../../crates/orbital_resources_energy/src/lib.rs) deltas in separate whole-trace batches. [Ordered projection](../rust.md#ordered-resource-projection) uses a separate portable batch for planned demand, recorder changes and used energy with independently optional states and capacities. | Keep activity admission, ignored reasons, filter policy, approvals and lineage. Compare decimal MB to bits and preserve unclamped violations. |
| [Battery](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/battery.ex) | Portable Rust balances bus power with efficiencies, ratings, reserve and Wh residuals. Host Rust integrates converter-coupled packs, including limited operation. Both [declared batches](../rust.md#regulated-battery-replay) and platform prefixes share these steps. The extracted [host power loop](../rust.md#power-loop) orders rated and regulated fixed-array generation with either storage model. Host power checks supported proposals and solves direct bus regimes with array curves. The adapter maps stops and preserves BEAM ties. | Mission analysis keeps generation and budget policy, scalar callbacks, bounds, fixed ageing factors and independent direct bus evidence. The [paired host step](../rust.md#combined-resource-replay) handles declared generation and thermal feedback. Sampled solar input with feedback stays in the runner to preserve provider order. |
| [Generation](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/generation) | [Host solar](../../crates/orbital_mission_analysis_solar/src/lib.rs) ports fixed-panel incidence, cylindrical and finite illumination, scaling, clipping and node temperature translation. The solar crate prepares physical string inputs and reuses conditioned junctions from the optional platform for regulated channels and direct fields. Host solar owns structural clipping, copy grouping and fixed grid clearance. | Mission analysis retains structural polygon masks, scalar drive replay, contact searches, screening proofs and detailed scalar reports. OTP selects providers, resolves ratings and supplies poses. See [caller limits](../rust.md#solar-generation). |
| [Thermal network](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/thermal_network) | [Host thermal](../../crates/orbital_mission_analysis_thermal/src/lib.rs) replaces Elixir integration, thermostat sampling, heat accounting and dense searches for ordinary same-segment multi-node batches. [Platform](../../packages/orbital_mission_analysis/native/platform/src/thermal.rs) also delegates surface forcing, screened storage coupling and reserve continuation. | Mission Analysis keeps configuration, providers, budget and reporting. [Scalar fallback](../../packages/orbital_mission_analysis/docs/mission_planning/thermal_network.md#batch-replay) covers single steps, analytic nodes, surfaces, drives, electrical strings, callback-dependent cell feedback, evidence and budget gates. Exhausted trials remain unknown. The separate Thermal model stays in Elixir. |
| [Reaction wheels](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/reaction_wheels.ex) | The [host hold](../../crates/orbital_mission_analysis_hold/src/wheel.rs) replays prescribed stationary rows on the [resource mesh](../../crates/orbital_mission_analysis_mesh/src/lib.rs). The portable plant serves simulation. | Keep mode selection. The [native hold](../../packages/orbital_mission_analysis/native/platform/src/wheels.rs) assumes stationary attitude and repeats both rotations each tick. |
| [Resource runner](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/runner.ex) | Host evaluates ordered model batches and terminal bounds for supported configurations. | Elixir owns callback dispatch, policy, distributed jobs and reports. Keep arbitrary providers outside native loops. |

### Attitude and pointing

The existing portable controller and host simulator cover tracking and
propagation. The [host torque interface](../../crates/orbital_attitude_simulation/src/forces.rs)
accepts deterministic external loads at integration stages. The
[magnetic example](../../examples/attitude_simulation_consumer/src/magnetic.rs)
uses the host forcing sample. The dynamics adapter decodes packed rows and
selects the existing ground environment. This extends an existing Rust kernel.
The [host slew planner](../../crates/orbital_attitude_slew/src/lib.rs)
constructs timed transitions and checks fixed cones. The [external example](../../examples/attitude_slew_consumer/README.md)
checks a mounted triad and uses one [borrowed vehicle](../../crates/orbital_attitude_vehicle/src/lib.rs)
and fixed allocation for a pyramid detour, a moving control reference and
ideal simulation. Rust validates supplied rows and prepares directional
limits or stored envelopes for flat motors at rest endpoints. This extends
the standalone Rust interface. Elixir still constructs ground allocations,
including minimax fans, packs profiles and handles disturbance integration
and path-dependent momentum.

| Current computation | Rust destination | Elixir/OTP boundary and checks |
| --- | --- | --- |
| [Motion](../../packages/orbital_attitude/lib/orbital/attitude/motion.ex) | Host emits the direct phase clock after limit binding. Elixir retains wait layouts and ground queries. | Keep saved plans and requests. Compare nonzero endpoint rates, joins and [single-phase host replay](../../crates/orbital_attitude_phase/src/lib.rs) including normalization order. |
| [Wheel allocation and agility](../../packages/orbital_attitude/lib/orbital/attitude/motion) | [Portable agility](../../crates/orbital_attitude_agility/src/lib.rs) selects prepared regions and limits zero-momentum candidate axes in [detour searches](../../packages/orbital_attitude/lib/orbital/attitude/motion/keep_out/search.ex). | Elixir keeps preparation, scalar directional timing and route policy. See the [downstream batch](../../examples/attitude_agility_consumer/src/main.rs). |
| [Stored momentum and disturbance](../../packages/orbital_attitude/lib/orbital/attitude/motion/envelope.ex) | [Host envelopes](../../crates/orbital_attitude_envelope/src/lib.rs) size fixed-axis phases, batch candidate legs and diagnose saved commands. [Portable reductions](../../crates/orbital_attitude_agility/src/envelope.rs) enforce simultaneous wheel constraints. | Elixir binds endpoints, rotates body inputs, advances momentum and assembles evidence. Compare the [standalone batch](../../examples/attitude_envelope_consumer/src/main.rs) and [ground plans](../../packages/orbital_attitude/test/envelope_test.exs). |
| [Keep-out](../../packages/orbital_attitude/lib/orbital/attitude/motion/keep_out) | Host checks continuous fixed arcs and selects among 40 timed detours using prepared wheel batches. | OTP binds constraints, handles moving providers and torque vetoes, splices layouts and reports refusals. Verify [frozen plans and callbacks](../../packages/orbital_attitude/test/slew_test.exs). |
| [Pointing laws](../../packages/orbital_attitude/lib/orbital/attitude/law.ex) and [profiles](../../packages/orbital_attitude/lib/orbital/attitude/profile.ex) | Host resolves mounted directions, Hermite interpolation and derivatives. Extract typed math from [native pointing](../../packages/orbital_attitude/native/dynamics/src/pointing.rs). | Keep AEM/ACM conversion, provider dispatch and dynamics result decoding. Preserve degree units, singular roll and missing derivatives. |
| [Articulation](../../packages/orbital_attitude/lib/orbital/attitude/articulation.ex) | [Host articulation](../../crates/orbital_attitude_articulation/src/lib.rs) extracts rate-limited motion, winding selection and enclosure from the optional binding. | Elixir keeps command preparation, scalar motion and idle alternatives. A portable advance still needs injected float math (sqrt, floor, ceil, round) and a portable caller. |
| [Path](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/path) and [attitude evaluator](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/attitude/evaluator.ex) | [Host limb checks](../../crates/orbital_mission_analysis_hold/src/limb.rs) cover prescribed holds. Moving angular proofs and placement remain separate. | Keep custom checks, policy, caching and evidence. Compare [native holds](../../packages/orbital_mission_analysis/native/platform/src/hold.rs) separately from moving paths. |

#### Attitude simulation and independent checks

The [measured driver](../../crates/orbital_attitude_simulation/src/measured.rs)
extends host Rust. The [downstream caller](../../examples/attitude_simulation_consumer/src/measured.rs)
uses the portable attitude filter and tracking law. Ground continues to
select passive, prescribed torque or ideal tracking in one batch.

| Existing caller | Potential reuse | Independent role retained |
| --- | --- | --- |
| [Control test plant](../../crates/orbital_attitude_control/tests/closed_loop/sim/plant.rs) and [sensor delivery](../../crates/orbital_attitude_control/tests/closed_loop/sim/mod.rs) | Nominal holds and delayed measurements can run downstream. A reverse dependency from portable control to the host would create a cycle. | Four-wheel fixed-step rotation and stop times check the adaptive plant independently. |
| [Capacity](../../crates/orbital_attitude_control/tests/closed_loop/sim/capacity) and [determination](../../crates/orbital_attitude_control/tests/closed_loop/sim/determination) | Reuse message delivery for future host experiments. Fault injection, recovery policies and study schedules remain specific to the harness. | Retain independent saturation and filter checks, including mid-hold stops. |
| [Bench recording](../../packages/orbital_bench/native/observation/src/record.rs) | [Standalone replay](../../examples/fixed_observation_consumer/README.md) uses the measured host loop. The original four-wheel recording retains fixed substeps. | Keep recovery and frame composition in the example until a second caller needs the same policy. Attitude simulation owns the missing estimator bound handoff. Preserve replay identity and the [speed bound](../../packages/orbital_bench/native/observation/src/tracking.rs). |
| [Nadir scoring](../../packages/orbital_bench/native/observation/src/nadir/score.rs) and [disturbed checks](../../packages/orbital_bench/native/observation/src/nadir/envelope/moving_field/disturbed/check.rs) | Dynamics can be compared in a future review. Subdivision, independent forces and continuous bounds require separate evaluation. | Keep independent truth, convergence checks and the existing observation profile. |

### Propagation and environment

[Orbita](../rust.md#dated-point-mass-orbits) binds a dated Earth-centred
state, model, run and requested stop to a host DOP853 result for standalone
Rust callers. The [direct caller](../../examples/orbit_direct_consumer/src/main.rs)
keeps custom dynamics and raw samples outside that result. Ground
propagation, OTP workflows and replay retain their existing owners.

[Grabitate](../rust.md#point-mass-acceleration-and-local-derivatives) owns
the standalone host point-mass law for Astro. Its ordinary and derivative
calls share one expression. Any future consolidation must preserve the
operation order in Numerical.Gravity and orbital_j2, the static field's
monopole convention, the differential third-body branches, navigation's
fused zonal calculation and the crosslink adapter's fallback. No ground
caller or OTP responsibility changes here.

The [integrated example](../../examples/propagation_replay_consumer/README.md)
binds a retained DOP853 history to generic station search and independently
checks access on emitted anchors. On the ground, Events still searches
retained histories in Elixir. Sampled anchors reach native access. The
test generation provider converts elapsed battery time to absolute solar
epochs. Production callers must supply matching state and solar epochs.

[Prepared body evaluation](../rust.md#prepared-body-ephemerides) now serves
eligible public ephemeris batches. [Trajectory.Numerical](../../packages/orbital_astro/lib/orbital/astro/trajectory/numerical.ex)
prepares the same analytic or SPK position handles for third-body gravity.
[Host composition](../rust.md#prepared-environmental-arcs) integrates eligible
ordered forces in one call. OTP retains provider selection, scale policy,
variational dispatch and independent scalar checks.

| Current component | Rust destination | Elixir/OTP and checks to retain |
| --- | --- | --- |
| [Foundation](../../packages/orbital_foundation/lib/orbital/foundation/) | Portable estimate tags, [checked vector inputs](../rust.md#checked-vector-inputs), rotation arithmetic and [dated moving frames](../rust.md#dated-moving-frames) already exist. Host callers need state-to-element conversion, ellipsoid calculations and remaining historical and relativistic scale transforms. Astro uses host orientation for modern UTC, TAI, TT and geocentric TDB study bounds. | Keep public epoch, unit and normalized quaternion APIs. Preserve split precision and leap policy. Avoid a generic matrix rewrite. |
| [Numerical presets and integrators](../../packages/orbital_astro/lib/orbital/astro/propagators/numerical/) | [Host DOP853](../../crates/orbital_astro_numerical/src/lib.rs) owns state-only gravity and prepared environmental arcs, continuous contact refinement and retained sampling through Numerical.propagate and propagate_at. RK4, step doubling, unsupported combinations and fleet sampling remain in Elixir. | Retain backend selection, custom callback paths and checkpoint handling. Compare accepted steps, restarts and output order. |
| [Variational equations](../../packages/orbital_astro/lib/orbital/astro/propagators/numerical/variational.ex) and [burn dynamics](../../packages/orbital_astro/lib/orbital/astro/propagators/burn_dynamics.ex) | Host state transition and parameter columns, covariance propagation, mass changes and impulse jumps. | Keep scenario and maneuver specification. Check derivatives on each side of a burn and the declared state ordering. |
| [Forces](../../packages/orbital_astro/lib/orbital/astro/force_models/) | Host third-body acceleration and single-body gradient are available. [Prepared drag and pressure](../rust.md#prepared-drag-and-solar-pressure) expose accelerations and partials. Ground drag evidence uses the constant-rate exponential law. Host arcs combine both with prepared third bodies. Time-dependent gravity still needs orientation and tide inputs. Extend static gravity only after comparing the [tide kernel](../../packages/orbital_astro/native/gravity_field/src/tides.rs). | Supply ordered configurations and validated tables. Preserve switch surfaces, units and summation order. |
| [Atmosphere](../../packages/orbital_astro/lib/orbital/astro/environment/nrlmsise00.ex) | Extract [native MSIS](../../packages/orbital_astro/native/msis/) profiles and harmonics into host Rust after reviewing generated coefficients and provenance. | Retain weather ingestion, quality checks and UTC slot selection. Test storm history and leap boundaries. |
| [Ephemerides and shadow](../../packages/orbital_astro/lib/orbital/astro/environment/) | Host prepared segment evaluation is available. Retain analytic fitting and port disc union separately. Single-disc forces share the trajectory lens with distinct switching margins. | Keep file checks, provider choice and input coverage. Check contacts and overlapping occultors. |
| [Frames](../../packages/orbital_astro/lib/orbital/astro/frame_transform/) and [station motion](../../packages/orbital_astro/lib/orbital/astro/station_motion/) | The host orientation library now owns the extracted packed leap, TT and ERA resolution and sequential rotation factors. [Earth state preparation](../rust.md#earth-state-preparation) ports split scale conversion, daily and CIP derivatives and both directions of prepared GCRF and EME2000 ↔ ITRF. The host TEME transform adds frozen-pole spin and composes the inverse CIO edge. Ground TEME, exact CIP and station motion remain in Elixir. Extract [ocean phase sums](../../packages/orbital_astro/native/ocean_loading/) with supplied constituents. | Retain provider resolution, table provenance and checks on packed UTC and TAI keys before batch reuse. Verify velocity transport, displacement and rates independently. |
| [Trajectory](../../packages/orbital_astro/lib/orbital/astro/trajectory/) and [constellation design](../../packages/orbital_astro/lib/orbital/astro/constellation/) | Host Hermite sampling, acceleration bounds, shell construction and phasing. Compare the existing trajectory crate before extending it. | Keep provider resolution, scenario supervision and the borrowed [trajectory decoder](../../packages/orbital_astro/native/trajectory_nif/). Verify exact endpoints and plane order. |
| [Orbit data](../../packages/orbital_orbit_data/lib/orbital/orbit_data/) and [SGP4 batches](../../packages/orbital_sgp4/lib/orbital/sgp4/batch.ex) | The [host SGP4 ephemeris](../../crates/orbital_sgp4_ephemeris/src/lib.rs) binds split UTC and offers TEME and GCRF states. OEM Hermite evaluation and covariance sampling remain open. Reconcile [mixed catalog interpolation](../../packages/orbital_sgp4/native/sgp4/src/lib.rs) with the standalone SGP4 caller. | Keep catalog stores, parsing and tile placement. Test split TAI and UTC paths, endpoint inclusion, failure bytes and both source notices. |
| [Nx propagators](../../packages/orbital_propagators_nx/lib/orbital/propagators_nx/) | Host two-body and J2 batches are comparison targets. Benchmark against the existing J2 crate before changing dispatch. | Retain optional Nx/EXLA backends, shape checks and independent comparison data. |
| [Lifetime](../../packages/orbital_lifetime/lib/orbital/lifetime/) | Host drag quadrature, orbit averaging, decay crossing, reentry fit and ensemble statistics. | Supply weather and distribute cases. Compare crossing times, fit failures and percentile ranks. |

### Estimation, maneuvers and conjunctions

The [host update](../rust.md#ground-filter-updates) serves extended and
unscented observations through one Estimation binding. Prepared measurements and batch fits use the same binding. Keep the blocked fit QR and the portable
minute navigator separate from the general ground update.

The [navigation and maneuver application](../../examples/navigation_maneuver_consumer/README.md)
joins those owners at a simulated caller. Estimation and ManeuverDesign
still need a production handoff for validity, uncertainty and provenance.
A batch fit supplies covariance at an epoch but no expiry or approval.
Estimation retains prediction, clones and smoothing pending a history
and noise contract. Carrier, frequency and ionosphere paths need their
own media and partials checks. Astro retains variational burn propagation
until state and parameter columns can be verified together. ManeuverDesign
retains transfer seeds and station forecasts for separate event and
checkpoint comparisons. Deployment needs independent assignment fixtures.
Conjunction keeps encounter and screening math pending tail and ordering
checks, with native probability integration a separate dependency review.

| Current component | Rust destination | Elixir/OTP and checks to retain |
| --- | --- | --- |
| [Estimation filters](../../packages/orbital_estimation/lib/orbital/estimation/filter/) | Host Rust computes design projection, joint factor, innovation, gate, posterior and raw diagnostics. Portable navigation stays bounded. | Keep callbacks, ordering and history. Prediction, process noise, sigma generation and smoothing remain in Elixir. Check the frozen algebra, independent Orekit arcs and worker artifacts. |
| [Station measurements](../../packages/orbital_estimation/lib/orbital/estimation/station/) and [GNSS](../../packages/orbital_estimation/lib/orbital/estimation/gnss.ex) | [Host measurements](../rust.md#prepared-estimation-measurements) compute GNSS frame and covariance transforms, light times, ranges, rates, angles, Niell delay and Cartesian partials. | Keep frame and time policy, TDM decoding, site preparation and callbacks. Estimation retains carrier and ionosphere models and integer station states. Check both tags, rotated velocity, Orekit references and worker replay. |
| [Batch fit](../../packages/orbital_estimation/lib/orbital/estimation/linearization.ex) and [study](../../packages/orbital_estimation_study/lib/orbital/estimation_study.ex) | [Host iteration](../rust.md#batch-orbit-fitting) whitens and edits residuals, assembles the scaled design, solves by blocked QR, checks convergence and recovers joint and mapped covariance. | Keep measurement preparation, callbacks, wrapping, propagation inputs, group statistics, manifests, scheduling and evidence. Verify [prepared replay](../../examples/estimation_fit_consumer/README.md), independent GLS, Orekit and worker retry. |
| [Propulsion](../../packages/orbital_propulsion/lib/orbital/propulsion.ex) and [Budget.evaluate](../../packages/orbital_maneuver_design/lib/orbital/maneuver_design/budget.ex) | [Portable operating points and tank loading](../rust.md#fixed-propulsion) now serve compilation and instantiation. [Host replay](../rust.md#maneuver-budget-replay) sizes and charges ordered burns, checks unit limits and stops at exhaustion. | Bind components, policy and plan identity. Retain independent record and report checks. Verify the [catalog transfer and refusal](../../examples/maneuver_budget_consumer/README.md). |
| [Maneuver design](../../packages/orbital_maneuver_design/lib/orbital/maneuver_design.ex) | [Host targeting](../rust.md#maneuver-targeting) now computes corrections, active bounds and trial selection for solve/2. | Elixir retains transfer seeds, propagated goal callbacks, validation, plan serialization and burn replay. Verify the [transfer and refusals](../../examples/maneuver_targeting_consumer/README.md). |
| [Station keeping](../../packages/orbital_maneuver_design/lib/orbital/station_keeping/) | Host altitude, ground-track and GEO forecasts, peak searches and maneuver selection. | Retain policy inputs and checkpoint identity. Compare event order and rebasing. |
| [Deployment](../../packages/orbital_deployment/lib/orbital/deployment/) | Host release geometry, drift, window solves and minimum-sum or bottleneck slot assignment. | Keep study inputs and distributed replays. Check forbidden edges, ties and unmet deadlines. |
| [Conjunction geometry](../../packages/orbital_conjunction/lib/orbital/conjunction/) | Host closest-approach roots, encounter projection, disc quadrature and covariance sensitivity. | Retain message normalization and policy. Check zero relative speed, covariance clipping and narrow tails against independent fixtures. |
| [Screening](../../packages/orbital_conjunction/lib/orbital/conjunction/screening/) and [avoidance](../../packages/orbital_conjunction/lib/orbital/conjunction/avoidance/) | Host pair scoring, avoidance search and rescreening. Separate [3D probability integration](../../packages/orbital_conjunction/native/pc3d/) only after dependency and tail review. | Keep ingestion, deduplication, spill, worker pools and report assembly. Verify rejected pairs and deterministic ordering. |

### Events, coverage and payload physics

The [standalone J2 case](../../examples/access_windows_consumer/README.md)
provides ordered windows and sightlines. Elixir still builds CIP tables,
evaluates dense and frame-graph sources and runs generic scene callbacks.
The optional coverage scan uses a sensor-dependent distance margin and
approximate spin between ten-second frames. It remains a separate extraction.

A useful first case takes prepared trajectory samples and fixed sites
through an access search and a capacity calculation. Compare against an
exhaustive scan for missed sites, event ordering, grazing contacts and
time clipped at a batch boundary. Feed the same intervals into scheduling.

| Current computation | Rust destination | Elixir/OTP boundary and checks |
| --- | --- | --- |
| [Event search](../../packages/orbital_events/lib/orbital/events/event_search.ex) and [detectors](../../packages/orbital_events/lib/orbital/events/event_detectors/) | The [host access library](../../crates/orbital_events_access/src/lib.rs) replaces Hermite elevation, run grouping and refinement in AccessWindows and TargetVisibility and the Products grid search. Generic Cargo station scans also accept dated ephemerides. Eclipse, ground-track and occultation remain open. Extract [crosslink geometry and scans](../../packages/orbital_events/native/crosslink/src/) with explicit sample support. | Retain custom functions, source resolution and catalogs. Compare event count, root tolerance, crossing direction and endpoint ownership. |
| [Site index](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/discovery/site_index.ex), [screens](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/pair_screen.ex) and [window refinement](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/window_refinement.ex) | Host builds spatial bounds and refines candidate windows. | Partition sparse work, budget evaluations, dispatch providers and stream results. Test poles, antimeridian and no false exclusions. |
| [Coverage grid](../../packages/orbital_coverage/lib/orbital/coverage/grid.ex) and [source](../../packages/orbital_coverage/lib/orbital/coverage/source.ex) | Host constructs weighted sites or equal-area rings and combines them with [native access scans](../../packages/orbital_coverage/native/coverage/src/). | Retain region and input selection, batch placement and reporting. Compare point order, gap statistics and area weights. |
| [Imager](../../packages/orbital_imager/lib/orbital/imager/) | Host evaluates discovery, target-centered footprint and worst-axis sampling distance. | Preserve the declared optical assumptions, source binding and rejection reasons. Check horizon and field edges. |
| [Reflector](../../packages/orbital_reflector/lib/orbital/reflector/models/illumination/) and [beam paths](../../packages/orbital_reflector/lib/orbital/reflector/path/) | [Host reflector](../../crates/orbital_reflector_illumination/src/lib.rs) evaluates projected overlap, reflected flux, interval screening, sampled search and ranked sizing for Indexed, Search, NativeIntervals and IlluminationSizing. | Retain site policies and evidence. Check partial illumination, darkness and grazing intervals. |
| [Radio and optical links](../../packages/orbital_link/lib/orbital/link/) | Host evaluates antenna tables, polarization, atmosphere, propagation loss, sensitivity and link margin. Review dependencies in [optical scans](../../packages/orbital_link/native/optical/) before extraction. | Load weather and calibration data with quality and coverage metadata. Preserve decibel and linear conversions, interpolation and missing data policy. |
| [Pass solver](../../packages/orbital_link/lib/orbital/link/pass_capacity/solver.ex) and [transceiver](../../packages/orbital_transceiver/lib/orbital/transceiver/budget.ex) | [Host pass service](../../crates/orbital_link_pass/src/lib.rs) detects brackets, verifies refinements and integrates fixed-clock service. The [consumer](../../examples/link_pass_consumer/README.md) also uses standalone transmission and vacuum RF. | Ground build and replay retain RF, geometry callbacks and midpoint recursion, including tables and atmosphere. A built-in geometry and RF provider could eliminate callback staging. Transceiver and point budgets remain in Elixir. |
| [Radiation](../../packages/orbital_radiation/lib/orbital/radiation/) | Host integrates spectra and phase fluence, reusing [field, map and dose](../../packages/orbital_radiation/native/radiation/src/) with typed inputs. | Retain map provenance and resource handles. Compare endpoint weights, species, phase scaling and units. |

### Contact allocation and scheduling

Reduced station packing now runs in [host Rust](../../crates/orbital_contacts_capacity/src/lib.rs).
The [external caller](../../examples/contact_capacity_consumer/src/main.rs) and
[ground replay](../rust.md#station-capacity-packing) cover prepared groups.
The [contention consumer](../../examples/contact_contention_consumer/src/main.rs)
feeds ordered station choices to that packer. The network solver was extracted separately from the existing native binding.

| Current implementation | Engineering destination | Retain in Elixir/OTP |
| --- | --- | --- |
| [Capacity packing](../../packages/orbital_contacts/lib/orbital/contacts/contact_planning/contact_allocation/capacity_packing.ex) | Migrated. Host Rust resolves demand, takes the group minimum and packs selected before deferred contacts with the existing 1e-9 allowance. | Choose eligible rows, defaults and recommendations. Annotate original rows and apply approvals. |
| [Contention](../../packages/orbital_contacts/lib/orbital/contacts/contact_planning/contact_contention.ex) and [station calendars](../../packages/orbital_contacts/lib/orbital/contacts/ground_network/station_calendar/) | Migrated grouping, overlap metrics and ranking to [host Rust](../../crates/orbital_contacts_contention/src/lib.rs). | Prepare identities, priorities and calendar context. Apply approvals and publish advisory reports in ground order. |
| [Network](../../packages/orbital_contacts/lib/orbital/contacts/network.ex) and [existing NIF](../../packages/orbital_contacts/native/network/src/) | [Host Rust](../../crates/orbital_contacts_network/src/lib.rs) owns the light-time merge, staged assignment, snapshot routing, booked delivery and declared-chain evaluation. [Standalone replay](../../examples/contact_network_consumer/README.md) checks directional capacity. | Resolve optical windows, map ids and pools, order flows and report totals. Keep relay policy, approvals and publication in OTP. The adapter owns binaries, locks and BEAM resources. |
| [Shared demand](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/scheduling/shared_demand.ex) | [Host scheduling](../rust.md#shared-site-demand) selects joint routes through twelve eligible windows, scores bounded asset routes, trims capacity and debits service. | OTP forms waves, charges admission, checks accepted activities and publishes summaries. Capture reassignment retains its own resource ledger. |
| [Verified route](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/scheduling/verified_route.ex) and [fleet](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/scheduling/verified_fleet.ex) | Host Rust scores prefix extensions, tracks debits and prunes the bounded frontier. | Own worker admission, retries, obsolete jobs, audit and publication order. |
| [Relay](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/scheduling/relay.ex) and [intervals](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/scheduling/intervals.ex) | Host Rust evaluates chronological windows, occupancy, gaps and minimum-duration retries. | Resolve caller evaluation functions and task budgets outside native loops. |
| [Inventory](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/scheduling/inventory.ex) and [contact ledger](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/scheduling/contact_ledger.ex) | Separate future host work tracks FIFO frame lots, deadlines and playback. Portable recorder balance governs physical admission. | Bind request IDs and retain independently replayable evidence. |

### Campaign optimization and replanning

[Standalone ranking](../../examples/candidate_ranking_consumer/src/main.rs)
and the campaign planner now share the host ordering algorithm. See
[ground parity and limits](../rust.md#candidate-ranking).

| Current implementation | Engineering destination | Retain in Elixir/OTP |
| --- | --- | --- |
| [Local search](../../packages/orbital_optimization/lib/orbital/optimization/local_search.ex) and [comparison](../../packages/orbital_optimization/lib/orbital/optimization/comparison.ex) | Host Rust now sums ordinary terms in name order, ranks eligible alternatives, orders rejections and compares scores with the seed. Pareto dominance remains in Elixir. | Invoke caller functions and construct explanations and certificates. |
| [Search generators](../../packages/orbital_optimization/lib/orbital/optimization/search/) | [Host Rust](../rust.md#deterministic-search-generation) generates bounded axis moves for local search and certificates, and epoch-major grid indices for Studies. | Bind scenarios, distribute evaluations and independently replay traces and certificates. Retain exceptional inputs, Monte Carlo seed expansion and Box–Muller draws. |
| [Candidate refresh](../../packages/orbital_campaign/lib/orbital/campaign/candidate_refresh/) | Host Rust computes quality factors, demand and candidate filters. | Choose trusted inputs, refresh policy and provenance. |
| [Feasibility](../../packages/orbital_campaign/lib/orbital/campaign/planner/hard_feasibility.ex) | [Host Rust](../rust.md#campaign-feasibility) now evaluates charge minima, completion and shortfall before ranking. | Validate evidence bindings, retain wide integer downlink arithmetic and assemble reports. Replanning preserves per-branch policy order. |
| [Strategic scores](../../packages/orbital_campaign/lib/orbital/campaign/planner/strategic_score_terms.ex) | [Host Rust](../rust.md#strategic-branch-scoring) now computes activity metrics, downlink ratios and ordered objectives for [Replanning](../../packages/orbital_replanning/lib/orbital/replanning/strategy_branch_evaluation.ex). | Select evidence and priorities, count risk kinds and approvals, preserve exceptional arithmetic and pre-policy resource margins, rank and publish. |
| [Collection latency](../../packages/orbital_campaign_evidence/lib/orbital/campaign_evidence/collection_latency_downlinks.ex) | Host Rust finds the earliest eligible downlink after observation, distinguishing zero latency from no match. | Bind activity identity, source windows and evidence contracts. |
| [Repair scores](../../packages/orbital_replanning/lib/orbital/replanning/repair_score_terms.ex) | [Host Rust](../rust.md#repair-objectives) computes movement, churn, pressure penalties and the ordered total for each repair. | Prepare evidence, preserve exceptional arithmetic and publish the explanation. |
| [Replacement selection](../../packages/orbital_replanning/lib/orbital/replanning/repair_replacement_selection.ex) | [Host Rust](../rust.md#replacement-ranking) ranks each eligible batch by semantic priority, projected score, churn, start and ID. | Apply eligibility and duplicate rules, interpret projected reports, preserve exceptional arithmetic and accept changes in chronological order. |
| [Feedback weights](../../packages/orbital_replanning_evidence/lib/orbital/replanning_evidence/realized_feedback_weights.ex) | Host Rust can reduce validated value and weight pairs alongside scoring. | Preserve aliases, missing-weight defaults, trust checks and source labels. |
| [Activity lifecycle](../../packages/orbital_activity/lib/orbital/activity/timeline/) and [timeline transitions](../../packages/orbital_timeline/lib/orbital/timeline/transitions/) | Retain lifecycle policy in Elixir. Supply fixed windows and locks as constraints to host Rust. | Validate transitions, preserve approvals and execution state, and publish revisions. |

## Native bindings and experiments

The [orbit query boundary](../rust.md#orbit-queries) shares existing host
Rust across trajectory, coverage, platform, illumination and Events.
The [external example](../../examples/ephemeris_consumer/README.md) replaces
the provider and checks both capabilities. This interface change adds
no Elixir port. The adapters still own the batch calls. Typed samples, explicit arc spacing and
typed leap publications now serve both Cargo and ground callers.
Host Rust also owns the checked disk geometry, contact budget diagnostics,
orientation failures and bounded J2 coast. The adapters translate these
results to the existing status terms and scalar fallback requests. The [standalone station search](../../examples/access_windows_consumer/README.md)
queries SGP4 directly. Production dispatch still uses sampled ground batches.


The [workspace](../../Cargo.toml) has sixteen portable libraries,
forty-four host libraries, one test support crate and one bench harness. Of the 41 package-local native
roots, 39 are bindings or binding helpers. The other two are the observation
experiment and the control target. Two more development experiments live
under the bench and link dev directories.

| Present build path | What to do |
| --- | --- |
| Mix compilers for Estimation, the shared battery and thermal binding, solar arrays, energy and ordered projection, propulsion, search, ranking, campaign feasibility and strategy, repair objectives and replacement ranking, recorder, scheduling, mission timeline, earth orientation, drag evidence, adaptive numerical arcs, prepared ephemerides, dynamics, SGP4, access, crosslink, capacity, contention, network, optical, pass capacity, maneuver targeting and budgeting, pc3d and radiation | Retain loading, decoding, scheduling and error mapping. Identify remaining science in each adapter using the domain tables. |
| Optional builds for gravity, J2 batch, MSIS, ocean loading, coverage, platform and illumination | Preserve explicit opt-in and current fallback behavior while extracting reusable kernels. Document whether the caller needs a build step. Do not turn optional backends into mandatory dependencies. |
| [Trajectory decoder](../../packages/orbital_astro/native/trajectory_nif/src/lib.rs) | Both adapters share handle decoding. Platform encodes ground reports. Reflector search caches typed observations. The [orientation decoder](../../packages/orbital_astro/native/orientation_wire/src/lib.rs) also serves frame and access batches. Keep wire details in these adapters. |
| Bench observation, variational right-hand side, wave optics and control target | Retain study drivers, test-specific assumptions, FFT dependencies and linker profiles in their own roots. Promote only a separately verified calculation with a real caller. |

See [native root constraints](../rust.md#remaining-native-roots) for coefficient
provenance, dependencies, minimum toolchains and cases to reproduce. Existing
binding code needs a consumer and a portability review before extraction.

## Package coverage

This index covers tracked Elixir source files under each Mix project's
`lib/` on 1 January 2027. Counts indicate the size of the review surface.
Each row links to its current source. P means portable Rust, H means host
Rust, E means retained Elixir/OTP and UI means Phoenix. In mixed rows the
domain tables above split the responsibilities. Keep independent reference
implementations even where they perform significant calculations.

| Project | .ex files | Destination | Boundary |
| --- | ---: | --- | --- |
| [orbital_activity](../../packages/orbital_activity/lib/) | 94 | H/E | Activity windows and constraints feed search. Keep facet validation, approvals and lifecycle in OTP. |
| [orbital_artifact](../../packages/orbital_artifact/lib/) | 37 | E | Schema contracts, canonical encoding, identity and safe export. |
| [orbital_assurance](../../packages/orbital_assurance/lib/) | 24 | E | Model acceptance and safety evidence summaries. Keep independent review policy. |
| [orbital_astro](../../packages/orbital_astro/lib/) | 157 | H/E | Propagation, environment, force partials and geometry. Keep providers and scenario supervision. |
| [orbital_attitude](../../packages/orbital_attitude/lib/) | 31 | P/H/E | Prepared motion, wheel limits and tracking, host slew search, Elixir plan binding. |
| [orbital_bench](../../packages/orbital_bench/lib/) | 20 | E | Study drivers, workloads and comparison evidence. Isolate research code from public libraries. |
| [orbital_cadence](../../packages/orbital_cadence/lib/) | 5 | E | External workflow admission and lifecycle compatibility. |
| [orbital_campaign](../../packages/orbital_campaign/lib/) | 280 | H/E | Candidate filters, constraints and score terms. Preserve plan assembly and approval context. |
| [orbital_campaign_evidence](../../packages/orbital_campaign_evidence/lib/) | 263 | H/E | Downlink latency attribution. Keep source validation and evidence contracts. |
| [orbital_ccsds](../../packages/orbital_ccsds/lib/) | 88 | H/E | Extract reusable state and attitude conversions with consumers. Keep syntax, message validation and wire conventions. |
| [orbital_components](../../packages/orbital_components/lib/) | 20 | H/E | Mass and power arithmetic. Keep catalog resolution, declarations and provenance. |
| [orbital_conjunction](../../packages/orbital_conjunction/lib/) | 36 | H/E | Encounter search, probability and avoidance. Retain ingestion and policy. |
| [orbital_contacts](../../packages/orbital_contacts/lib/) | 148 | H/E | Allocation and capacity calculations. Keep booking workflow, calendars and provider handoff. |
| [orbital_coverage](../../packages/orbital_coverage/lib/) | 5 | H/E | Grid weights, access and gaps. Keep study inputs and reports. |
| [orbital_data_storage](../../packages/orbital_data_storage/lib/) | 8 | P/H/E | Portable recorder, host lot history and latency. Keep asset validation and exports. |
| [orbital_deployment](../../packages/orbital_deployment/lib/) | 8 | H/E | Drift, slot assignment and windows. Keep orchestration and replay inputs. |
| [orbital_dynamics](../../packages/orbital_dynamics/lib/) | 12 | E | Public facade, manifests, schema tooling and validation entry points. |
| [orbital_estimation](../../packages/orbital_estimation/lib/) | 31 | P/H/E | Bounded navigation and host estimation arcs. Keep measurement ingestion and result products. |
| [orbital_estimation_study](../../packages/orbital_estimation_study/lib/) | 5 | E | Tracking input bindings and study execution. Route fitting through estimation. |
| [orbital_events](../../packages/orbital_events/lib/) | 36 | H/E | Built-in searches, margins and root evaluation. Preserve callback contracts. |
| [orbital_evidence](../../packages/orbital_evidence/lib/) | 46 | E | Independent trajectory and event comparisons, tolerances and reference cases. |
| [orbital_fixtures](../../packages/orbital_fixtures/lib/) | 1 | E | Shared fixture location and test support. |
| [orbital_foundation](../../packages/orbital_foundation/lib/) | 31 | P/H/E | Typed metadata, rotations and host conversions. Retain public time, unit and validation semantics. |
| [orbital_governance](../../packages/orbital_governance/lib/) | 38 | E | Review requirements, authority, policy matching and approval decisions. |
| [orbital_imager](../../packages/orbital_imager/lib/) | 2 | H/E | Footprint and sampling. Retain request and model binding. |
| [orbital_lifetime](../../packages/orbital_lifetime/lib/) | 13 | H/E | Decay, disposal and reentry models. Keep weather supply and ensemble dispatch. |
| [orbital_lineage](../../packages/orbital_lineage/lib/) | 13 | E | Source matching, risk annotations and provenance. |
| [orbital_link](../../packages/orbital_link/lib/) | 39 | H/E | Channel, antenna, atmosphere and capacity. Preserve table ingestion and policy. |
| [orbital_maneuver_design](../../packages/orbital_maneuver_design/lib/) | 22 | P/H/E | Bounded propellant effects, host design and targeting. Keep maneuver plans and requirements. |
| [orbital_mission_analysis](../../packages/orbital_mission_analysis/lib/) | 136 | P/H/E | Resource updates, discovery, path checks, replay and scheduling. Retain admission, worker pools and streaming. |
| [orbital_mission_reference](../../packages/orbital_mission_reference/lib/) | 78 | H/E | Production sizing and screening belong with their host domains. Preserve reference runs, design bindings and independent comparisons. |
| [orbital_mission_verification](../../packages/orbital_mission_verification/lib/) | 34 | E | Keep independent bus, contact, wheel, thermal and plan checks separate from production kernels. |
| [orbital_optimization](../../packages/orbital_optimization/lib/) | 24 | H/E | Search, ranking and dominance. Retain caller functions and explainable certificates. |
| [orbital_orbit_data](../../packages/orbital_orbit_data/lib/) | 40 | H/E | Numerical interpolation and covariance evaluation. Retain ingestion, trust checks and catalogs. |
| [orbital_propagators_nx](../../packages/orbital_propagators_nx/lib/) | 5 | H/E | Compare host propagation against Nx. Keep optional backend and reference paths until equivalent. |
| [orbital_propulsion](../../packages/orbital_propulsion/lib/) | 3 | P/E | Portable fixed performance and tank allocation. OTP binds hardware and retains fidelity and evidence. |
| [orbital_radiation](../../packages/orbital_radiation/lib/) | 6 | H/E | Phase dose and flux. Retain source selection and model limits. |
| [orbital_reflector](../../packages/orbital_reflector/lib/) | 14 | H/E | Irradiance, beam paths and intervals. Preserve policy and artifacts. |
| [orbital_replanning](../../packages/orbital_replanning/lib/) | 262 | H/E | Repair ranking and branch comparison. Keep orchestration, protected activity and handoffs. |
| [orbital_replanning_evidence](../../packages/orbital_replanning_evidence/lib/) | 233 | H/E | Numeric feedback weighting. Keep source admission, defaults and branch evidence. |
| [orbital_resources](../../packages/orbital_resources/lib/) | 68 | P/H/E | Portable trace deltas and ordered planning projections. Retain policy, approvals and trace contracts. |
| [orbital_review](../../packages/orbital_review/lib/) | 225 | E | Independent consistency checks, quality gates and operator handoffs. |
| [orbital_sgp4](../../packages/orbital_sgp4/lib/) | 8 | H/E | Propagation, grid and ephemeris arithmetic. Preserve catalog API and time policy. |
| [orbital_studies](../../packages/orbital_studies/lib/) | 43 | E | Partitioning, supervised execution, data locks, checkpointing, retries and reports. |
| [orbital_timeline](../../packages/orbital_timeline/lib/) | 93 | H/E | Supply occupancy and dependency constraints to search. Keep lifecycle, integrity, feedback and publication. |
| [orbital_transceiver](../../packages/orbital_transceiver/lib/) | 3 | H/E | Link budgets and discovery. Keep hardware and mode selection. |
| [orbital_workbench](../../apps/orbital_workbench/lib/) | 46 | UI/E | Phoenix edits and visualizes. OTP runs previews, caching, design compilation workflows and persistence. Route engineering math through ground APIs. |
| [orbital_workspace_tools](../../tools/orbital_workspace_tools/lib/) | 20 | E | Project selection, dependency audits, layer checks and build tooling. |

To reproduce the census, run the following from the repository root. Review
new projects, functions and bindings when the corresponding domain changes.

```sh
git ls-files '*/mix.exs'
git ls-files '*/lib/*.ex' | cut -d/ -f1-2 | sort | uniq -c
git ls-files 'packages/*/native/*/Cargo.toml' 'packages/*/dev/*/Cargo.toml'
cargo tree --workspace --edges normal --locked --offline
```
