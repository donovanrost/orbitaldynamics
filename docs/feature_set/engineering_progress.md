# Engineering migration progress

The [GitHub roadmap](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Rust+engineering+migration+with+distributed+Elixir%2FOTP+execution%22)
owns priorities, blockers and completion. This matrix records what the
code implements. Link uncovered variants to work in the owning epic.
Read each row alongside the [engineering inventory](engineering_inventory.md).
The component links identify the owning code. The Cargo column links to public
workspace code for the named subset. The ground column records the scope of
reuse in supported paths. A dash means no shared implementation is credited
here. Embedded kernels still need extraction from a package binding. Elixir
calculations still need a port unless a retention decision is recorded.

Update the affected rows with each switch. Keep distinct variants visible,
including scalar fallbacks. Record independent reference checks, external
consumer coverage, distributed replay and limits in the [Rust guide](../rust.md)
or linked package guide. A partial row does not establish whole-domain
completion. Count neither examples nor relocated bindings as new ports.

The [standalone planner](../../examples/mission_planning/README.md) is the
first combined check. It uses a synthetic single-station grant. See the
[verification guide](recommended_roadmap.md#engineering-delivery-sequence)
for application checks. The [native root register](engineering_inventory.md#native-bindings-and-experiments)
also covers test harnesses, shared decoders and optional builds.


## Spacecraft resources and models

| Component | Cargo library | Ground reuse | Remaining calculation or retained responsibility |
| --- | --- | --- | --- |
| [Mass](../../packages/orbital_components/lib/orbital/components/mass.ex) and [electrical load](../../packages/orbital_components/lib/orbital/components/electrical_load.ex) | — | — | Elixir mass growth and mode loads |
| [Recorder and ledger](../../packages/orbital_data_storage/lib/orbital/data_storage) | [data_storage_recorder](../../crates/orbital_data_storage_recorder/src/lib.rs), [data_storage_ledger](../../crates/orbital_data_storage_ledger/src/lib.rs) | Recorder histories and fleet budgets | Retain source validation and policy in OTP |
| [Timeline storage](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/data_storage.ex) | [mission_analysis_timeline](../../crates/orbital_mission_analysis_timeline/src/lib.rs) | Compact and full Runner batches with assigned service and required playback | Mission analysis keeps provider order, evidence, proofs and [scalar cases](../rust.md#mission-recorder-timeline). Data storage retains FIFO attribution. |
| [State trace](../../packages/orbital_resources/lib/orbital/resources/resource_state_trace.ex) and [projection](../../packages/orbital_resources/lib/orbital/resources/resource_projection.ex) | [resources_energy](../../crates/orbital_resources_energy/src/lib.rs), [data_storage_recorder](../../crates/orbital_data_storage_recorder/src/lib.rs), [resources_projection](../../crates/orbital_resources_projection/src/lib.rs) | Trace deltas and [ordered projections](../rust.md#ordered-resource-projection) with or without capacity | OTP selects effects, labels ignored activities and renders evidence. Planned service cannot establish a confirmed state. |
| [Fixed advisory replay](fixed_advisory_integration.md) | [resources_shadow_observation](../../crates/orbital_resources_shadow_observation/src/lib.rs) with portable navigation and control, host simulation and planning comparison | Independent Activity, StateTrace and Projection checks on loopback workers | Simulation only. The caller owns measurement provenance, storage evidence and clock continuity. OTP retains authority and recovery. |
| [Battery](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/battery.ex) | [power_balance](../../crates/orbital_mission_analysis_power_balance/src/lib.rs), [battery_circuit](../../crates/orbital_mission_analysis_battery_circuit/src/lib.rs), [power_loop](../../crates/orbital_mission_analysis_power_loop/src/lib.rs) | [Declared power batches](../rust.md#regulated-battery-replay) for energy and fixed-temperature converter packs, plus [paired feedback](../rust.md#combined-resource-replay). Extracted [platform traversal](../rust.md#power-loop) with supported-prefix refusal and [direct bus coupling](../rust.md#direct-bus-replay) | Mission analysis retains scalar screens, bounds, short or unknown chunks, provider callbacks, solar feedback and ageing |
| [Generation](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/generation) | [mission_analysis_solar](../../crates/orbital_mission_analysis_solar/src/lib.rs) | [Fixed-array batches](../rust.md#solar-generation) in certified route transfers and finite-Sun evidence. Platform shares orbit sampling, single-phase rotation, conversion, string grouping and structural masks. [Articulated replay](../../crates/orbital_mission_analysis_articulated/src/lib.rs) couples sampled drives to storage | Mission analysis retains scalar replay, detailed electrical evidence, structural masks and screening. Attitude owns articulation. OTP selects environments and ratings |
| [Thermal network](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/thermal_network) | [mission_analysis_thermal](../../crates/orbital_mission_analysis_thermal/src/lib.rs) | Ordinary compact and detailed multi-node batches with held heat, including independent battery loads. Platform [screening](../rust.md#screened-replay), surface heat and storage coupling extracted separately | Mission Analysis retains [scalar steps](../../packages/orbital_mission_analysis/docs/mission_planning/thermal_network.md#batch-replay) for initial samples, short or budget-limited work, analytic ties, surface callbacks, solar cell feedback, strings, drives and fallback evidence. OTP owns pairing and reports |
| [Coupled resources](../../examples/resource_replay_consumer/README.md) | [electrothermal](../../crates/orbital_mission_analysis_electrothermal/src/lib.rs) | [Ordinary paired batches](../rust.md#combined-resource-replay) supply heater draw to a store or converter pack and signed cell heat to a node under declared generation. | Mission Analysis keeps geometry and string callbacks scalar for admission order. The timeline retains separate recorder preparation and OTP owns checkpoint publication. |
| [Reaction wheels](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/reaction_wheels.ex) | [attitude_wheel_plant](../../crates/orbital_attitude_wheel_plant/src/lib.rs) | Simulation and [prescribed stationary replay](../../crates/orbital_mission_analysis_hold/src/wheel.rs) | Elixir resource policy and scalar replay |
| [Resource runner](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/resource/runner.ex) | — | — | Elixir grid and model execution. Retain callback orchestration |

## Attitude and pointing

| Component | Cargo library | Ground reuse | Remaining calculation or retained responsibility |
| --- | --- | --- | --- |
| [Attitude simulation](../../crates/orbital_attitude_simulation/src/measured.rs) | Host plant and replaceable measured controller | Ground keeps the three built-in modes | [Measured example](../../examples/attitude_simulation_consumer/src/measured.rs) runs offline only. OTP owns ground batches and recovery. |
| [Motion](../../packages/orbital_attitude/lib/orbital/attitude/motion.ex) | [attitude_slew](../../crates/orbital_attitude_slew/src/lib.rs) | Fixed-axis phases and standalone array sizing with supplied rows | Elixir ground endpoint preparation, waits and saved motion |
| [Wheel allocation and agility](../../packages/orbital_attitude/lib/orbital/attitude/motion) | [attitude_agility](../../crates/orbital_attitude_agility/src/lib.rs) | Prepared directional limits | Elixir array preparation and dependent phases |
| [Stored momentum and disturbance](../../packages/orbital_attitude/lib/orbital/attitude/motion/envelope.ex) | [attitude_envelope](../../crates/orbital_attitude_envelope/src/lib.rs) | Fixed-axis feasibility | Elixir rotations, momentum updates and boundary checks |
| [Keep-out](../../packages/orbital_attitude/lib/orbital/attitude/motion/keep_out) | [attitude_slew](../../crates/orbital_attitude_slew/src/lib.rs) | Static clearance and bounded detours | Elixir moving providers and vetoes |
| [Pointing laws](../../packages/orbital_attitude/lib/orbital/attitude/law.ex) and [profiles](../../packages/orbital_attitude/lib/orbital/attitude/profile.ex) | — | — | Elixir profile evaluation and embedded pointing math |
| [Articulation](../../packages/orbital_attitude/lib/orbital/attitude/articulation.ex) | [attitude_articulation](../../crates/orbital_attitude_articulation/src/lib.rs) | Extracted joint motion and stationary bounds for optional [articulated replay](../rust.md#articulated-replay) | Elixir command preparation, scalar joint motion and rewind alternatives |
| [Path](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/path) and [attitude evaluator](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/attitude/evaluator.ex) | [Stationary limb](../../crates/orbital_mission_analysis_hold/src/limb.rs) | Optional path check | Elixir path evaluation and evidence |

## Propagation and environment

The [dated replay](../../examples/propagation_replay_consumer/README.md)
checks these ports together with terrestrial velocity, sampled and refined
station access, solar generation, battery reserve and recorder service.
This is combined verification. The ground study and Mission Analysis
resource runner remain separate callers.

| Component | Cargo library | Ground reuse | Remaining calculation or retained responsibility |
| --- | --- | --- | --- |
| [Foundation](../../packages/orbital_foundation/lib/orbital/foundation/) | [foundation_rotation](../../crates/orbital_foundation_rotation/src/lib.rs), [foundation_estimate_tag](../../crates/orbital_foundation_estimate_tag/src/lib.rs) | Shared rotations and tags | Elixir public epochs, historical time, geodesy and state conversion |
| [Numerical presets and integrators](../../packages/orbital_astro/lib/orbital/astro/propagators/numerical/) | [Adaptive arcs](../../examples/numerical_consumer/README.md) and [j2](../../crates/orbital_j2/src/lib.rs) | Numerical.propagate and propagate_at with [ordered environmental forces](../rust.md#prepared-environmental-arcs), DOP853 contacts and retained queries | Elixir reference, RK4, fleet, callbacks, maneuvers, variational equations and discontinuities |
| [Variational equations](../../packages/orbital_astro/lib/orbital/astro/propagators/numerical/variational.ex) and [burn dynamics](../../packages/orbital_astro/lib/orbital/astro/propagators/burn_dynamics.ex) | — | — | Elixir variational propagation and burn dynamics |
| [Forces](../../packages/orbital_astro/lib/orbital/astro/force_models/) | [astro_gravity](../../crates/orbital_astro_gravity/src/lib.rs), [surface forces](../../crates/orbital_astro_surface_forces/src/lib.rs) | Static gravity, exponential drag evidence and ordered gravity, drag, third-body and pressure arcs | Elixir variational dispatch, multiple occultors and time-dependent fields |
| [Atmosphere](../../packages/orbital_astro/lib/orbital/astro/environment/nrlmsise00.ex) | [drag](../../crates/orbital_astro_surface_forces/src/drag.rs) | Single-scale spherical density in evidence and arcs | Elixir spatial drivers, weather and embedded MSIS kernel |
| [Prepared body positions and differential gravity](../rust.md#prepared-body-ephemerides) | [astro_ephemeris](../../crates/orbital_astro_ephemeris/src/lib.rs) | Ordered geometric batches and shared TDB stage positions | Elixir parsing, fitting, time conversion and unsupported providers |
| [Ephemerides and shadow](../../packages/orbital_astro/lib/orbital/astro/environment/) | [trajectory](../../crates/orbital_trajectory/src/lib.rs) | Shared disk geometry | Elixir unprepared sources and multiple occultors |
| [Frames](../../packages/orbital_astro/lib/orbital/astro/frame_transform/) and [station motion](../../packages/orbital_astro/lib/orbital/astro/station_motion/) | [orientation](../../crates/orbital_orientation/src/lib.rs) | [Split study bounds and terrestrial state preparation](../../examples/earth_frame_consumer/README.md) | Elixir publication, exact CIP, TEME and station motion |
| [Trajectory](../../packages/orbital_astro/lib/orbital/astro/trajectory/) and [constellation design](../../packages/orbital_astro/lib/orbital/astro/constellation/) | [trajectory](../../crates/orbital_trajectory/src/lib.rs) | Typed sample access and phased arcs | Elixir interpolation variants and constellation design |
| [Orbit data](../../packages/orbital_orbit_data/lib/orbital/orbit_data/) and [SGP4 batches](../../packages/orbital_sgp4/lib/orbital/sgp4/batch.ex) | [sgp4_model](../../crates/orbital_sgp4_model/src/lib.rs) | Catalog propagation and [direct station searches](../../examples/access_windows_consumer/README.md) | Elixir OEM and covariance evaluation, mixed catalog binding |
| [Nx propagators](../../packages/orbital_propagators_nx/lib/orbital/propagators_nx/) | [j2](../../crates/orbital_j2/src/lib.rs) | Separate reference | Retain optional Nx backends and compare batch semantics |
| [Lifetime](../../packages/orbital_lifetime/lib/orbital/lifetime/) | — | — | Elixir lifetime quadrature and ensembles |

## Estimation, maneuvers and conjunctions

The [combined replay](../rust.md#navigation-to-maneuver-replay) connects
the existing minute navigator to targeting and ordered mass accounting.
The [ground witness](../../packages/orbital_dynamics/test/navigation_maneuver_test.exs)
uses public filter, solve and budget calls with a simulated freshness rule.
Only the witness binds the input history and estimate to plan and budget
digests. General ground designs still lack this admission policy.

| Component | Cargo library | Ground reuse | Remaining calculation or retained responsibility |
| --- | --- | --- | --- |
| [Estimation filters](../../packages/orbital_estimation/lib/orbital/estimation/filter/) | [estimation_navigation](../../crates/orbital_estimation_navigation/src/lib.rs) and [estimation_filter](../../crates/orbital_estimation_filter/src/lib.rs) | [Bounded minute replay](../../examples/navigation_replay_consumer/README.md) with independent ground checks and worker retry. Extended and unscented [measurement updates](../rust.md#ground-filter-updates). | Elixir callbacks, prediction, process noise, clones, sigma points and smoothing |
| [Station measurements](../../packages/orbital_estimation/lib/orbital/estimation/station/) and [GNSS](../../packages/orbital_estimation/lib/orbital/estimation/gnss.ex) | [estimation_measurement](../../crates/orbital_estimation_measurement/src/lib.rs) | [Prepared fit arc](../../examples/estimation_measurement_consumer/README.md), GNSS covariance and station light times, rates, angles and partials through both estimators | Elixir frame and station preparation, carrier and ionosphere models, integer station states, callbacks and reports |
| [Batch fit](../../packages/orbital_estimation/lib/orbital/estimation/linearization.ex) and [study](../../packages/orbital_estimation_study/lib/orbital/estimation_study.ex) | [estimation_fit](../../crates/orbital_estimation_fit/src/lib.rs) | [Batch iteration](../../examples/estimation_fit_consumer/README.md) with whitening, editing, design, QR, convergence and covariance through the shared binding | Elixir prepares models and variational samples, runs callbacks, wraps residuals and publishes statistics and evidence |
| [Propulsion](../../packages/orbital_propulsion/lib/orbital/propulsion.ex) and [Budget.evaluate](../../packages/orbital_maneuver_design/lib/orbital/maneuver_design/budget.ex) | [propulsion_system](../../crates/orbital_propulsion_system/src/lib.rs) and [maneuver_design_budget](../../crates/orbital_maneuver_design_budget/src/lib.rs) | Named points, reserve masses, usable pool, ullage and [ordered burn replay](../rust.md#maneuver-budget-replay) | OTP binds modes and provenance, admits policy and independently checks plans and reports. |
| [Maneuver design](../../packages/orbital_maneuver_design/lib/orbital/maneuver_design.ex) | [maneuver_design_targeting](../../crates/orbital_maneuver_design_targeting/src/lib.rs) | [Constrained correction and trial selection](../rust.md#maneuver-targeting) through solve/2 for impulses and finite burns | Elixir seeds, propagated goal evaluation, validation, plans and replay |
| [Station keeping](../../packages/orbital_maneuver_design/lib/orbital/station_keeping/) | — | — | Elixir forecasts and maneuver selection |
| [Deployment](../../packages/orbital_deployment/lib/orbital/deployment/) | — | — | Elixir release geometry and assignment |
| [Conjunction geometry](../../packages/orbital_conjunction/lib/orbital/conjunction/) | — | — | Elixir encounter and probability calculations |
| [Screening](../../packages/orbital_conjunction/lib/orbital/conjunction/screening/) and [avoidance](../../packages/orbital_conjunction/lib/orbital/conjunction/avoidance/) | — | — | Elixir screening and avoidance, embedded collision probability |

## Events, coverage and payload physics

| Component | Cargo library | Ground reuse | Remaining calculation or retained responsibility |
| --- | --- | --- | --- |
| [Event search](../../packages/orbital_events/lib/orbital/events/event_search.ex) and [detectors](../../packages/orbital_events/lib/orbital/events/event_detectors/) | [events_access](../../crates/orbital_events_access/src/lib.rs) | Sampled and ephemeris fixed-site searches | Elixir dense sources and other detectors, embedded crosslink |
| [Site index](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/discovery/site_index.ex), [screens](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/pair_screen.ex) and [window refinement](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/window_refinement.ex) | — | — | Elixir screens and refinement |
| [Coverage grid](../../packages/orbital_coverage/lib/orbital/coverage/grid.ex) and [source](../../packages/orbital_coverage/lib/orbital/coverage/source.ex) | — | — | Elixir grid assembly and embedded coverage scans |
| [Imager](../../packages/orbital_imager/lib/orbital/imager/) | — | — | Elixir discovery and footprint geometry |
| [Reflector](../../packages/orbital_reflector/lib/orbital/reflector/models/illumination/) and [beam paths](../../packages/orbital_reflector/lib/orbital/reflector/path/) | [Reflector illumination](../../crates/orbital_reflector_illumination/src/lib.rs) | Optional indexed points, search, screening and sizing | Elixir beam paths, discovery policy and independent scalar checks |
| [Radio and optical links](../../packages/orbital_link/lib/orbital/link/) | [link_pass](../../crates/orbital_link_pass/src/lib.rs) | Ground RF still in Elixir | Elixir geometry, radio and atmosphere, embedded optical scan |
| [Pass solver](../../packages/orbital_link/lib/orbital/link/pass_capacity/solver.ex) and [transceiver](../../packages/orbital_transceiver/lib/orbital/transceiver/budget.ex) | [link_pass](../../crates/orbital_link_pass/src/lib.rs) | Fixed-clock integration | Elixir midpoint callbacks and transceiver calculations |
| [Radiation](../../packages/orbital_radiation/lib/orbital/radiation/) | — | — | Elixir integration and embedded field and dose kernels |

## Contact allocation and scheduling

The [combined calendar](../rust.md#contested-calendar-replay) checks
three competing spacecraft, grant shortening, protected work, repair
and explicit replay after loss. This integrates five Elixir ports and
one native extraction. The booking ledger lasts one delivery call.

| Component | Cargo library | Ground reuse | Remaining calculation or retained responsibility |
| --- | --- | --- | --- |
| [Capacity packing](../../packages/orbital_contacts/lib/orbital/contacts/contact_planning/contact_allocation/capacity_packing.ex) | [contacts_capacity](../../crates/orbital_contacts_capacity/src/lib.rs) | Reduced station packing | Retain policy, approvals and report assembly in OTP |
| [Contention](../../packages/orbital_contacts/lib/orbital/contacts/contact_planning/contact_contention.ex) and [station calendars](../../packages/orbital_contacts/lib/orbital/contacts/ground_network/station_calendar/) | [contacts_contention](../../crates/orbital_contacts_contention/src/lib.rs) | Grouping and resolution | Retain calendars and publication in OTP. Review identifier collisions |
| [Network](../../packages/orbital_contacts/lib/orbital/contacts/network.ex) and [existing NIF](../../packages/orbital_contacts/native/network/src/) | [contacts_network](../../crates/orbital_contacts_network/src/lib.rs) | [Staged assignment, routing and booked delivery](../../examples/contact_network_consumer/README.md) | Native extraction. Keep optical resolution, flow ordering, totals and relay policy in OTP |
| [Shared demand](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/scheduling/shared_demand.ex) | [mission_analysis_scheduling](../../crates/orbital_mission_analysis_scheduling/src/lib.rs) | [Joint, asset and streamed routes](../rust.md#shared-site-demand) with capture budgets and committed debits | OTP admission, waves, reassignment, evaluation and summaries. Independent scalar replay stays in tests |
| [Verified route](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/scheduling/verified_route.ex) and [fleet](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/scheduling/verified_fleet.ex) | — | — | Elixir bounded frontier and fleet planning |
| [Relay](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/scheduling/relay.ex) and [intervals](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/scheduling/intervals.ex) | — | — | Elixir interval and relay selection |
| [Inventory](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/scheduling/inventory.ex) and [contact ledger](../../packages/orbital_mission_analysis/lib/orbital/mission_analysis/scheduling/contact_ledger.ex) | — | — | Elixir deadline and frame inventory accounting |

## Campaign optimization and replanning

| Component | Cargo library | Ground reuse | Remaining calculation or retained responsibility |
| --- | --- | --- | --- |
| [Local search](../../packages/orbital_optimization/lib/orbital/optimization/local_search.ex) and [comparison](../../packages/orbital_optimization/lib/orbital/optimization/comparison.ex) | [optimization_ranking](../../crates/orbital_optimization_ranking/src/lib.rs) | Score reduction and ordering | Elixir exceptional arithmetic and comparisons |
| [Search generators](../../packages/orbital_optimization/lib/orbital/optimization/search/) | [optimization_search](../../crates/orbital_optimization_search/src/lib.rs) | [Bounded neighborhoods and burn grids](../../examples/search_generation_consumer/README.md) | Scalar audit, exceptional inputs, stochastic generation and scenario assembly in Elixir |
| [Candidate refresh](../../packages/orbital_campaign/lib/orbital/campaign/candidate_refresh/) | — | — | Elixir numeric candidate filters |
| [Feasibility](../../packages/orbital_campaign/lib/orbital/campaign/planner/hard_feasibility.ex) | [campaign_feasibility](../../crates/orbital_campaign_feasibility/src/lib.rs) | Charge and delivery thresholds | Retain evidence validation and exceptional arithmetic |
| [Strategic scores](../../packages/orbital_campaign/lib/orbital/campaign/planner/strategic_score_terms.ex) | [campaign_strategy](../../crates/orbital_campaign_strategy/src/lib.rs) | Activity metrics, weighted terms and expected scores | OTP classifies evidence, handles exceptional numbers and ranks branches |
| [Collection latency](../../packages/orbital_campaign_evidence/lib/orbital/campaign_evidence/collection_latency_downlinks.ex) | — | — | Elixir observation-to-contact matching |
| [Repair scores](../../packages/orbital_replanning/lib/orbital/replanning/repair_score_terms.ex) | [replanning_repair](../../crates/orbital_replanning_repair/src/lib.rs) | Ordered objectives for completed repairs | OTP interprets evidence, resolves weights and assembles artifacts |
| [Replacement selection](../../packages/orbital_replanning/lib/orbital/replanning/repair_replacement_selection.ex) | [replanning_repair](../../crates/orbital_replanning_repair/src/replacement.rs) | Penalties, link shortfall and deterministic ordering for one decision | OTP filters, projects evidence, accepts replacements and publishes |
| [Feedback weights](../../packages/orbital_replanning_evidence/lib/orbital/replanning_evidence/realized_feedback_weights.ex) | — | — | Elixir feedback weighting |
| [Activity lifecycle](../../packages/orbital_activity/lib/orbital/activity/timeline/) and [timeline transitions](../../packages/orbital_timeline/lib/orbital/timeline/transitions/) | — | OTP policy | Retain lifecycle, locks, approvals and revision publication |
