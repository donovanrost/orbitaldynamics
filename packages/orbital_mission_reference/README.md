# orbital_mission_reference

The reference application over `orbital_mission_analysis`: `ReferenceMission` manifests and
decoders, the [trajectory provider](../orbital_astro/docs/numerical_propagation.md#trajectory-providers) sampler and refined screening, plan revision, operations scenarios, the Orekit
verification baselines, the `orbital.mission.*` mix tasks and all study manifests in
`priv/studies/` (plus `priv/validation/`). **It is not the official mission format** and may change
freely. Namespace: `Orbital.MissionReference`.

Library code reads data with `Application.app_dir/2`; the commands below run from
`packages/orbital_mission_reference`.

Main modules: `Orbital.MissionReference.ReferenceMission` (manifests and decoders), `AnchorSampler`,
`PlanRevision`, `ReferenceResolution`, `VerificationBaseline`, and the `orbital.mission.*` tasks
in `lib/mix/tasks/`. Extension points: it registers none; add a study by dropping a manifest in
`priv/studies/` and a decoder under `Orbital.MissionReference`. Uses `orbital_mission_analysis` with `orbital_imager`, `orbital_reflector` and `orbital_transceiver` (the allowed set is in `packages.exs`).

```sh
tools/gate orbital_mission_reference
cd packages/orbital_mission_reference && mix test
```

## Configurable reference missions

`ImagingStudy` builds a [daylight fleet example](../orbital_mission_analysis/docs/mission_planning/imaging.md)
with a catalog camera, a battery, a recorder and scheduled RF playback with delivery deadlines.

`TransceiverStudy` builds a [two-way terminal service example](../orbital_mission_analysis/docs/mission_planning/transceiver.md)
with separate receive and transmit bookings, a preloaded recorder and allocated playback.
`ContactStudy` adds [shared GEO and LEO gateways](../orbital_mission_analysis/docs/mission_planning/transceiver.md#inspecting-and-verifying-a-shared-gateway) with independent link and trajectory checks.

The [fleet-day designs](../orbital_mission_analysis/docs/mission_planning/fleet_day_designs.md) provide two 6,000-member constellations and reproducible nested subsets.

The opt-in [100-spacecraft scaling study](../orbital_mission_analysis/docs/mission_planning/constellation_scaling.md) records current planning time, memory limits and CPU hotspots, with a reproducible bounded benchmark. [Compact opportunity retention](../orbital_mission_analysis/docs/mission_planning/opportunity_retention.md) releases dense diagnostics after audits while preserving planning outcomes. [Memory attribution](../orbital_mission_analysis/docs/mission_planning/planning_memory_attribution.md) identifies the remaining path-cache and report costs. [Path-cache lifetime](../orbital_mission_analysis/docs/mission_planning/path_cache_lifetime.md) describes releasing entries after final asset checks. [Native results](../orbital_mission_analysis/docs/mission_planning/native_results.md) separates path/resource computation from report projection. [Domain admission](../orbital_mission_analysis/docs/mission_planning/domain_admission.md) keeps diagnostic validation at output boundaries.

An opt-in, mission-independent analysis runner now supports flat-mirror
illumination and optical imaging reference cases with explicit payload assumptions.
Run either case and inspect its sampled checks, opportunities, and schedule:

```sh
mix orbital.mission.run --manifest priv/studies/reference_illumination.json --output tmp/illumination.json
mix orbital.mission.run --manifest priv/studies/reference_imaging.json --output tmp/imaging.json
mix test test/orbital/mission_reference
```

These are unvalidated analytic estimates and analysis-only schedules. See
[reference missions](../orbital_mission_analysis/docs/mission_planning/reference_missions.md) for assumptions,
extension interfaces, units, and operational limits.

A [trade-study runner](../orbital_mission_analysis/docs/mission_planning/trade_studies.md) compares a configurable
parameter grid and includes a pinned, offline Orekit baseline check:

```sh
mix orbital.mission.check_baseline --output tmp/baseline_check.json
mix orbital.mission.sweep --study priv/studies/illumination_trade.json --output-dir tmp/illumination_trade
```

Sampling and integration can also be compared independently with
[refined service-window evidence](../orbital_mission_analysis/docs/mission_planning/resolution_studies.md):

```sh
mix orbital.mission.resolution --study priv/studies/illumination_resolution.json --output-dir tmp/illumination_resolution
```

An opt-in [attitude-planning example](../orbital_mission_analysis/docs/mission_planning/attitude_planning.md)
adds declared initial orientation, full pointing profiles, and acquisition/slew
checks to scheduling:

```sh
mix orbital.mission.attitude --study priv/studies/illumination_attitude.json --output-dir tmp/illumination_attitude
```

Optional [path checks](../orbital_mission_analysis/docs/mission_planning/path_constraints.md) add declared
Sun/limb/pointing constraints, reflected-beam exclusions and explicit payload modes:

```sh
mix orbital.mission.attitude --study priv/studies/illumination_path.json --output-dir tmp/illumination_path
```

An optional [full planning horizon](../orbital_mission_analysis/docs/mission_planning/planning_horizon.md)
reserves terminal braking/acquisition time and checks terminal holds and idle
assets, with explicit terminal attitudes, payload modes and coverage status.

Optional [dynamic resource checks](../orbital_mission_analysis/docs/mission_planning/resource_feasibility.md)
replay each full candidate timeline, including successors and terminal holds.
The first model tracks ideal battery energy with declared charging, mode/phase
loads, efficiencies, capacity and reserve.

Optional [solar generation](../orbital_mission_analysis/docs/mission_planning/solar_generation.md) uses full
panel pointing and sampled shadow geometry, with explicit hardware assumptions,
observed eclipse brackets and energy comparisons across integration cadences.

[Conservative opportunities](../orbital_mission_analysis/docs/mission_planning/conservative_opportunities.md)
connect mission constraint windows to the attitude/battery scheduler, with
explicit numerical bounds, timing margins and limiting-constraint evidence.
Run `MIX_ENV=test mix orbital.mission.attitude --study priv/studies/illumination_opportunities.json --output-dir tmp/illumination_opportunities`.

A [shared orbital-event search](../orbital_mission_analysis/docs/mission_planning/orbital_events.md) provides
a bounded standard catalog with explicit state sources, root brackets, finite-Sun
occultations, geometry windows and discovery limits. Run the synthetic catalog
with `MIX_ENV=test mix orbital.events.demo --output-dir tmp/events`.

[Independent event checks](../orbital_mission_analysis/docs/mission_planning/event_verification.md) compare
production access/eclipse searches and finite-Sun solar power against frozen
Orekit references. They are part of the validation evidence in
`orbital_evidence`: from `packages/orbital_dynamics`, run
`MIX_ENV=test mix orbital.events.verify --output-dir tmp/event_verification` (the task lives in `orbital_evidence`),
or add `--group finite-sun` for the fast geometry/power comparison.

A [frozen numerical baseline](../orbital_mission_analysis/docs/mission_planning/verification_baseline.md)
compares orbit, attitude and beam calculations against independent library
results and keeps end-to-end regression evidence separate:

```sh
mix orbital.mission.verify --output-dir tmp/verification_baseline
```

## Catalog-assembled hardware

An attitude study may supply a `spacecraft_designs` object mapping asset ids to designs and a matching `operating_conditions` object.
Pass the verified catalog with `catalog_snapshot:` on the reference planner call. Each
design supplies its emitted payload entries and its asset's resource model list. Omit
those authored entries and the asset’s dry mass, which comes from the design mass budget. Keep the study integration settings and mission scheduling budgets. The report records the source inputs and per-asset
compilation evidence.

For revision, call `PlanRevision.Reference.create!(mission, study, catalog_snapshot: catalog)`.
For the operations loop, pass the same option after the artifact callback in
`Operations.Scenario.run!(mission, study, script, emit, catalog_snapshot: catalog)`.
The operations task uses the built-in catalog for a design study. Use the API
for a team catalog. A baseline stores the effective mission and study, the
selected hardware sources and the compilation evidence. Execution updates
replace only the ledger-backed initial energy, recorder fill, temperature and
wheel momentum. Revisions, execution prefixes and retries reuse the sealed
selection offline. Start a new baseline to adopt new hardware or conditions.
 See [spacecraft designs](../orbital_components/README.md#spacecraft-designs)
for the example and provenance format.

### Onboard data storage

Run `mix orbital.mission.attitude --study priv/studies/illumination_recorder.json --output-dir tmp/recorder` for an example of acquisition followed by downlink. The recorder uses bits of usable storage and sustained read and write rates in bit/s. Each mode supplies its post-compression `data_rate_bit_s`. Optional phase generation adds to that rate. A mode enables playback by declaring a positive `downlink_rate_cap_bit_s`.

A positive `delivery_rate_bit_s` reserves the read port for required playback.
The FIFO budget represents it as a declared-rate contact named `delivery:<activity id>`
during service. Allocations must use distinct identifiers. Pre-empted offers
remain in the recorder trace and are excluded from FIFO service.

Add `--data-budget` to write `data_budget.json` and `data_budget.md` beside the plan. For saved plans, call `Orbital.MissionReference.Resource.DataBudget.build(study, report, policy)`. Full recorder histories at all requested resolutions establish coverage. Missing samples or disagreement yields an indeterminate budget for the affected spacecraft.

A recorder can consume integrated link evidence through `data_storage_operations.<asset>.allocated_passes`. This object contains `epoch_origin` (J2000), `time_scale` matching the horizon, a nonempty `source` for the epoch declaration, and `contacts` holding the effectively allocated contact rows with their bound pass artifacts. Each asset selects one contact input form. A zero-yield allocated pass appears in the contact summary.


For a designed recorder, use `initial_state.initial_bit` for the starting volume and `loads.allocated_passes` or `loads.downlink_contacts` for playback. The study retains the original sourced allocation and checks its asset and horizon time scale. For authored recorders, `data_storage_operations` maps an asset to its initial volume and allocated contact intervals. Each half-open interval supplies a contact ID, start and end in seconds since J2000 on the horizon’s time scale (UTC in the example), information rate after channel coding, protocol efficiency, and source. A segmented pass can repeat its ID. The model accepts up to 512 non-overlapping intervals per recorder. The single-recorder component design in `orbital_components/priv/examples/recorder_spacecraft_design.json` supplies the same hardware ratings as the study. Initial volume and contact allocation can change between runs of that design.

The planner rejects candidates that exceed capacity, consume reserved headroom or exceed write bandwidth. Sample metrics separate overflow from write-rate losses. During an enabled contact the recorder limits playback to the available bits, transmitter cap and read bandwidth. Summing `downlinked_bit` from sample metrics for one cadence yields the delivered volume by contact ID. The state fields accumulate over the current planning horizon.

## Catalog power in a planning study

A designed asset with electrical-load bindings supplies a sourced
`loads.mode_equipment_states` assignment for each declared path mode.
Within each mode, map each bound instance to terms containing `state`,
`units` and `fraction`. The sum of unit counts times occupation fractions
must equal the installed count to within one part in a billion. Assign off
and standby explicitly. The expansion installs the summed input watts in
the mode and rejects an authored wattage at the same path. The design
provenance lists each contribution and unbound instance. In the
[rated example](../orbital_components/priv/examples/rated_spacecraft_conditions.json),
standby draws 5 W, maneuver 14 W and reflecting 30 W before phase increments.
The example studies the array at 310 K and two years of age. A 1% annual
ultraviolet loss and a 0.90 radiation remaining factor reduce its effective
area from 0.500973 m² at operating temperature to 0.441903 m².
