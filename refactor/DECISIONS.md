# Decision log

Append entries in the format given in AGENT_GUIDE.md.

## DEC-S1-1: oracle drives mix tasks in-process, with cwd set to the owning package
- Context: study manifests and requests are given as package-relative paths (`studies/...`); tasks live in three packages.
- Choice: `tools/orbital_oracle` calls `Mix.Task.rerun/2` for each public task with the package directory as cwd, rather than shelling out, so one compile serves every job and a failing job is recorded (`_jobs.json`) without stopping the run.
- Consequence: renamed tasks are updated in `lib/orbital_oracle/jobs.ex` only.

## DEC-S1-2: volatile fields are ignored at diff time, not scrubbed at generate time
- Context: study artifacts embed wall-clock timestamps, durations and phase timings; mission assessments embed `observed_elapsed_ms`.
- Choice: the list is `tools/orbital_oracle/lib/orbital_oracle/volatile.ex` (file glob, JSON path prefix, reason). Found by generating twice and diffing; nothing else varied.
- Consequence: corpora stay raw artifacts. New volatile fields must be added there and recorded here.

## DEC-S1-3: corpus scope trimmed to keep a full generate near 40 s
- Choice: omitted `mission.assessment` on constellation_assessment (45 s, 280 MB) and benchmark tasks. `--quick` exists but saves only seconds because the schema export dominates; `tools/oracle check` always runs full.

## DEC-S1-4: S1 worktree fast-forwarded to decomp/integration
- Context: the agent worktree was created from main-checkout HEAD (no refactor/ directory). Ran `git merge --ff-only decomp/integration` (d8049280) as the orchestrator later instructed. No other history changes.

## DEC-S2-1: tools are a dependency-free mix project; `tools/gate` is a thin shell wrapper over `mix orbital.gate`
- Context: the gate, packages check, new_package and rename need to run from any worktree directory, and packages are built with `only: [:dev, :test]` tool deps.
- Choice: all logic lives in `tools/orbital_workspace_tools` (`Orbital.Workspace.*`, tested), exposed as mix tasks. `tools/gate` finds the root with `git rev-parse` and runs `mix orbital.gate` inside the tools project, so it needs no package deps. The workspace check (`mix orbital.packages`) is run from the tools dir with `--root`, not from the root `mix.exs` (the root is a `workspace` project with no deps).
- Consequence: tasks other than the gate resolve the root by searching upwards for `packages.exs` (then git). Map-file paths are relative to the current directory.

## DEC-S2-2: packages.exs semantics
- `deps:` lists allowed direct deps, closed transitively (PLAN.md). `:runtime` = every non-dev-only, non-app package; `:any` = every package.
- Legacy packages (`orbital_core`, `orbital_planning`, `orbital_dynamics`) may additionally depend on any non-legacy runtime package (so carved packages can be depended on while code still moves), but non-legacy packages may depend on a legacy one only through a `transitional` entry. Cycles always fail.
- `orbital_dynamics` is registered `legacy: true, deps: :runtime`; the node that finishes its facade must drop `legacy`. `orbital_workbench` is `app: true, deps: :runtime` (not legacy), excluded from the gate but included in the dependency check.
- `--strict` turns warnings (unlisted packages or deps, unused transitional entries) into errors and fails on any legacy or transitional entry.
- Dev-only packages may be depended on only with an `only:` option on the path dep.

## DEC-S2-3: rename engine is a lexer plus regex, not an AST rewrite
- Context: AST round trips lose formatting on a 900K-line tree. A light lexer separates code, comments and strings; module tokens are matched by whole name segment in code, comments and `@moduledoc/@doc/@typedoc` strings only.
- Alias handling is per file and sequential (no lexical-scope model): a short reference through an alias is rewritten to a qualified name only when the renamed target differs from what the alias implies. `require X, as: Y` is not tracked as an alias. Validated by renaming seven overlapping prefixes (Artifact, Events, EventSearch, EventDetector(s), Frame vs FrameTransform, MissionAnalysis) over a scratch copy of all three packages: 695 files rewritten, 212 moved, and orbital_core, orbital_planning and orbital_dynamics compile (including tests) with `--warnings-as-errors`.
- Strings listed for review include every JSON file under the scanned trees (docs/ and priv/ data); use `--scan` to narrow.

## DEC-S2-4: unused test aliases fixed so the gate can be green
- `mix test --exclude test --warnings-as-errors` in `orbital_dynamics` failed on the integration tip because of 8 unused `TimelineFeedback` aliases and one unused `Manifest` alias in test files. Removed (out-of-scope edit, no behaviour change).

## DEC-B1-1: backend registry is `OrbitalDynamics.Propagators.Registry`, fed by loaded applications' env
- Context: DAG says `Propagator.Registry` with application-env registrations. `OrbitalDynamics.Propagator.*` cannot reference `Propagators.*` (the layer check reports a `propagator <-> propagators` namespace cycle), so the module lives in the `Propagators` namespace beside the backends it catalogues.
- Mechanism: a package declares `application: [env: [propagator_backends: [[name:, module:, validation_id:, acceptance_tier:, package:], ...]]]` in its mix.exs. `Registry.all/0` reads that key from every loaded application (`Application.loaded_applications/0`), after the scalar built-ins. No start-up order, no `register` call, no core->nx edge; it works in tests and path deps because Mix loads every dependency's application. Alternatives rejected: an explicit `register` at app start (needs start order, global mutable state) and `config/*.exs` (path-dep configs are not read).
- Entry fields cover every former hard-coded map: manifest name->module, module->validation record id (`ModelValidation.Registry.propagator_ids/0`), acceptance tier (`BackendAcceptancePolicy`), and the nx/exla `package` for `Validation.DependencyPolicy`. `selectable: false` keeps `j2_drag` out of study manifests as before.
- Consequence: the `propagator.two_body_nx` validation record itself still lives in core's model-validation registry (data only, strings). Moving records to their registering package is a follow-up.

## DEC-B1-2: orbital_dynamics keeps a direct optional exla dep
- Optional deps of a path dependency are not built unless the top project lists them, so `orbital_dynamics/mix.exs` lists `{:exla, optional: true}` alongside `orbital_propagators_nx`. nx comes in through orbital_propagators_nx. `packages.exs` carries `orbital_propagators_nx -> orbital_core` as transitional ("removed by E3", when orbital_astro exists).
