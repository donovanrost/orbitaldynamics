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

## Component catalog

The [component contracts](../../packages/orbital_components/README.md) define a record,
its source documents, facts, units and versioned bindings. The picker lists kinds from
the reference planner's fidelity declarations. The nine generic parts in
[priv/catalog](priv/catalog) are read-only. Duplicate one to start a team revision, or
choose **New** and enter the identity and measurements. A custom lower-case kind can
be recorded even when the planner has no model for it.

Use a parameter template to enter a value and its assumption basis. Expand the fact
editor for a range, tolerance, curve, measurement conditions, derivation or citation.
A citation needs a document key and a locator such as a page and table row. The
documents editor accepts a JSON object keyed by document id. Document bytes stay
outside the application. **Check facts and suggest selections** matches property and
unit exactly. Select a statistic for a range or choose among measurements under
different conditions. Only one variant per model can be active. Equipment input
power uses one steady state across all modes. Check the model limitations in the
inspector before using a rating.

The workspace lists selected values for comparison. `GET /api/components/:id` returns
the full record, revision history, available variants, choices and fidelity evidence.
`POST /api/components/options` checks a draft `record`. For creation or update, send
`component.record` and `component.selections` to `POST /api/components` or
`PUT /api/components/:id`. Each selection maps a variant to its parameter choices
(fact id, statistic and exact unit). Use the current record revision on update.
A validation failure returns HTTP 422 with located issues. A successful edit appends
an immutable revision and moves the current pointer. The live team layer is restricted.
Runs contain engineering evidence, including locators and measurements. Review it
before sharing a run.

### Assembly and operating conditions

A design stores editable lines. At compilation each line resolves its current
record and binding pins. The reference design compiler computes mass, payloads,
resources and fidelity. Structure is a kg allowance with zero growth and system
margin. Payload operating limits and array conversion efficiency are editable design
settings, initially seeded from matching facts. Simultaneous conflicting limits use
the minimum and produce a diagnostic. Later component edits leave those settings
in place. A fleet group may override the pack's depth of discharge. Mode power uses
base load plus bound steady draws unless the group specifies a total for that mode.
Phase loads are zero to avoid double counting.

An incomplete design can be saved. Resolve its errors before launching a mission.
Each part needs a positive mass. When converting a field-defined mirror, select its
line and allocate the mirror's mass from the structure allowance. Packs must share
one battery binding, solar panels require a battery, and a design can have one
payload per model. Wheels need at least three independent axes. Quantity repeats
the line's direction, so add separate lines for different axes. The run captures the
pinned design, sourced conditions, compilation, mass budget, fidelity and study
evidence. Execution uses those frozen inputs.

### Existing databases

Back up SQLite before `mix ecto.migrate`. The one-way migration replaces the old
component table transactionally. It preserves UUIDs, maps mirrors to `flat_mirror`,
normalizes line and document ids and seeds design settings. Every team measurement
becomes a fact. A document and page become a citation. Missing locators become
assumptions, with a document reference when only one part source exists. Source
notes preserve the original reference and verification flag. No reviewer is inferred.
Unknown manufacturer, part number and publisher use explicit placeholders. Missing
document revisions use `undated` and unknown publication origins use `third_party`.
An empty sheet becomes a text fact recording that no measurements were supplied.
Inspect the structured migration logs and record notes for these conversions. A
malformed measurement or unknown kind aborts the transaction with the component
id so the original row can be corrected before retrying.

### Performance

Local SQLite timings in microseconds with nine generic and twenty team parts,
four six-line designs, a 64-line design and the original field-defined design.
The first table measures distinct requests. Structure mass changes on every
edit. Values are medians of 31 edits after six warm-ups. Inspection measures
the first traversal of 22 different batteries, including lookup and JSON
encoding. Background preparation took 38.7 ms for all 29 parts. Each save
also prepares its revision after commit. The component and inspector caches
each hold up to 256 entries. Requests during startup or after eviction may
still need to compute fidelity.

| Inspector | Previous | Empty caches | After startup preparation | After team saves alone |
| --- | ---: | ---: | ---: | ---: |
| Median across 22 distinct batteries | 235 | 1572 | 160 | 181 |
| Second distinct battery | 254 | 1754 | 220 | 225 |

| Operation | Previous distinct | Current distinct | Current identical request (cached) |
| --- | ---: | ---: | ---: |
| Save assembly | 517 | 3697 | 253 |
| Preview 22 battery replacements | 1553 | 16075 | 366 |
| Preview panel removal | 511 | 4435 | 138 |

Distinct assembly edits are slower. The inspector builds fidelity for one record and
its selected models. A valid replacement spent 1855 µs in design compilation
(including mass and fidelity), 374 µs in instantiation and under 1 µs in the
planning annotation at timer resolution. Resolving and building mass after a
failed two-wheel design cost another 1186 µs. The public compiler always builds
evidence and instantiation supplies the installed hardware and power modes.
Independent candidates run in batches bounded by the online scheduler count.
The preview cache retains only the displayed results.

The next table shows the first request without background preparation after fixture setup and the median
of 31 identical requests after five warm-ups. Setup already saves designs and
compiles a mission. Workspace and inspector timings include JSON encoding.
Unchanged saves still write to SQLite.

| Operation | Previous first | Current first | Previous repeated | Current repeated |
| --- | ---: | ---: | ---: | ---: |
| Workspace | 8234 | 8022 | 2656 | 1829 |
| Inspector | 416 | 2731 | 261 | 157 |
| Save assembly | 514 | 461 | 439 | 253 |
| Preview 22 battery replacements | 1512 | 17495 | 1657 | 366 |
| Preview panel removal | 541 | 4013 | 540 | 138 |
| Detailed mission compile | 2046 | 2110 | 1806 | 1768 |

With 20 and 200 team records respectively, snapshot composition took 4691 and
67442 µs, and in-memory hits took 50 and 300 µs. Reading and saving a new team
revision took 8277 and 90572 µs. Validation caches the composed snapshot by
content, so the next snapshot lookup including database reads took 184 and
2410 µs.

Run `mix precommit` for the Vue type check, rendered inspector and editor tests,
migration tests and library equivalence checks.
