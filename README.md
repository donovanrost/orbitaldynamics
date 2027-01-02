# Orbital Dynamics

OrbitalDynamics combines mission analysis, spacecraft simulation and campaign
planning. The repository contains a Rust workspace in [crates/](crates/README.md),
Elixir libraries in [packages/](packages/) and a Phoenix workbench in [apps/](apps/).
The [ground distribution](packages/orbital_dynamics/README.md) exposes versioned
planning artifacts and reproducible studies.

## Product direction

Rust is the engineering platform. Elixir/OTP is the distributed execution
platform. Phoenix presents plans and evidence. Much of the engineering code
still runs in Elixir. [GitHub Issues](https://github.com/donovanrost/orbitaldynamics/issues)
is the source of truth for the roadmap. Start with the
[Ortzi tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Ortzi+%E2%80%94+Product+development+and+scientific+foundations%22)
and [development guide](docs/architecture/README.md#working-on-ortzi). Ortzi
is the working name for the ecosystem. Development is active on new Rust
foundations and a standalone host orbit SDK. Ground migration remains
paused pending a separate decision on the
[engineering migration tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Rust+engineering+migration+with+distributed+Elixir%2FOTP+execution%22).
The [architecture guide](docs/feature_set/recommended_roadmap.md) describes how
to move calculations behind stable ground APIs. The
[component inventory](docs/feature_set/engineering_inventory.md) distinguishes
these ports from extracting Rust code already in native bindings.
See [standalone use](docs/rust.md#use-from-another-cargo-project) for current
Cargo examples and the [research decision](docs/feature_set/shared_rust_and_flight.md)
for the limits on flight claims.

## Reusable Rust

Use one root Cargo workspace and lock. Put the primary package
in `crates/<family>/` and real companions in
`crates/<family>/<family>-<component>/`. Match each package name to its
directory. Use the short family name for the primary and descriptive English
components for companions. Omit `orbital_` on new or reorganized libraries.
Keep unmoved flat packages under their existing names. See the
[library guide](crates/README.md).
Keep Rustler adapters in `packages/<owner>/native/` for Mix to build on demand.
Record class, Mix owner, Rust minimum and directory in [crates/members](crates/members).
Portable libraries and the dev harness library require unconditional `no_std`
and Thumb checks. Host libraries may use std. Only host libraries can take
host dependencies within the workspace. Keep harnesses out of library APIs.
Register dependency kinds and external inputs in TestPlan.
Use reviewed acyclic member paths within the package layers. External dependencies
are excluded. Rust 1.91 or later and a host linker suffice for the root workspace.
See the [inventory, admission rules and external example](docs/rust.md).

```sh
cargo build --locked --offline
cargo test --locked --offline
tools/check_rust_consumers
cargo fmt --check
cargo clippy --all-targets --locked --offline -- -D warnings
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps --locked --offline
```

## Quick start

Toolchain: the versions pinned in [`.tool-versions`](.tool-versions) (Erlang and Elixir), plus Rust 1.86 or later for Earth orientation, SGP4 and the conjunction kernel. Estimation batch fits and filter updates, Astro numerical propagation, drag evidence, prepared ephemeris batches, maneuver targeting and budget replay, recorder traces, deterministic search, candidate ranking, attitude propagation and the optional gravity, coverage and illumination kernels require Rust 1.91 or later. With
[mise](https://mise.jdx.dev/), run `mise install`, and prefix commands with `mise exec --` if your
shell has another Erlang on its PATH. Checkpoint build pins include the runtime version. Check
`elixir --version` first.

Each package is its own Mix project. Fetch dependencies where you work (`mix deps.get` in the
package), then use the dev loop from the repository root:

```sh
tools/test                    # tests of the packages your changes affect (versus main), plus dependents
tools/test --dry-run          # show the selection and why; run nothing
tools/test orbital_studies    # a named package (plus dependents) instead of the diff
tools/gate --affected         # compile (warnings are errors), format, test-compile and layer checks
tools/gate orbital_studies    # the same for one package and its dependents
```

`tools/test` runs `mix test` in each selected package, two at a time by default. It also runs locked Cargo tests for workspace Rust changes. Do not run the whole
workspace by hand; let the tools pick. Details: `mix help orbital.test` and `mix help orbital.gate`
(in `tools/orbital_workspace_tools`).

CI ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) runs the same two tools against the
base branch on pull requests and pushes to `main` (`tools/gate --affected`, then `tools/test`), and
nightly or on demand runs every package with `:integration` tests included
(`tools/test --all -- --include integration`). See [CONTRIBUTING.md](CONTRIBUTING.md) for the full
loop; coding agents read [AGENTS.md](AGENTS.md).

## Package map

A package `orbital_x` owns the namespace `Orbital.X`. Allowed dependencies are declared in
[`packages.exs`](packages.exs) and checked by `mix orbital.packages`. Layers run from the kernel up;
a package depends only on lower layers or on lower packages of its own layer.

**Kernel (no domain terms)**

| Package | Purpose |
|---|---|
| [`orbital_artifact`](packages/orbital_artifact/README.md) | Artifact kernel: declare an artifact once (`Spec`), derive its validator and JSON Schema; canonical encoding, identifiers, schema export, catalogue resolver. |
| [`orbital_assurance`](packages/orbital_assurance/README.md) | Model-validation vocabulary: validation levels, tolerance policy, validation-record registry, report builders. |
| [`orbital_lineage`](packages/orbital_lineage/README.md) | Generic lineage engine: collect, summarise and project upstream report families into risks, branches and review rows. |

**Astrodynamics**

| Package | Purpose |
|---|---|
| [`orbital_foundation`](packages/orbital_foundation/README.md) | Domain-neutral primitives: vectors, quaternions, epochs, frames, state vectors, orbit elements, units. |
| [`orbital_attitude`](packages/orbital_attitude/README.md) | Pointing laws, slew and wheel kinematics, rigid-body propagation, profiles and AEM exchange. |
| [`orbital_astro`](packages/orbital_astro/README.md) | Environment and frame providers, force models, propagator behaviours, scenarios and runner, access geometry. |
| [`orbital_estimation_study`](packages/orbital_estimation_study/README.md) | Run orbit determination from pinned measurement inputs and publish evidence. |
| [`orbital_estimation`](packages/orbital_estimation/README.md) | Batch orbit determination from onboard GNSS fixes, with covariance and residuals. |
| [`orbital_coverage`](packages/orbital_coverage/README.md) | Equal-area grid coverage, revisit gaps and response times for nadir sensors. |
| [`orbital_deployment`](packages/orbital_deployment/README.md) | Plan propulsive and differential-drag phasing into constellation slots and replay schedules numerically. |
| [`orbital_lifetime`](packages/orbital_lifetime/README.md) | Predict LEO decay and assess post-mission disposal under solar activity scenarios. |
| [`orbital_radiation`](packages/orbital_radiation/README.md) | Trapped particle spectra, fluence and radiation belt crossings. |
| [`orbital_conjunction`](packages/orbital_conjunction/README.md) | Collision probability, curved-encounter diagnostics, screening and avoidance trades. |
| [`orbital_events`](packages/orbital_events/README.md) | Event-detector contract, bounded scalar event search, timing tolerance. |
| [`orbital_ccsds`](packages/orbital_ccsds/README.md) | CCSDS orbit parameter, mean-elements, ephemeris, tracking, conjunction and attitude data messages in KVN and XML. |
| [`orbital_sgp4`](packages/orbital_sgp4/README.md) | Vallado SGP4/SDP4 for TLE and OMM with a [standalone Rust model](crates/orbital_sgp4_model/src/lib.rs) and a Mix-built adapter for packed catalogs. |
| [`orbital_orbit_data`](packages/orbital_orbit_data/README.md) | Orbit-data adapter boundary: TLE/OMM/OEM import, covariance rules, planning-state artifacts. |
| [`orbital_propulsion`](packages/orbital_propulsion/README.md) | Component-backed spacecraft propulsion, tank reserves and fixed thruster operating points. |
| [`orbital_maneuver_design`](packages/orbital_maneuver_design/README.md) | Differential correction of spacecraft maneuvers for orbit raising, phasing, drag makeup and plane changes. |
| [`orbital_optimization`](packages/orbital_optimization/README.md) | Pareto ranking, bounded local search with certificates, grid and Monte Carlo search. |
| [`orbital_propagators_nx`](packages/orbital_propagators_nx/README.md) | Nx/EXLA batched two-body and J2 propagators. |

**Mission analysis**

| Package | Purpose |
|---|---|
| [`orbital_data_storage`](packages/orbital_data_storage/README.md) | Bounded recorder arithmetic and replayable fleet data budgets with per-contact delivery and FIFO latency. |
| [`orbital_components`](packages/orbital_components/README.md) | Versioned spacecraft component facts, per-fact datasheet provenance and exact model parameter bindings. |
| [`orbital_mission_analysis`](packages/orbital_mission_analysis/README.md) | Mission-independent engine: runner, assets, requests, opportunity search, attitude/path/resource checks, scheduling. |
| [`orbital_imager`](packages/orbital_imager/README.md) | Frame camera geometry, daylight opportunities, imaging power and data loads. |
| [`orbital_transceiver`](packages/orbital_transceiver/README.md) | Ground-terminal receive and transmit service with steering, link margin and recorder playback. |
| [`orbital_reflector`](packages/orbital_reflector/README.md) | Specular-reflection payload plugin for the engine: illumination model and reflected-beam path check. |
| [`orbital_mission_reference`](packages/orbital_mission_reference/README.md) | Reference missions, manifests, studies and the `orbital.mission.*` tasks (not an official format). |
| [`orbital_mission_verification`](packages/orbital_mission_verification/README.md) | Independent N-version plan checker; depends on no engine module. |

**Operations**

| Package | Purpose |
|---|---|
| [`orbital_activity`](packages/orbital_activity/README.md) | Planned-activity model, lifecycle and the shared timeline vocabulary. |
| [`orbital_governance`](packages/orbital_governance/README.md) | Policy classification, authority contexts, maneuver review, policy-bundle export. |
| [`orbital_timeline`](packages/orbital_timeline/README.md) | Operational timeline: reports, diffs, transitions, planned-versus-realized reconciliation. |
| [`orbital_link`](packages/orbital_link/README.md) | RF downlinks and optical ground and crosslink budgets, adaptive rates and capacity. |
| [`orbital_resources`](packages/orbital_resources/README.md) | Spacecraft resources: summaries, projections, battery and recorder traces, subsystem model records. |
| [`orbital_contacts`](packages/orbital_contacts/README.md) | Ground network and contact planning: station calendar, contention, allocation, link capacity. |

**Studies and campaigns**

| Package | Purpose |
|---|---|
| [`orbital_studies`](packages/orbital_studies/README.md) | Study struct, manifest loader, runner, run records, checkpoints, result artifacts; `orbital.studies.run`. |
| [`orbital_campaign_evidence`](packages/orbital_campaign_evidence/README.md) | Shared campaign evidence stages and family declarations feeding the lineage engine. |
| [`orbital_review`](packages/orbital_review/README.md) | Operator review packages, scheduler handoff manifests, readiness reports. |
| [`orbital_cadence`](packages/orbital_cadence/README.md) | Read-only adapter for the Cadence scheduler over the handoff manifest. |
| [`orbital_campaign`](packages/orbital_campaign/README.md) | LEO constellation campaign planner, constraint evaluation, candidate refresh. |
| [`orbital_replanning_evidence`](packages/orbital_replanning_evidence/README.md) | Evidence code only replanning reads: repair and strategy source reports, feedback readers. |
| [`orbital_replanning`](packages/orbital_replanning/README.md) | V2 rolling repair and V3 strategy branches, comparison, request/report contracts. |

**Distribution**

| Package | Purpose |
|---|---|
| [`orbital_dynamics`](packages/orbital_dynamics/README.md) | Bundles every runtime package; `OrbitalDynamics` facade, schema export and lint, `orbital_dynamics.*` tasks. |

**Dev and test only**

| Package | Purpose |
|---|---|
| [`orbital_evidence`](packages/orbital_evidence/README.md) | Reference-fixture expectations, Orekit external-truth checks, profiling formatter. |
| [`orbital_bench`](packages/orbital_bench/README.md) | Benchmarks and cross-package checks (may depend on any package). |
| [`orbital_fixtures`](packages/orbital_fixtures/README.md) | Shared checked-in fixtures: study manifests, results, JSON Schemas. |

The application [`apps/orbital_workbench`](apps/orbital_workbench/README.md) is the demo (see below).

Dependency graph, generated by `mix orbital.packages --graph` (also `--format dot|text`,
`--focus PKG`). Dashed arrows are dev/test-only edges, hexagons are dev/test-only packages, the
rounded box is the application.

<details>
<summary>Show the graph</summary>

```mermaid
graph TD
  orbital_activity[orbital_activity]
  orbital_artifact[orbital_artifact]
  orbital_assurance[orbital_assurance]
  orbital_astro[orbital_astro]
  orbital_bench{{orbital_bench}}
  orbital_cadence[orbital_cadence]
  orbital_campaign[orbital_campaign]
  orbital_campaign_evidence[orbital_campaign_evidence]
  orbital_ccsds[orbital_ccsds]
  orbital_components[orbital_components]
  orbital_conjunction[orbital_conjunction]
  orbital_contacts[orbital_contacts]
  orbital_coverage[orbital_coverage]
  orbital_data_storage[orbital_data_storage]
  orbital_deployment[orbital_deployment]
  orbital_dynamics[orbital_dynamics]
  orbital_estimation[orbital_estimation]
  orbital_estimation_study[orbital_estimation_study]
  orbital_events[orbital_events]
  orbital_evidence{{orbital_evidence}}
  orbital_fixtures{{orbital_fixtures}}
  orbital_foundation[orbital_foundation]
  orbital_governance[orbital_governance]
  orbital_imager[orbital_imager]
  orbital_lineage[orbital_lineage]
  orbital_lifetime[orbital_lifetime]
  orbital_radiation[orbital_radiation]
  orbital_link[orbital_link]
  orbital_maneuver_design[orbital_maneuver_design]
  orbital_mission_analysis[orbital_mission_analysis]
  orbital_mission_reference[orbital_mission_reference]
  orbital_mission_verification[orbital_mission_verification]
  orbital_optimization[orbital_optimization]
  orbital_orbit_data[orbital_orbit_data]
  orbital_propagators_nx[orbital_propagators_nx]
  orbital_propulsion[orbital_propulsion]
  orbital_reflector[orbital_reflector]
  orbital_replanning[orbital_replanning]
  orbital_replanning_evidence[orbital_replanning_evidence]
  orbital_resources[orbital_resources]
  orbital_review[orbital_review]
  orbital_sgp4[orbital_sgp4]
  orbital_studies[orbital_studies]
  orbital_timeline[orbital_timeline]
  orbital_transceiver[orbital_transceiver]
  orbital_workbench([orbital_workbench])
  orbital_activity --> orbital_artifact
  orbital_activity --> orbital_foundation
  orbital_assurance --> orbital_artifact
  orbital_astro --> orbital_assurance
  orbital_astro --> orbital_foundation
  orbital_attitude --> orbital_astro
  orbital_attitude --> orbital_ccsds
  orbital_bench --> orbital_artifact
  orbital_bench --> orbital_astro
  orbital_bench --> orbital_attitude
  orbital_bench -.-> orbital_campaign
  orbital_bench --> orbital_ccsds
  orbital_bench --> orbital_components
  orbital_bench --> orbital_contacts
  orbital_bench -.-> orbital_estimation
  orbital_bench -.-> orbital_evidence
  orbital_bench --> orbital_foundation
  orbital_bench -.-> orbital_maneuver_design
  orbital_bench --> orbital_mission_analysis
  orbital_bench --> orbital_mission_reference
  orbital_bench --> orbital_mission_verification
  orbital_bench --> orbital_propagators_nx
  orbital_bench --> orbital_reflector
  orbital_bench -.-> orbital_replanning
  orbital_bench --> orbital_studies
  orbital_bench -.-> orbital_timeline
  orbital_cadence --> orbital_review
  orbital_campaign --> orbital_campaign_evidence
  orbital_campaign -.-> orbital_evidence
  orbital_campaign --> orbital_optimization
  orbital_campaign --> orbital_review
  orbital_campaign --> orbital_studies
  orbital_campaign_evidence --> orbital_contacts
  orbital_campaign_evidence --> orbital_lineage
  orbital_campaign_evidence --> orbital_orbit_data
  orbital_campaign_evidence --> orbital_timeline
  orbital_ccsds --> orbital_foundation
  orbital_components --> orbital_artifact
  orbital_conjunction --> orbital_artifact
  orbital_conjunction --> orbital_assurance
  orbital_conjunction --> orbital_astro
  orbital_conjunction --> orbital_ccsds
  orbital_conjunction --> orbital_foundation
  orbital_contacts -.-> orbital_evidence
  orbital_contacts --> orbital_resources
  orbital_coverage --> orbital_artifact
  orbital_coverage --> orbital_astro
  orbital_coverage --> orbital_foundation
  orbital_data_storage --> orbital_artifact
  orbital_data_storage --> orbital_foundation
  orbital_deployment --> orbital_artifact
  orbital_deployment --> orbital_astro
  orbital_deployment --> orbital_foundation
  orbital_deployment --> orbital_propulsion
  orbital_dynamics --> orbital_activity
  orbital_dynamics --> orbital_artifact
  orbital_dynamics --> orbital_assurance
  orbital_dynamics --> orbital_astro
  orbital_dynamics --> orbital_attitude
  orbital_dynamics -.-> orbital_bench
  orbital_dynamics --> orbital_cadence
  orbital_dynamics --> orbital_campaign
  orbital_dynamics --> orbital_ccsds
  orbital_dynamics --> orbital_components
  orbital_dynamics --> orbital_conjunction
  orbital_dynamics --> orbital_contacts
  orbital_dynamics --> orbital_coverage
  orbital_dynamics --> orbital_deployment
  orbital_dynamics --> orbital_lifetime
  orbital_dynamics --> orbital_radiation
  orbital_dynamics --> orbital_estimation
  orbital_dynamics --> orbital_estimation_study
  orbital_dynamics --> orbital_events
  orbital_dynamics -.-> orbital_evidence
  orbital_dynamics --> orbital_foundation
  orbital_dynamics --> orbital_governance
  orbital_dynamics --> orbital_link
  orbital_dynamics --> orbital_maneuver_design
  orbital_dynamics --> orbital_mission_analysis
  orbital_dynamics -.-> orbital_mission_reference
  orbital_dynamics --> orbital_optimization
  orbital_dynamics --> orbital_orbit_data
  orbital_dynamics --> orbital_propagators_nx
  orbital_dynamics --> orbital_propulsion
  orbital_dynamics --> orbital_replanning
  orbital_dynamics --> orbital_resources
  orbital_dynamics --> orbital_review
  orbital_dynamics --> orbital_sgp4
  orbital_dynamics --> orbital_studies
  orbital_dynamics --> orbital_timeline
  orbital_estimation --> orbital_artifact
  orbital_estimation --> orbital_astro
  orbital_estimation --> orbital_ccsds
  orbital_estimation_study --> orbital_artifact
  orbital_estimation_study --> orbital_astro
  orbital_estimation_study --> orbital_ccsds
  orbital_estimation_study --> orbital_estimation
  orbital_estimation_study --> orbital_foundation
  orbital_estimation_study --> orbital_studies
  orbital_events --> orbital_assurance
  orbital_events --> orbital_astro
  orbital_evidence --> orbital_artifact
  orbital_evidence --> orbital_astro
  orbital_evidence --> orbital_ccsds
  orbital_evidence --> orbital_conjunction
  orbital_evidence --> orbital_events
  orbital_evidence --> orbital_foundation
  orbital_evidence --> orbital_mission_analysis
  orbital_evidence --> orbital_orbit_data
  orbital_evidence --> orbital_sgp4
  orbital_foundation --> orbital_artifact
  orbital_governance --> orbital_activity
  orbital_governance -.-> orbital_evidence
  orbital_imager --> orbital_mission_analysis
  orbital_lineage --> orbital_artifact
  orbital_lifetime --> orbital_astro
  orbital_radiation --> orbital_events
  orbital_link --> orbital_artifact
  orbital_link --> orbital_foundation
  orbital_maneuver_design --> orbital_astro
  orbital_maneuver_design --> orbital_ccsds
  orbital_maneuver_design --> orbital_propulsion
  orbital_mission_analysis --> orbital_artifact
  orbital_mission_analysis --> orbital_attitude
  orbital_mission_analysis --> orbital_data_storage
  orbital_mission_analysis --> orbital_events
  orbital_mission_reference --> orbital_components
  orbital_mission_reference --> orbital_data_storage
  orbital_mission_reference --> orbital_imager
  orbital_mission_reference --> orbital_link
  orbital_mission_reference --> orbital_mission_analysis
  orbital_mission_reference --> orbital_propulsion
  orbital_mission_reference --> orbital_reflector
  orbital_mission_reference --> orbital_transceiver
  orbital_mission_verification --> orbital_foundation
  orbital_optimization --> orbital_artifact
  orbital_optimization --> orbital_astro
  orbital_optimization -.-> orbital_evidence
  orbital_optimization --> orbital_foundation
  orbital_orbit_data --> orbital_artifact
  orbital_orbit_data --> orbital_assurance
  orbital_orbit_data --> orbital_astro
  orbital_orbit_data --> orbital_ccsds
  orbital_orbit_data --> orbital_foundation
  orbital_propagators_nx --> orbital_assurance
  orbital_propagators_nx --> orbital_astro
  orbital_propulsion --> orbital_components
  orbital_propulsion --> orbital_foundation
  orbital_reflector --> orbital_mission_analysis
  orbital_replanning --> orbital_campaign
  orbital_replanning -.-> orbital_evidence
  orbital_replanning --> orbital_replanning_evidence
  orbital_replanning_evidence --> orbital_campaign_evidence
  orbital_replanning_evidence --> orbital_contacts
  orbital_replanning_evidence --> orbital_lineage
  orbital_resources --> orbital_activity
  orbital_resources --> orbital_data_storage
  orbital_resources -.-> orbital_evidence
  orbital_resources --> orbital_governance
  orbital_resources --> orbital_link
  orbital_review --> orbital_campaign_evidence
  orbital_review --> orbital_optimization
  orbital_sgp4 --> orbital_assurance
  orbital_sgp4 --> orbital_astro
  orbital_sgp4 --> orbital_foundation
  orbital_sgp4 --> orbital_orbit_data
  orbital_studies --> orbital_activity
  orbital_studies --> orbital_artifact
  orbital_studies --> orbital_assurance
  orbital_studies --> orbital_astro
  orbital_studies --> orbital_events
  orbital_studies -.-> orbital_evidence
  orbital_studies --> orbital_foundation
  orbital_studies --> orbital_optimization
  orbital_studies --> orbital_orbit_data
  orbital_studies --> orbital_resources
  orbital_timeline --> orbital_activity
  orbital_timeline -.-> orbital_evidence
  orbital_timeline --> orbital_governance
  orbital_transceiver --> orbital_link
  orbital_transceiver --> orbital_mission_analysis
  orbital_workbench --> orbital_astro
  orbital_workbench --> orbital_events
  orbital_workbench --> orbital_foundation
  orbital_workbench --> orbital_mission_analysis
  orbital_workbench --> orbital_mission_reference
```

</details>

## Where things live

| Path | What |
|---|---|
| `packages/` | The library: one Mix project per package, each with a README (purpose, main modules, extension points, test command). |
| `apps/orbital_workbench/` | Phoenix demo application. |
| `tools/` | Workspace tooling: `test`, `gate`, `link_fixtures` and the `orbital_workspace_tools` project (`mix orbital.*` tasks). |
| `docs/` | Cross-cutting documentation: feature set, artifact reference. See [docs/README.md](docs/README.md). Package-specific docs stay in their package. |
| `packages/orbital_fixtures/` | Shared checked-in fixtures (`studies/`, `study_results/`, `schemas/`). Packages whose tests read them by relative path have a symlink of the same name in their root; `tools/link_fixtures PACKAGE DIR...` creates one. See the [orbital_fixtures README](packages/orbital_fixtures/README.md). |
| `packages.exs` | The dependency registry. |
| `.github/workflows/ci.yml` | CI. |

The [offline JSON Schema bundle](packages/orbital_fixtures/schemas/manifest.json) has a
[compatibility policy](docs/schema_compatibility.md). Regenerate it with
`mix orbital_dynamics.schema.publish` from `packages/orbital_dynamics`.

## Conventions

- **Namespaces.** `orbital_x` owns `Orbital.X` (`orbital_orbit_data` owns `Orbital.OrbitData`). The
  distribution package `orbital_dynamics` keeps `OrbitalDynamics`.
- **Layering.** Between packages, `packages.exs` lists what each may depend on; a direct dependency
  must lie in the transitive closure of that list, and dev-only packages are depended on with
  `only: [:dev, :test]`. Inside a package, `layers.exs` lists layers bottom first; a file may depend
  only on its own layer or lower, and namespaces within a layer may not form cycles
  (`mix orbital.layers`). `tools/gate` checks both.
- **Specs.** Artifacts are declared once as an `Orbital.Artifact.Spec`, which derives the validator
  and JSON Schema. See "Writing a spec" in the
  [orbital_artifact README](packages/orbital_artifact/README.md#writing-a-spec).
- **Extension points** are registry-based (for example `:artifact_catalogs`,
  `:propagator_backends`, `:model_validation_providers`) and are listed in each package README.
- **Adding a package.** `mix orbital.new_package orbital_name --deps orbital_a,orbital_b [--dev-only]`
  from `tools/orbital_workspace_tools` creates `packages/orbital_name` (with `mix.exs`, `layers.exs`,
  README and test helper) and its `packages.exs` entry. Then run `HEX_OFFLINE=1 mix deps.get` in the
  new package and `tools/gate orbital_name`.

## Workbench demo

`apps/orbital_workbench` is a Phoenix JSON API with a Vue 3 + TypeScript client. It configures
reference spacecraft, runs studies through the library and plots the results. The reference missions
are synthetic, with invented parameters.

```sh
cd apps/orbital_workbench
mix setup
mix phx.server        # http://localhost:4100 (set PORT to change)
```

SQLite needs no database server. See the [workbench README](apps/orbital_workbench/README.md) for
layout, architecture and a larger-fleet demo.
