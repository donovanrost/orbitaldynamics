# Orbital Dynamics Workspace

A standalone Elixir mission-analysis library and a Phoenix application for configuring spacecraft, running studies, and exploring their results.

```text
packages/orbital_foundation/   Math, time, frames and state; the base of the astrodynamics packages (see also orbital_astro, orbital_events, orbital_orbit_data, orbital_optimization, orbital_assurance)
packages/orbital_mission_analysis/  The generic MissionAnalysis engine; depends on orbital_events
packages/orbital_reflector/    Specular-reflection payload plugin (illumination model, reflected-beam check); depends on the engine
packages/orbital_mission_reference/  Reference application: manifests, studies, mission mix tasks, plan revision, operations; depends on the engine and the reflector
packages/orbital_mission_verification/  Independent plan checker; depends on orbital_foundation only
packages/orbital_bench/        Dev/test-only benchmarks and cross-check tests
packages/orbital_activity/     Activities, lifecycle, templates and the shared timeline vocabulary
packages/orbital_governance/   Policy, authority context and approval requirements
packages/orbital_timeline/     Operational timelines, transitions and feedback reconciliation
packages/orbital_link/         Link budget (the future radio/antenna component home)
packages/orbital_resources/    Resource summary, filter, projection and state trace
packages/orbital_contacts/     Ground network and contact planning
packages/orbital_campaign_evidence/  Campaign evidence: source reports, pressure branches, candidate-refresh feedback, objective helpers
packages/orbital_review/       Operator review, operational readiness, scheduler handoff manifest, timeline feedback report
packages/orbital_cadence/      Cadence scheduler adapter (consumer conformance, outer admission)
packages/orbital_campaign/     V1 campaign planner, candidate refresh, campaign constraints and their artifact contracts
packages/orbital_replanning/   V2 rolling repair and V3 strategy planners (Replanning entry points) and their artifact contracts
packages/orbital_studies/      The study pipeline (manifests, study runs, checkpoints, result sets, mission plans)
packages/orbital_dynamics/     Campaign planning, artifact contracts, validation evidence and the public OrbitalDynamics facade; depends on both
apps/orbital_workbench/        Phoenix LiveView application and SQLite persistence; depends on the astrodynamics packages, orbital_mission_analysis and orbital_mission_reference
```

The app depends on `orbital_foundation`, `orbital_astro` and `orbital_mission_analysis` through path dependencies. The libraries have no Phoenix or Ecto dependency, and each depends only on the packages below it. Workspace checks enforce the library/application direction. Each project has its own dependencies, lockfile and build directory.

## Start the workbench

Use the toolchain in `.tool-versions` (Elixir 1.20.4 / Erlang 29.0.5). With mise installed, run `mise install` and use `mise exec --` before the commands below if your shell has another Erlang on its PATH. Frozen library artifact identities are sensitive to Erlang's term encoding, so verify `elixir --version` before running the suite.

```sh
mix deps.get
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
mix workspace.graph
mix workspace.check
mix workspace.run -p orbital_workbench -t precommit
mix workspace.run -p orbital_foundation -t precommit
mix workspace.run -p orbital_activity -t precommit
mix workspace.run -p orbital_dynamics -t precommit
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

### `mix orbital.layers`

Checks one package's internal layering against its `layers.exs` (bottom layer first; a file may depend only on its own layer or lower; no namespace cycles within a layer). Run inside a package. `--config path` selects another file.

### `packages.exs` and `mix orbital.packages`

`packages.exs` at the root lists every package with the packages it may depend on (`deps:`), following `refactor/PLAN.md`; a direct dependency must lie in the transitive closure of that list. Entries may be `legacy: true` (the three pre-decomposition packages), `dev_only: true`, `app: true`, or carry `transitional: [{dep, "removed by <NODE>"}]` for temporary edges. Keep it sorted, one entry per line.

```sh
mix orbital.packages            # fail on disallowed dependencies and cycles; warn on unlisted packages
mix orbital.packages --strict   # also fail while any legacy/transitional entry or unlisted package remains (milestone M4)
mix orbital.packages --graph    # print the dependency graph as mermaid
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
