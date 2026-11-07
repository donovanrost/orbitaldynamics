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

The app owns saved designs, studies, run execution and presentation; `../../packages/orbital_dynamics` owns the calculations. See the root README for the demo script, architecture, persistence and current scope.

## Larger fleet demo

With the dev server stopped, run `mise exec -- mix run priv/repo/large_demo.exs` from this app directory. It adds a synthetic study with 12 spacecraft spaced 30° apart, 36 requests at 12 sites, and a 100-minute horizon at 20-second cadence. It runs the actual library analysis and prints a result URL. Start `mix phx.server` and open that URL to inspect the map, scrollable fleet timeline, requests and checks. Repeating the command reuses the study and creates a fresh run.

The bundled multi-request definition is read-only because the current form edits one target at a time. Existing studies and runs are preserved.
