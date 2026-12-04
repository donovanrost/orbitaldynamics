# Orbital Dynamics Workspace

A standalone Elixir mission-analysis library and a Phoenix application for configuring spacecraft, running studies, and exploring their results.

```text
packages/orbital_dynamics/     Independent library, CLI tasks, studies and validation fixtures
apps/orbital_workbench/        Phoenix LiveView application and SQLite persistence
```

The app depends on the library through a path dependency. The library has no Phoenix or Ecto dependency. Workspace checks enforce this direction. Each project has its own dependencies, lockfile and build directory.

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

The library's relative fixture paths and command-line interfaces are preserved inside its package. Run existing documented commands from that directory:

```sh
cd packages/orbital_dynamics
mix deps.get
mix orbital_dynamics.mission.run --manifest studies/reference_illumination.json --output tmp/illumination.json
mix orbital_dynamics.mission.verify --output-dir tmp/verification_baseline
mix test.fast
```

See the [library README](packages/orbital_dynamics/README.md) and [mission-planning documentation](packages/orbital_dynamics/docs/mission_planning/README.md).

## Workspace checks

```sh
# From the repository root
mix workspace.graph
mix workspace.check
mix workspace.run -p orbital_workbench -t precommit
mix workspace.run -p orbital_dynamics -t precommit
```

For focused app checks, run `mix precommit` in `apps/orbital_workbench`. It compiles with warnings treated as errors, checks dependencies, formats code, and runs the app's tests. `mix precommit` in `packages/orbital_dynamics` does the same for the library and also checks its internal layering (`mix orbital_dynamics.layers`, configured in `layers.exs`). The numerical baseline and full library suite remain separate checks.

## Architecture and extension points

- `Workbench` owns reusable spacecraft designs, saved study definitions, and run records. Study definitions capture the selected design; each run captures its full inputs and library version. Editing a design never rewrites previous studies or runs.
- `RunQueue` owns execution independently of LiveView. A supervised worker invokes the library through `StudyRunner`; PubSub delivers persisted status changes.
- `StudyRunner` adapts saved inputs to the library APIs. It saves complete report/checkpoint artifacts and persists a compact result projection. Add new study types here without introducing web dependencies into the library.
- `ResultProjection` derives ground coordinates from propagated states and the library environment's Earth rotation, and projects actual report samples and activities. Playback interpolates display positions between saved samples; it does not certify continuous feasibility.
- `WorkbenchLive` owns the application UI. A JavaScript hook draws the map, timeline and plots locally; numerical computation stays in Elixir. The map uses bundled public-domain Natural Earth land geometry and needs no map API key or external tile service.

SQLite data is stored under the app directory. Full run artifacts live in `apps/orbital_workbench/var/runs/<run-id>/`; back up both together. Override `:artifact_directory` in application configuration when deploying. The app ships copies of four named library examples in its `priv/examples` directory; tests check their parity.

This first version is a local, single-workspace application without authentication or multi-user ownership. The configurable builder currently covers the circular SSO flat-mirror reference adapter, one service request, and fleets of any positive whole-number size. The operations example exercises the library's richer attitude, path, wheel, thermal, command and replanning interfaces with its fixed configuration. It does not expose a general editor for those subsystems yet. Independent physical validation, delivered illumination quality and real spacecraft requirements remain separate from UI functionality.
