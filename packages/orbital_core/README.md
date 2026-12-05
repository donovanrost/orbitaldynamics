# OrbitalCore

The orbital mechanics and mission analysis base of the Orbital Dynamics
libraries: the modules below operations planning, with no dependency on the
other packages.

| Layer | What it holds |
|---|---|
| foundation | Math, time, frames, state vectors, identifiers and generic artifact validation |
| dynamics | Environment models, force models, propagators, scenarios, orbit data and model validation records |
| analysis | The event search engine, detectors and event catalog, spherical geometry, search and optimization |
| mission_analysis | The `OrbitalDynamics.MissionAnalysis` engine: opportunities, attitude, paths, resources, scheduling and plan revision |

Modules keep the `OrbitalDynamics.*` namespace. The application starts
`OrbitalDynamics.ScenarioSupervisor`, the task supervisor scenario and study
runs use. `orbital_planning` builds on this package and `orbital_dynamics`
builds on both; the workbench app depends on this package alone.

## Configurable reference missions

The opt-in [100-spacecraft scaling study](docs/mission_planning/constellation_scaling.md) records current planning time, memory limits and CPU hotspots, with a reproducible bounded benchmark. [Compact opportunity retention](docs/mission_planning/opportunity_retention.md) releases dense diagnostics after audits while preserving planning outcomes. [Memory attribution](docs/mission_planning/planning_memory_attribution.md) identifies the remaining path-cache and report costs. [Path-cache lifetime](docs/mission_planning/path_cache_lifetime.md) describes releasing entries after final asset checks. [Native results](docs/mission_planning/native_results.md) separates path/resource computation from report projection. [Domain admission](docs/mission_planning/domain_admission.md) keeps diagnostic validation at output boundaries.

An opt-in, mission-independent analysis runner now supports flat-mirror
illumination and optical imaging reference cases with explicit payload assumptions.
Run either case and inspect its sampled checks, opportunities, and schedule:

```sh
mix orbital_dynamics.mission.run --manifest studies/reference_illumination.json --output tmp/illumination.json
mix orbital_dynamics.mission.run --manifest studies/reference_imaging.json --output tmp/imaging.json
mix test test/orbital_dynamics/mission_analysis
```

These are unvalidated analytic estimates and analysis-only schedules. See
[reference missions](docs/mission_planning/reference_missions.md) for assumptions,
extension interfaces, units, and operational limits.

A [trade-study runner](docs/mission_planning/trade_studies.md) compares a configurable
parameter grid and includes a pinned, offline Orekit baseline check:

```sh
mix orbital_dynamics.mission.check_baseline --output tmp/baseline_check.json
mix orbital_dynamics.mission.sweep --study studies/illumination_trade.json --output-dir tmp/illumination_trade
```

Sampling and integration can also be compared independently with
[refined service-window evidence](docs/mission_planning/resolution_studies.md):

```sh
mix orbital_dynamics.mission.resolution --study studies/illumination_resolution.json --output-dir tmp/illumination_resolution
```

An opt-in [attitude-planning example](docs/mission_planning/attitude_planning.md)
adds declared initial orientation, full pointing profiles, and acquisition/slew
checks to scheduling:

```sh
mix orbital_dynamics.mission.attitude --study studies/illumination_attitude.json --output-dir tmp/illumination_attitude
```

Optional [path checks](docs/mission_planning/path_constraints.md) add declared
Sun/limb/pointing constraints, reflected-beam exclusions and explicit payload modes:

```sh
mix orbital_dynamics.mission.attitude --study studies/illumination_path.json --output-dir tmp/illumination_path
```

An optional [full planning horizon](docs/mission_planning/planning_horizon.md)
reserves terminal braking/acquisition time and checks terminal holds and idle
assets, with explicit terminal attitudes, payload modes and coverage status.

Optional [dynamic resource checks](docs/mission_planning/resource_feasibility.md)
replay each full candidate timeline, including successors and terminal holds.
The first model tracks ideal battery energy with declared charging, mode/phase
loads, efficiencies, capacity and reserve.

Optional [solar generation](docs/mission_planning/solar_generation.md) uses full
panel pointing and sampled shadow geometry, with explicit hardware assumptions,
observed eclipse brackets and energy comparisons across integration cadences.

[Conservative opportunities](docs/mission_planning/conservative_opportunities.md)
connect mission constraint windows to the attitude/battery scheduler, with
explicit numerical bounds, timing margins and limiting-constraint evidence.
Run `MIX_ENV=test mix orbital_dynamics.mission.attitude --study studies/illumination_opportunities.json --output-dir tmp/illumination_opportunities`.

A [shared orbital-event search](docs/mission_planning/orbital_events.md) provides
a bounded standard catalog with explicit state sources, root brackets, finite-Sun
occultations, geometry windows and discovery limits. Run the synthetic catalog
with `MIX_ENV=test mix orbital_dynamics.events.demo --output-dir tmp/events`.

[Independent event checks](docs/mission_planning/event_verification.md) compare
production access/eclipse searches and finite-Sun solar power against frozen
Orekit references. They are part of the validation evidence in
`orbital_dynamics`: from `packages/orbital_dynamics`, run
`MIX_ENV=test mix orbital_dynamics.events.verify --output-dir tmp/event_verification`,
or add `--group finite-sun` for the fast geometry/power comparison.

A [frozen numerical baseline](docs/mission_planning/verification_baseline.md)
compares orbit, attitude and beam calculations against independent library
results and keeps end-to-end regression evidence separate:

```sh
mix orbital_dynamics.mission.verify --output-dir tmp/verification_baseline
```

## Verification

```sh
mix test.fast
mix test
mix orbital_dynamics.layers
```

`mix precommit` compiles with warnings as errors, formats, checks the layering
in `layers.exs` and runs `mix test.fast`. Each layer may depend only on itself
and the layers below it, and the top-level namespaces inside a layer may not
depend on each other in a cycle.
