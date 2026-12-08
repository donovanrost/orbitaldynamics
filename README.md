# Orbital Dynamics Workspace

A standalone Elixir mission-analysis library and a Phoenix application for configuring spacecraft, running studies, and exploring their results.

## Package map

The library is split into 28 packages under `packages/` (plus the `apps/orbital_workbench` demo application). The allowed dependencies between them are declared in [`packages.exs`](packages.exs), checked by `mix orbital.packages` (`--strict` is the end-state check) and described in [`refactor/PLAN.md`](refactor/PLAN.md). Each package has a README with its purpose, main modules, dependencies, extension points and test command. A package `orbital_<name>` owns the namespace `Orbital.<Name>`; the distribution package `orbital_dynamics` keeps `OrbitalDynamics`.

| layer | packages |
|---|---|
| Kernel | [`orbital_artifact`](packages/orbital_artifact/README.md), [`orbital_lineage`](packages/orbital_lineage/README.md), [`orbital_assurance`](packages/orbital_assurance/README.md) |
| Astrodynamics | [`orbital_foundation`](packages/orbital_foundation/README.md), [`orbital_astro`](packages/orbital_astro/README.md), [`orbital_events`](packages/orbital_events/README.md), [`orbital_orbit_data`](packages/orbital_orbit_data/README.md), [`orbital_optimization`](packages/orbital_optimization/README.md), [`orbital_propagators_nx`](packages/orbital_propagators_nx/README.md) |
| Mission analysis | [`orbital_mission_analysis`](packages/orbital_mission_analysis/README.md), [`orbital_reflector`](packages/orbital_reflector/README.md), [`orbital_mission_reference`](packages/orbital_mission_reference/README.md), [`orbital_mission_verification`](packages/orbital_mission_verification/README.md) |
| Operations | [`orbital_activity`](packages/orbital_activity/README.md), [`orbital_governance`](packages/orbital_governance/README.md), [`orbital_timeline`](packages/orbital_timeline/README.md), [`orbital_link`](packages/orbital_link/README.md), [`orbital_resources`](packages/orbital_resources/README.md), [`orbital_contacts`](packages/orbital_contacts/README.md) |
| Studies and campaigns | [`orbital_studies`](packages/orbital_studies/README.md), [`orbital_campaign_evidence`](packages/orbital_campaign_evidence/README.md), [`orbital_review`](packages/orbital_review/README.md), [`orbital_cadence`](packages/orbital_cadence/README.md), [`orbital_campaign`](packages/orbital_campaign/README.md), [`orbital_replanning_evidence`](packages/orbital_replanning_evidence/README.md), [`orbital_replanning`](packages/orbital_replanning/README.md) |
| Distribution | [`orbital_dynamics`](packages/orbital_dynamics/README.md): bundles every runtime package, the `OrbitalDynamics` facade, schema export and lint |
| Dev/test only | [`orbital_evidence`](packages/orbital_evidence/README.md), [`orbital_bench`](packages/orbital_bench/README.md) |
| Application | `apps/orbital_workbench`: Phoenix LiveView demo and SQLite persistence |

Dependency graph (`mix orbital.packages --graph`; dashed arrows are dev/test-only edges, hexagons are dev/test-only packages):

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
  orbital_contacts[orbital_contacts]
  orbital_dynamics[orbital_dynamics]
  orbital_events[orbital_events]
  orbital_evidence{{orbital_evidence}}
  orbital_fixtures{{orbital_fixtures}}
  orbital_foundation[orbital_foundation]
  orbital_governance[orbital_governance]
  orbital_lineage[orbital_lineage]
  orbital_link[orbital_link]
  orbital_mission_analysis[orbital_mission_analysis]
  orbital_mission_reference[orbital_mission_reference]
  orbital_mission_verification[orbital_mission_verification]
  orbital_optimization[orbital_optimization]
  orbital_orbit_data[orbital_orbit_data]
  orbital_propagators_nx[orbital_propagators_nx]
  orbital_reflector[orbital_reflector]
  orbital_replanning[orbital_replanning]
  orbital_replanning_evidence[orbital_replanning_evidence]
  orbital_resources[orbital_resources]
  orbital_review[orbital_review]
  orbital_studies[orbital_studies]
  orbital_timeline[orbital_timeline]
  orbital_workbench([orbital_workbench])
  orbital_activity --> orbital_artifact
  orbital_activity --> orbital_foundation
  orbital_assurance --> orbital_artifact
  orbital_astro --> orbital_assurance
  orbital_astro --> orbital_foundation
  orbital_bench --> orbital_artifact
  orbital_bench --> orbital_astro
  orbital_bench --> orbital_contacts
  orbital_bench -.-> orbital_evidence
  orbital_bench --> orbital_foundation
  orbital_bench --> orbital_mission_analysis
  orbital_bench --> orbital_mission_reference
  orbital_bench --> orbital_mission_verification
  orbital_bench --> orbital_propagators_nx
  orbital_bench --> orbital_reflector
  orbital_bench --> orbital_studies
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
  orbital_contacts -.-> orbital_evidence
  orbital_contacts --> orbital_resources
  orbital_dynamics --> orbital_activity
  orbital_dynamics --> orbital_artifact
  orbital_dynamics --> orbital_assurance
  orbital_dynamics --> orbital_astro
  orbital_dynamics -.-> orbital_bench
  orbital_dynamics --> orbital_cadence
  orbital_dynamics --> orbital_campaign
  orbital_dynamics --> orbital_contacts
  orbital_dynamics --> orbital_events
  orbital_dynamics -.-> orbital_evidence
  orbital_dynamics --> orbital_foundation
  orbital_dynamics --> orbital_governance
  orbital_dynamics --> orbital_link
  orbital_dynamics --> orbital_mission_analysis
  orbital_dynamics -.-> orbital_mission_reference
  orbital_dynamics --> orbital_optimization
  orbital_dynamics --> orbital_orbit_data
  orbital_dynamics --> orbital_propagators_nx
  orbital_dynamics --> orbital_replanning
  orbital_dynamics --> orbital_resources
  orbital_dynamics --> orbital_review
  orbital_dynamics --> orbital_studies
  orbital_dynamics --> orbital_timeline
  orbital_events --> orbital_assurance
  orbital_events --> orbital_astro
  orbital_evidence --> orbital_artifact
  orbital_evidence --> orbital_astro
  orbital_evidence --> orbital_events
  orbital_evidence --> orbital_foundation
  orbital_evidence --> orbital_mission_analysis
  orbital_foundation --> orbital_artifact
  orbital_governance --> orbital_activity
  orbital_governance -.-> orbital_evidence
  orbital_lineage --> orbital_artifact
  orbital_link --> orbital_artifact
  orbital_link --> orbital_foundation
  orbital_mission_analysis --> orbital_artifact
  orbital_mission_analysis --> orbital_events
  orbital_mission_reference --> orbital_mission_analysis
  orbital_mission_reference --> orbital_reflector
  orbital_mission_verification --> orbital_foundation
  orbital_optimization --> orbital_artifact
  orbital_optimization --> orbital_astro
  orbital_optimization --> orbital_foundation
  orbital_orbit_data --> orbital_artifact
  orbital_orbit_data --> orbital_assurance
  orbital_orbit_data --> orbital_astro
  orbital_orbit_data --> orbital_foundation
  orbital_propagators_nx --> orbital_assurance
  orbital_propagators_nx --> orbital_astro
  orbital_reflector --> orbital_mission_analysis
  orbital_replanning --> orbital_campaign
  orbital_replanning -.-> orbital_evidence
  orbital_replanning --> orbital_replanning_evidence
  orbital_replanning_evidence --> orbital_campaign_evidence
  orbital_replanning_evidence --> orbital_contacts
  orbital_replanning_evidence --> orbital_lineage
  orbital_resources --> orbital_activity
  orbital_resources -.-> orbital_evidence
  orbital_resources --> orbital_governance
  orbital_resources --> orbital_link
  orbital_review --> orbital_campaign_evidence
  orbital_review --> orbital_optimization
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
  orbital_workbench --> orbital_astro
  orbital_workbench --> orbital_events
  orbital_workbench --> orbital_foundation
  orbital_workbench --> orbital_mission_analysis
  orbital_workbench --> orbital_mission_reference
```

## Start the workbench

Use the toolchain in `.tool-versions` (Elixir 1.20.4 / Erlang 29.0.5). With mise installed, run `mise install` and use `mise exec --` before the commands below if your shell has another Erlang on its PATH. Frozen library artifact identities are sensitive to Erlang's term encoding, so verify `elixir --version` before running the suite.

```sh
cd apps/orbital_workbench
mix setup
mix phx.server
```

Open **http://localhost:4100**. Set `PORT` to change it. SQLite requires no separate database server; esbuild and Tailwind are installed by `mix setup`. Node is not required for the normal asset build.

The initial examples are synthetic reference missions with invented spacecraft parameters, not Reflect Orbital specifications.

## Demo walkthrough

1. Open **Mission overview → Illumination feasibility → Run study**. Inspect the selected request, opportunities, geometry samples and rejection checks.
2. Play or scrub the simulation. The map, mission timeline and plot follow the same simulation clock. Toggle night-side shading and trajectories.
3. Open **Spacecraft**, select the reference design or create one, and configure orbit, mass, mirror size, reflectivity, tracking limit and declared energy budget.
4. Open **New study**. Choose the design, fleet size, target, requested illumination, service duration and numerical cadence. Save and run.
5. Compare completed runs from the selector beneath the results. Export the captured inputs or the complete library report.
6. Return to **Mission overview → Payload outage & recovery → Run study**. Follow the five accepted-plan stages: initial plan, outage, restoration, late-command checkpoint and completion. Three spacecraft complete six simulated services. The battery plots come from the actual dynamic resource report; the configurable illumination study instead shows nominal irradiance.

Results arrive automatically. Browser navigation and refresh do not cancel work. Runs execute one at a time with a five-minute limit. Queued jobs persist across server restarts; an interrupted active computation is marked failed and can be rerun. A result remains available from its URL and recent-run history.

## Library workflows

Each library's relative fixture paths and command-line interfaces are preserved inside its package. The mission analysis commands and studies live in `orbital_mission_reference`:

```sh
cd packages/orbital_mission_reference
mix deps.get
mix orbital.mission.run --manifest priv/studies/reference_illumination.json --output tmp/illumination.json
mix orbital.mission.verify --output-dir tmp/verification_baseline
mix test.fast
```

Study runs, campaign planning, schema export and the other library commands run from `packages/orbital_dynamics`. See the [orbital_mission_analysis README](packages/orbital_mission_analysis/README.md), the [orbital_mission_reference README](packages/orbital_mission_reference/README.md), the [mission-planning documentation](packages/orbital_mission_analysis/docs/mission_planning/README.md) and the [orbital_dynamics README](packages/orbital_dynamics/README.md).

## Workspace checks

```sh
# From the repository root
tools/gate orbital_foundation                    # compile, format, test-compile, layers
tools/test                                       # tests of what changed (see "Running tests")
cd tools/orbital_workspace_tools
mix orbital.packages --root ../.. --graph        # dependency graph (was mix workspace.graph)
mix orbital.packages --root ../.. --strict       # dependency check (was mix workspace.check)
```

For focused app checks, run `mix precommit` in `apps/orbital_workbench`. It compiles with warnings treated as errors, checks dependencies, formats code, and runs the app's tests. `mix precommit` in each package under `packages/` does the same for that library and also checks its internal layering (`mix orbital.layers`, configured in the package's `layers.exs`). The numerical baseline and full library suites remain separate checks.

## Workspace tooling

The tools live in `tools/orbital_workspace_tools` (a plain mix project, no dependencies). Every package depends on it with `only: [:dev, :test], runtime: false`, so its mix tasks are available in each package directory (and in the tools directory itself). Run `mix help orbital.<task>` for the full documentation of each. Tooling tests: `cd tools/orbital_workspace_tools && mix test`.

### `tools/gate`: the per-package check

```sh
tools/gate orbital_foundation                  # works from any directory of the worktree
tools/gate orbital_foundation orbital_activity
tools/gate --no-dependents orbital_activity
tools/gate --dry-run orbital_foundation        # print the plan only
```

For each named package and every package that depends on it (computed from the `path:` deps in each `mix.exs`), in dependency order, it runs `mix compile --force --warnings-as-errors`, `mix format --check-formatted`, `mix test --exclude test --warnings-as-errors` (compiles the tests, runs none) and `mix orbital.layers`; then `mix orbital.packages` once. `apps/orbital_workbench` is excluded. It stops at the first failing step, prints a PASS/FAIL summary and exits non-zero. Package names may omit the `orbital_` prefix. `mix orbital.gate` is the same thing as a mix task.

### Running tests

```sh
tools/test                    # tests for files changed since the merge-base with main (plus working tree), and their dependents
tools/test --dry-run          # print the selection and why each package was picked; run nothing
tools/test --only-changed     # skip packages that merely depend on a change
tools/test PKG                # a named package (plus dependents) instead of the diff
tools/test --all -- --include integration    # everything; arguments after `--` go to `mix test`
```

Runs `mix test` in each selected package, two at a time (`--jobs N`), prints a line per finished package and a summary, and exits non-zero on any failure. `tools/gate --affected` uses the same selection. See `mix help orbital.test` for the file-to-package mapping (fixture symlinks, markdown, workspace-wide files) and CI in `.github/workflows/ci.yml`.

### `mix orbital.layers`

Checks one package's internal layering against its `layers.exs` (bottom layer first; a file may depend only on its own layer or lower; no namespace cycles within a layer). Run inside a package. `--config path` selects another file.

### `packages.exs` and `mix orbital.packages`

`packages.exs` at the root lists every package with the packages it may depend on (`deps:`), following `refactor/PLAN.md`; a direct dependency must lie in the transitive closure of that list. Entries may be `legacy: true` (a package of the pre-decomposition layout; none remain), `dev_only: true`, `app: true`, or carry `transitional: [{dep, "removed by <NODE>"}]` for temporary edges. Keep it sorted, one entry per line.

```sh
mix orbital.packages            # fail on disallowed dependencies and cycles; warn on unlisted packages
mix orbital.packages --strict   # also fail while any legacy/transitional entry or unlisted package remains (milestone M4)
mix orbital.packages --graph    # print the dependency graph as mermaid (--format dot|text, --focus PKG)
```

Packages listed without a directory are planned and ignored. A dev-only package may be depended on only with `only: [:dev, :test]`.

### `mix orbital.new_package`

```sh
mix orbital.new_package orbital_contacts --deps orbital_resources [--dev-only]
```

Creates `packages/NAME` (`mix.exs` with the tools dependency, a `precommit` alias that runs the gate and `test.fast`; `lib/orbital/<name>.ex`; `layers.exs`; `.formatter.exs`; `test/test_helper.exs`; `README.md`) and checks the deps against the package's `packages.exs` entry (inserting a sorted entry if there is none). Then run `HEX_OFFLINE=1 mix deps.get` in the new package.

### `mix orbital.rename`

```sh
mix orbital.rename --map refactor/renames/orbital_events.exs --dry-run
mix orbital.rename --map a.exs --map b.exs
```

A map file evaluates to `[{"Old.Prefix", "New.Prefix"}, ...]`. A mapping renames the module with that name and every module beneath it, by whole name segments (`OrbitalDynamics.Foo` never touches `OrbitalDynamics.FooBar`); the longest prefix wins; names are renamed once. It rewrites `defmodule`, all alias forms (`alias A.{B, C.D}` is regrouped or split; `, as:` is added when the last segment changes), qualified references, `use`/`import`/`require`/`@behaviour`, structs, captures, and module names in comments, docs and Markdown, across `packages`, `apps` and `tools`. Strings equal to or containing a renamed module name are listed, not rewritten. Files move to `Macro.underscore` of the new module name when their path followed the old name. `--dry-run` prints the counts and moves and writes nothing; a move onto an existing file aborts before any write. Afterwards run `mix format` in the affected packages and the gate. `layers.exs` path prefixes are not renamed.

## Architecture and extension points

- `Workbench` owns reusable spacecraft designs, saved study definitions, and run records. Study definitions capture the selected design; each run captures its full inputs and library version. Editing a design never rewrites previous studies or runs.
- `RunQueue` owns execution independently of LiveView. A supervised worker invokes the library through `StudyRunner`; PubSub delivers persisted status changes.
- `StudyRunner` adapts saved inputs to the library APIs. It saves complete report/checkpoint artifacts and persists a compact result projection. Add new study types here without introducing web dependencies into the library.
- `ResultProjection` derives ground coordinates from propagated states and the library environment's Earth rotation, and projects actual report samples and activities. Playback interpolates display positions between saved samples; it does not certify continuous feasibility.
- `WorkbenchLive` owns the application UI. A JavaScript hook draws the map, timeline and plots locally; numerical computation stays in Elixir. The map uses bundled public-domain Natural Earth land geometry and needs no map API key or external tile service.

SQLite data is stored under the app directory. Full run artifacts live in `apps/orbital_workbench/var/runs/<run-id>/`; back up both together. Override `:artifact_directory` in application configuration when deploying. The app ships copies of four named library examples in its `priv/examples` directory; tests check their parity.

This first version is a local, single-workspace application without authentication or multi-user ownership. The configurable builder currently covers the circular SSO flat-mirror reference adapter, one service request, and fleets of any positive whole-number size. The operations example exercises the library's richer attitude, path, wheel, thermal, command and replanning interfaces with its fixed configuration. It does not expose a general editor for those subsystems yet. Independent physical validation, delivered illumination quality and real spacecraft requirements remain separate from UI functionality.
