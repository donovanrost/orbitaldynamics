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

## DEC-E1-1: two shared finite-number helpers in Arguments; the OEM copy stays
- Context: 11 core modules defined private `finite_number?/1` (not ~35; the rest were in planning/dynamics, out of scope). Nine bodies were identical (integers and floats up to `1.0e15`, NaN/inf rejected); two (local-search certificate and its contract checks) accepted every finite double and every integer.
- Choice: `Arguments.finite_number?/1` (1.0e15 cap) and `Arguments.representable_number?/1` (full double range, any integer). `OrbitDataOemInterpolation.finite_number?` (`is_number` with an integer comparison against the float max) is left alone: integers beyond 1.8e308 would otherwise change result.
- Consequence: planning/dynamics copies (about 10, with the same two shapes) can switch to these helpers in their own nodes. Script: `refactor/scripts/E1/dedupe_finite_number.py`.

## DEC-E1-2: SurfaceSite always carries `priority` (default 1.0)
- Context: `Target` had `priority`, `GroundStation` did not; manifests keep separate `targets` / `ground_stations` keys.
- Choice: one struct `OrbitalDynamics.SurfaceSite` with `priority` for every site; stations simply never read it. The creation error for an empty id is now "surface site id is required" (was "target id ..." / "ground station id ..."). Detectors keep their own entry points (`AccessWindows` for stations, `TargetVisibility` for targets); only the struct is shared. The two detectors' exact-field preflights both accept the six-field struct.
- Consequence: the candidate-refresh execution policy's executable-module allowlist (and BEAM digest keys) lists `OrbitalDynamics.SurfaceSite` instead of `OrbitalDynamics.GroundStation` (declared in oracle_expected.md). Script: `refactor/scripts/E1/merge_surface_site.py`. No renames-map entry: orbital_core keeps its `OrbitalDynamics.*` namespace until R1, where `SurfaceSite` maps to `Orbital.Foundation.SurfaceSite`.

## DEC-E1-3: one environment behaviour, neutral names
- Context: `Environment.Provider` (product API: `capabilities/0`, `fetch/2`) and `SphericalScene.Environment` (sample API: `at/2`, `describe/1`) were separate behaviours.
- Choice: `Environment.Provider` now declares all of it, plus an optional `with_epoch_cache/2`; every callback is optional because a provider serves one or both roles. `SphericalScene.Environment` is deleted. `Environment.Provider.with_epoch_cache(context, run)` is the engine entry point: it calls the provider's `with_epoch_cache/2` when exported and otherwise just runs.
- Renames (applied with `mix orbital.rename`, map in `refactor/scripts/E1/environment_renames.exs`): `Environment.CampaignEnvironmentProvider` -> `Environment.SourceBoundProvider`; `SphericalScene.CampaignEnvironment` -> `Environment.CachedEnvironment`; `SphericalScene.FixedEnvironment` -> `Environment.FixedEnvironment`. Declared identifier strings (`provider_revision` "campaign_environment_provider.v2", consumer ids, the `campaign_environment` option) are data and unchanged. Historical observation JSON under `orbital_core/docs/mission_planning` still names the old module; left as recorded evidence.
- Not done: `FixedEnvironment` still exists as the frame/epoch/coverage-bound sample config; only its rotation arithmetic moved to `ConstantEarthRotationProvider.rotation_angle_rad/4` (same operation order, so identical numbers). Its Sun direction is a stored constant, so there was nothing to share with `FixedSunProvider` beyond the concept. Making the providers' validated `fetch/2` the per-sample path would add a bounded-container walk per sample.

## DEC-E1-4: AccessGeometry is not re-expressed through SphericalScene
- Context: the plan allowed this or a recorded reason.
- Reasons: (1) it is a pure function of (state, site, body) with rotation angle `rate * t` from J2000; `SphericalScene.at/3` needs a scene (frame, time scale, provider) and returns more fields, with different floating-point operation order, and AccessWindows/TargetVisibility results and their artifacts depend on the exact numbers; (2) `ConstantEarthRotationProvider.capabilities/0` reads `AccessGeometry.assumptions/0`, so routing AccessGeometry through that provider would invert the layer order; (3) `AccessGeometry.assumptions/0` is embedded in report assumptions.
- Done instead: the duplicated Target and GroundStation clauses in AccessGeometry are one clause set over `SurfaceSite`.
