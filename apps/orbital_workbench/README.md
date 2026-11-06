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
