# Orbital Workbench

Phoenix application in the [Orbital Dynamics Workspace](../../README.md). Phoenix serves a JSON API and a run-progress channel; the workbench itself is a Vue 3 + TypeScript client in `assets/`, built by Vite.

```sh
mix setup
mix phx.server
```

Open http://localhost:4100. `mix setup` runs `npm install` in `assets/`; in development `mix phx.server` also runs Vite in watch mode, and the page reloads when the bundle changes. Run `mix precommit` before completing changes; it includes `vue-tsc` type checking.

| Path | What it is |
| --- | --- |
| `lib/orbital_workbench_web/controllers/api_controller.ex` | `/api` endpoints: workspace, runs, studies, spacecraft designs |
| `lib/orbital_workbench_web/controllers/workbench_json.ex` | The JSON shapes the client renders; trims stored results to what is drawn |
| `lib/orbital_workbench_web/channels/runs_channel.ex` | Pushes run status and phase changes over `/socket` |
| `assets/src/store.ts` | Client state: open study and run, selection, playhead, drafts |
| `assets/src/domain.ts` | Pure derivations over a run (stages, executed services, interpolation) |
| `assets/src/draw/` | Canvas renderers for the ground track, timeline and battery chart |

To run a second dev server against a copy of the database: `WORKBENCH_DB=/path/copy.db PORT=4187 mix phx.server`. Use the Erlang / Elixir versions pinned at the repository root.

The app owns saved designs, studies, run execution and presentation; the library packages under `../../packages` own the calculations.

## Architecture

- `OrbitalWorkbench.Workbench` owns reusable spacecraft designs, saved study definitions and run records. A study captures the selected design and each run captures its full inputs and library version, so editing a design never rewrites earlier runs.
- `RunQueue` owns execution independently of the web layer: a supervised worker invokes the library through `StudyRunner`, and PubSub delivers persisted status changes. Runs execute one at a time with a five-minute limit; queued jobs persist across restarts and an interrupted run is marked failed and can be rerun.
- `StudyRunner` adapts saved inputs to the library APIs and stores the full report and checkpoint artifacts. Add new study types here without adding web dependencies to the library.
- `ResultProjection` derives ground coordinates and display samples from a report. Playback interpolates between saved samples and does not certify continuous feasibility.
- The map uses bundled public-domain Natural Earth land geometry and needs no tile service or API key.

SQLite data lives under the app directory and full run artifacts under `var/runs/<run-id>/`; back both up together (override `:artifact_directory` when deploying). Single workspace, no authentication. Tests: `mix test` here, or `tools/test orbital_workbench` from the root.

Fleet groups own their orbit and operating conditions. The fleet inspector sets the load, starting charge, wheel momentum, thermal initial and sink temperatures, and illumination environment. A blank starting charge uses the installed battery capacity. The parts catalog supplies hardware properties, and each run captures its mission document and the designs it used.

## Larger fleet demo

With the dev server stopped, run `mise exec -- mix run priv/repo/large_demo.exs` from this app directory. It adds a synthetic study with 12 spacecraft spaced 30° apart, 36 requests at 12 sites, and a 100-minute horizon at 20-second cadence. It runs the actual library analysis and prints a result URL. Start `mix phx.server` and open that URL to inspect the map, scrollable fleet timeline, requests and checks. Repeating the command reuses the study and creates a fresh run.

The bundled multi-request definition is read-only because the current form edits one target at a time. Existing studies and runs are preserved.

## Payload support

Catalog assemblies resolve each kind's library model through the mission
registry. The mission compiler accepts camera requests and adds reflected-beam
protection whenever a mirror is installed. The seeded studies, mirror controls
in the study editor and target darkness events remain reflector examples.
Use a mission document for camera-specific request fields.
