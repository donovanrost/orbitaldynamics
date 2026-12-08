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
## DEC-A2-1: survey of private encoding helpers in orbital_planning (before A2)
- About 300 private copies across 106 files. Variants found (clause sets) per helper:
  - `stringify_keys/1`: map+list+boolean+nil+atom+other (x24, with or without a leading struct clause); resource_summary variant had no atom clause (atoms kept); maneuver_review/revision_replay variants end in `encode_value/1`; Timeline copy delegated to `ArtifactValueEncodingPolicy`; downlink_link_budget variant sorts by key precedence and uses `to_string` keys (kept, see DEC-A2-5). No variant handled DateTime, keyword lists or tuples.
  - `encode_value`: five different functions sharing a name: study_run's recursive encoder (keyword lists, maps, tuples), scalar encoders (nil/:null/boolean/atom; maneuver_review kept `:null` as `:null`, revision_replay mapped it to `nil`), and the station-calendar/contact-contention fragment formatter (float to six decimals, else `to_string`).
  - `encode_key`: atom-to-string else unchanged (x28); study_run uses `inspect/1` for other keys; revision_replay uses `to_string/1`.
  - `compact_map`: nil-removal (x38) or delegation (Timeline policy, ContactNormalization).
  - `numeric_or_nil` / `numeric_value`: integers and floats coerced to float, binaries trimmed and parsed with `Float.parse` (x~27); approval_policy_normalizer, maneuver_review and ActivityNumericValuePolicy keep integers as integers.
  - `maybe_put`: nil-skipping for maps (x18), nil-and-empty-string-skipping for maps (x7, station_calendar), keyword-list version (x2).
  - `stable_id_or_nil`: atoms/integers converted to strings then pattern-checked (x10); provider_counteroffer raises instead. `stable_id?` has a full variant (atoms, integers, "nil") and four binary-only variants.
  - `first_number`: list variants (x4), map+keys variant (x1), activity-field variants over `ActivityFieldValuePolicy` (x11).
  - canonical JSON (revision_replay only), SHA-256 hex (8 inline `:crypto.hash |> Base.encode16` sites).
- Choice: `Artifact.Encoding` implements the superset: `encode_key/1` (atoms only), `key_string/1` (always a string), `encode_scalar/1` (nil/:null to nil, booleans, atoms to strings), `identity_text/1`, `stringify_keys/1` (adds struct and temporal-struct clauses), `encode_value/1` (study_run's semantics plus structs), `compact_map/1`, `maybe_put/3` (maps and keyword lists), `maybe_put_present/3`, `numeric_or_nil/1` (floats), `numeric_value/1` (keeps numbers), `first_number/1`, `first_number_in/2`, `stable_id?/1`, `stable_id_string?/1`, `stable_id_or_nil/1`, `canonical_json/1`, `sha256_hex/1`, `content_digest/1`, `term_digest/1`.
- Delegating wrappers (`def f(x), do: Mod.f(x)`) were removed and their call sites, including external qualified calls, now call Encoding directly. Script: `refactor/scripts/A2/replace_helpers.py`.

## DEC-A2-2: deliberate semantic widenings when copies were merged
- `stringify_keys` now converts atom values everywhere (resource_summary's copy left atoms unchanged) and maps `:null` to `nil` (previously `"null"`); structs previously crashed in the copies without a struct clause and now become maps, temporal structs ISO 8601 strings.
- maneuver_review's scalar encoder kept `:null`; it now returns `nil`.
- Binary-only `stable_id?` copies (approval_policy_normalizer, subsystem_model, resource_summary, calendar_input, provider_counteroffer_report) now use `stable_id_string?/1`; approval_policy_normalizer and subsystem_model previously accepted the string `"nil"`, which is now rejected.
- Copies whose numeric parsing returned floats for integers map to `numeric_or_nil/1`; copies that preserved integers map to `numeric_value/1`; no output type changes.

## DEC-A2-3: canonical JSON encodes nil as null
- revision_replay's `canonical_json(nil)` called `:json.encode(nil)`, which emits the string `"nil"` (atoms encode as strings), so `nil` and `"nil"` hashed the same. `Encoding.canonical_json/1` emits JSON `null` for `nil` and `:null`. Content ids of timeline revisions that contain nil values change (see oracle_expected.md if the oracle shows it).

## DEC-A2-4: Timeline callback wrappers kept
- The arity-2/3 wrappers that thread `callbacks` (`compact_map(value, callbacks)`, `first_number(value, fields, callbacks)`, ...) and the Timeline `first_number/2` over `ActivityFieldValuePolicy` are callback injection, not copies; the node that removes callback threading owns them. The callback maps now capture `&Encoding.*/1` instead of private wrappers. `ArtifactValueEncodingPolicy` is deleted (its job is `Encoding.encode_scalar/1`); `ActivityNumericValuePolicy.numeric_value/1` is deleted in favour of `Encoding.numeric_value/1`.

## DEC-A2-5: private functions left in orbital_planning that are not copies
- `DownlinkLinkBudget.stringify_keys/1` (resolves atom/string key collisions by `key_precedence/1`, affecting the budget id), `ProviderCounteroffer.stable_id_or_nil/1` (raises on invalid ids), `ContractChecks.numeric_value/2` (map+field, default 0.0), `Timeline.first_number/2` and `ActivityLifecycleContext.maybe_put/4` (activity/metadata lookups). Different semantics, kept.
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

## DEC-B2-1: Module-identity fast paths become declared capabilities
- Context: `Function.info(..., :module)` checks against `ReferenceResolution`/`RefinedScreen` and `CachedEnvironment`/`Imaging`/`Illumination`/`ReflectedBeam` matches gated proof-based fast paths in the engine.
- Choice: a `WindowRefinement.screening` field names a module implementing the optional-callback behaviour `MissionAnalysis.Screening` (`exclusion/4`, `within_budget?/5`, `interval_proofs/4`, `reserve_certificate/7`, `local_discovery?/1`). `ReferenceResolution` sets it to `RefinedScreen`; the module-identity trust checks on the closures stay inside the adapter layer. `Model` gains optional `shared_search_key/1` and `pair_screen/0` (behaviour `MissionAnalysis.PairScreen`, implemented by `SampledScreen`). `Path.Check` gains optional `interval_proof_applies?/1` and `shared_result_key/4`. `Path.LimbIntervals.index/result` moved to engine module `Path.IntervalIndex`; `Path.LimbIntervals.prepare` and `Resource.IdleBattery` are adapter-layer.
- Consequence: a hand-built `WindowRefinement` without `screening` gets no proofs, exactly as before when its closures were not the built-in ones. B3b moves `RefinedScreen`, `SampledScreen`, `J2Sampler`, `ReferenceResolution`, `LimbIntervals`, `BeamIntervals`, `IdleBattery` with the reference package.

## DEC-B2-2: `Environment.Provider.deterministic?/1` capability
- Context: shared search sources, shared Sun results and the sampled screen only apply to the epoch-cached source-bound provider, whose `at/2` is a pure function of epoch and dataset.
- Choice: optional provider callback `deterministic?/1` plus `Provider.deterministic?(context)`; only `CachedEnvironment` returns true (other providers keep the old behaviour: not shared). Minimal edit to `environment/provider.ex` and `cached_environment.ex`.

## DEC-B2-3: Mission layer order differs slightly from the DAG list
- Order: foundation (support, budget, motion, model, request, asset, path check/result, report data, command limits) / plan_validation / parts (fixed-attitude model, path, resource, opportunity, attitude policy/profile/horizon, screening behaviours) / scheduling / attitude (evaluator only) / runner / reference adapters / revision (plus `Attitude.Reference`) / studies.
- Reason: `Attitude.Evaluator` calls `Scheduling.Commitments` and `Explanation` (scheduling is below it), while `Resource.Runner` calls `Attitude.Horizon`/`Profile` (so those sit with the parts). `Attitude.Reference` calls plan revision, so it belongs with revision. The runner layer is the catch-all prefix (`mission_analysis.ex` can only be matched that way): an unlisted file defaults to a layer that may not depend on adapters, revision or studies.
- `plan_validation` sits directly above the foundation: its only former engine dependency was `CommandDelivery.max_*`, now `MissionAnalysis.CommandLimits` (foundation; `CommandDelivery` delegates).
- Attitude motion primitives became `MissionAnalysis.Motion`, `Motion.RigidBody`, `Motion.SavedMotion`.

## DEC-B3a-1: Everything MA-only leaves orbital_core, including dev scripts and all three validation bundles
- Moved to `packages/orbital_mission_analysis`: `lib/orbital_dynamics/mission_analysis{,.ex}`, the 20 `mission.*` mix tasks, their tests, `test/support/independent_plan_fixture.ex`, `studies/` (now `priv/studies/`), `docs/mission_planning/`, all of `priv/validation/` (attitude_path_orekit, mission_analysis_orekit, reaction_wheels are all MA), and `dev/*.exs` (benchmarks and verifiers of MA).
- Stays in orbital_core: `data/environment/campaign_environment_*.json` (read by `Environment.SourceBoundProvider`, not by MA), the `events.demo` task and its test (no MA reference), the application/supervisor. The `docs/mission_planning/*` event docs (orbital_events.md, event_verification.md) moved with the directory; E3/E-nodes can split them out.

## DEC-B3a-2: Study paths and the oracle
- lib and task defaults read `Application.app_dir(:orbital_mission_analysis, "priv/studies/...")` (inlined, no helper module: B3b redistributes studies across packages, so a helper would only be rewritten). Tests, dev scripts and docs use the package-relative `priv/studies/...`; tests of other packages use `../orbital_mission_analysis/priv/studies/...`.
- Oracle: `Jobs.package_dir(:mission_analysis)` replaces `:core`; mission jobs run with cwd `packages/orbital_mission_analysis` and `priv/studies/X.json`. Corpus layout unchanged.
- `export_inputs.exs` content changed (path), so the `BaselineCheck` pinned manifest digest was updated (oracle_expected).

## DEC-B3a-3: Transitional edges and the stub module
- packages.exs: `orbital_mission_analysis` gets `transitional: [{:orbital_core, "removed by E3"}]`; `orbital_planning` gets `transitional: [{:orbital_mission_analysis, "removed by B3b"}]` because its remaining `command_delivery_test` (needs `Communications` and MA) and the test fixture now come from MA (`only: :test` dep, elixirc_paths of its test env). orbital_dynamics (runtime) and the workbench depend on MA directly.
- `mix orbital.new_package` generated a stub `Orbital.MissionAnalysis` module; deleted because it would collide with the R1 rename of `OrbitalDynamics.MissionAnalysis` to `Orbital.MissionAnalysis`.

## DEC-B3b-1: Where each mission-analysis module landed
- Engine (`orbital_mission_analysis`) keeps: runner, asset/request/model/behaviours, opportunity, attitude (policy/profile/horizon/evaluator), path (check, runner, policy, angular check, `IntervalIndex`, new `Clearance`), resource models and runner, scheduling, `Screening`, `PairScreen`, `SampledScreen`, `FixedAttitude`, `resolution_study`, `trade_study` (both mission-independent: no edge into any other family module), and the two scheduler quality-case fixtures `AssignmentQualityCases` / `RepeatedServiceQualityCases` (engine-only deps, and the engine's scheduler tests use them; PLAN listed them with bench).
- `orbital_reflector`: `Models.Illumination`, `Path.Checks.ReflectedBeam`, `Path.BeamIntervals`.
- `orbital_mission_reference`: ReferenceMission, ReferenceResolution, RefinedScreen, J2Sampler, OrbitDesign, `Models.Imaging`, `Path.{LimbIntervals,Reference}`, `Resource.{IdleBattery,Reference}`, `Scheduling.Reference`, `Attitude.Reference`, PlanRevision, Operations, the mission mix tasks (all but `validate` and the four benchmark tasks), plus, deviating from PLAN: `ConstellationScaling`, `ConstellationBenchmark` and `ReactionWheelQualityCases` (reference tests use them as input generators and `ConstellationScaling` calls `ConstellationBenchmark`, so putting them in the dev-only bench package would make a cycle) and `AttitudePathCheck`, `BaselineCheck`, `WheelCheck`, `VerificationBaseline`.
- Those four checks run the engine and the reference mission against frozen Orekit data, so they cannot live in a package that may not depend on the engine. They stay with their data (`priv/validation/*` moved to the reference package too).
- `orbital_mission_verification`: `PlanValidation.*` and the `validate` task only (PLAN also listed the four checks above).
- `orbital_bench`: ConstellationAssessment, MaintenanceWorkBenchmark, ServiceWorkload, their mix tasks, all `dev/` scripts, and the cross-check tests (see DEC-B3b-5).

## DEC-B3b-2: Beam proofs and the surface models are reached through behaviours, not names
- `Path.Check` gained optional `interval_proofs/4` (returns `{table, index_field, rows}` triples). `RefinedScreen.interval_proofs/4` asks every check module of the asset's path sessions (sorted) for proofs; `ReflectedBeam` implements it by delegating to `BeamIntervals`. The reference app therefore names no reflector internals for beam proofs. The module-identity trust check on the limb lookup moved from `BeamIntervals` into `RefinedScreen`.
- `SampledScreen` and `RefinedScreen.exclusion/5` no longer match `model in [Imaging, Illumination]`; they use `PairScreen.module_for(request) == SampledScreen` (the model's declared `pair_screen/0`). `SampledScreen` stays in the engine.
- `LimbIntervals.terminal_hold/1` and `clearance_range/4` became engine `Path.Clearance` because both the limb proofs (reference) and the beam proofs (reflector) need them and the reflector may not depend on the reference app.
- Models resolve by name only inside the reference app's manifest decoders (`ReferenceMission`), which may depend on the reflector. The engine and reflector contain no reference-app names.

## DEC-B3b-3: Verification owns its own command limits and output guard
- `PlanValidation.CommandLimits` is an independent copy of the engine's `CommandLimits` (three constants); `PlanValidation.OutputDirectory` is a copy of the reference `PlanRevision.Files` guard for the validate task. A parity test in `orbital_bench` fails if the limits drift. Independence of the N-version checker is the point, so the duplication is intentional.

## DEC-B3b-4: All studies stay in `orbital_mission_reference/priv/studies`
- PLAN/DAG sent illumination and reflect_like studies to the reflector. Study manifests name their siblings by relative file name (`illumination_*` -> `reference_*`; operations and constellation-assessment studies -> `reflect_like_*`), so splitting them breaks resolution across packages. The reflector is a plugin with no study of its own, so its priv is empty and the studies belong to the app that decodes them.

## DEC-B3b-5: Cross-check tests live in orbital_bench; verification tests are unit tests
- Tests that use `PlanValidation` also need the engine (via `IndependentPlanFixture` or `ReferenceMission` plans), and reference may not depend on verification. They moved to `orbital_bench`, the one package allowed to depend on everything (plan_validation checker/wheels/moving tests, validate task test, revision/operations/availability tests that cross-check with the checker). `IndependentPlanFixture` stays in the reference app's `test/support` and bench/planning compile it via `elixirc_paths`.
- orbital_planning's `command_delivery_test` stays (needs `Communications`); its transitional edge to the engine became test-only edges to `orbital_mission_reference` and `orbital_mission_verification`.

## DEC-B3b-6: Docs stay put
- `docs/mission_planning/` (cross-linked by relative paths, with historic `studies/...` strings in observation JSON) stays in `orbital_mission_analysis`; the READMEs were redistributed.
## DEC-A1-1: declared identifier = `id/0` callback on plugin behaviours, resolved by `Artifact.Identifier`
- Context: artifacts embedded module names (module atoms encoded via `Atom.to_string`, string literals, `__MODULE__`).
- Choice: `c:id/0` is a required callback of `Propagator`, `Environment.Provider`, `EventDetector`, `MissionAnalysis.{Model,Path.Check,Resource.Model,Resource.Generation,Scheduling.Strategy}`. `OrbitalDynamics.Artifact.Identifier` (`of/1`, `name/1`, `encode/1`, `declared?/1`) resolves it and raises for a module without one. The atom clauses of `JsonSafety.normalize`, `Artifact.Encoding.encode_scalar/canonical_json` and the study/campaign/candidate-refresh `encode_value` copies that can see modules call it. Propagator ids equal the study-manifest names (`two_body`, ...). Mission-analysis ids are prefixed `mission_analysis.<kind>.<name>`; test modules use `test.<file>.<n>`.
- Consequence: new plugins must declare `id/0`; a renamed module keeps its id. B1's `Propagators.Registry` keys implementations by id (`ImplementationKey.normalize/1` of a module returns its id); `ImplementationKey.normalize` of a module without `id/0` is now `:error`.

## DEC-A1-2: non-plugin names are literals or small declared tables
- `ScenarioSupervisor` (a registered process name, not a plugin) maps to `scenario_supervisor` in a table in `Artifact.Identifier`. The `Events.Catalog` builder modules and the execution-policy allowlist declare their ids as data next to the module list. Function references in provenance fields became dotted ids without arity.
- Field names such as `module`, `implementation`, `planner` keep their names; only values changed.

## DEC-A1-3: residual module names (intentional)
- `Authority.Context` term evidence (`"term_type" => "struct", "module" => Atom.to_string(module)`, orbital_planning/authority_context.ex): hashes arbitrary caller structs; no declared-id point exists. Rename of a struct module changes those evidence hashes. Follow-up for the node that rewrites AuthorityContext.
- Profiler stack frames in `packages/orbital_core/docs/mission_planning/*_observation.json` (recorded `:eprof` function names) are tool output, not artifacts; left as is.
- Error tuples and log/raise messages with `inspect(module)`; unchanged by design.
- `grep` check: `refactor/scripts/A1/check_module_names.sh`.

## DEC-C1-1: ExportPolicy generated-id scopes are data from the callers
- `ExportPolicy.identity_policy/2` now takes the generated-id scope list. The `accepted_planning_state.v1` scope is `OrbitData.AcceptedStateContract.generated_id_scopes/0`; the other six scopes (candidate_refresh, contact_contention x2, relay_data_path_summary, timeline_publication_summary) sit in `OrbitalDynamics.Schema.IdentityScopes` (top package) in the original published order until their contracts declare them (C2/C3 should move each next to its spec and let the registry collect them).

## DEC-C1-2: ScenarioSupervisor id
- `Artifact.Identifier` had a hard-coded `@process_ids` map for `OrbitalDynamics.ScenarioSupervisor` (a domain name in the kernel). Replaced by a one-function module `OrbitalDynamics.ScenarioSupervisor` (orbital_core, foundation layer) with `id/0`; the atom still serves as the Task.Supervisor name. No encoded output changes.

## DEC-C1-3: generic engine modules moved vs left in the top package
- Moved to orbital_artifact (names unchanged until rename): `Contracts.Registry`, `Contracts.RegistryCapability`, `Schema.FileLint`, `Schema.JsonExport`. `JsonExport.bundle/3` now requires `:bundle_id`, `:bundle_title`, `:bundle_contract` opts (previously literals); `Schema.json_schema_bundle/0` supplies the same values, output identical.
- Left in orbital_dynamics for C2/C3: `Schema.JsonDocument` (370 lines; contains per-contract conditionals: planned_activity_type, trust boundary, accepted_planning_state import, realized activity provider, constraint report/environment/subsystem model limits, validation record registry; plus `Environment`/`SubsystemModel` capability calls) - generic skeleton (`build/3`, nested definitions, stable-id const) must be split from the conditional table, which becomes spec data. `Schema.Report` depends on `Optimizer.LocalSearchCertificate.ValidationEnvelope` (generic issue-fitting that lives in the optimizer namespace in core); move that envelope into the kernel first, then Report. `Contracts.CommonJsonSchema` mixes generic fragments (string_array, sha256, probability...) with domain ones (`provider_calendar_contention_overlap_pair*`); split in C2. `Contracts.Inference` is almost entirely a table of campaign/candidate/study shape rules; only `contract_name_from_opts/1` and the `schema_contract` lookup are generic; turn the rest into per-spec inference data in C2/C3.
## DEC-E3-1: Modules keep their file paths and namespaces; layers per new package mirror the old core layers
- Context: renames are applied later by R1/R2/R3. Options: re-home files under `lib/orbital/<pkg>/` now, or keep `lib/orbital_dynamics/...`.
- Choice: `git mv` to the same relative path in the new package (history follows, rename scripts stay simple). `layers.exs` of foundation/astro/events list the same path prefixes the old core used; the generated `lib/orbital/<pkg>.ex` stubs sit in a `orbital` prefix assigned to each package's lowest layer.
- Consequence: R-nodes move the files when they rename.
## DEC-E3-2: The OTP application (and ScenarioSupervisor) lives in orbital_astro; residual core has no application module
- Context: `ScenarioSupervisor` is needed by ScenarioRunner (astro), StudyRunner (planning) and the optimizer (core). All depend on astro, directly or transitively, so the app always starts.
- Consequence: `:propagator_backends` env keeps working (registry reads loaded applications' env).
## DEC-E3-3: events.demo mix task keeps its task name
- Mix task `Mix.Tasks.OrbitalDynamics.Events.Demo` moved to orbital_events unchanged; it is not in the renames map because the task name is a CLI contract.
## DEC-E3-4: The campaign environment table stays under `data/` (not priv) and is still addressed by `__DIR__`-relative path
- Context: AGENT_GUIDE prefers app_dir/priv for runtime reads. The path is compile-time (`Path.expand(..., __DIR__)`), pre-existing; moving to priv would change the recorded artifact path semantics further.
- Choice: moved `data/environment/` to orbital_astro as is; a follow-up can convert to priv + app_dir.

## DEC-E4b-1: ValidationEnvelope moved to the artifact kernel
- Context: C1 left `Schema.Report` in the top package because it needs `Optimizer.LocalSearchCertificate.ValidationEnvelope`. The module only fits issue lists under `JsonSafety` limits and depends only on `JsonSafety` and `PrimitiveValidation`.
- Choice: moved to `packages/orbital_artifact/lib/orbital_dynamics/artifact/validation_envelope.ex` as `OrbitalDynamics.Artifact.ValidationEnvelope` (rename map: `Orbital.Artifact.ValidationEnvelope`). Callers in optimization, `Schema.Report` and `ArtifactObservations.LocalSearchOptimizationCertificate` repointed.
- Consequence: `Schema.Report` no longer depends on the optimizer namespace for this; it can move to the kernel in a later node.

## DEC-E4b-2: orbital_optimization deps are artifact, astro, foundation
- Context: brief said `--deps orbital_astro`; moved code uses `Artifact.*` and `Arguments`/`Maneuver.ImpulsiveBurn` (foundation). Declared directly in mix.exs and packages.exs. Residual orbital_core does not depend on optimization; planning and dynamics do.

## DEC-E4b-3: no optimizer/search tests moved from the top package
- All four optimizer test files and the certificate fixture test in orbital_dynamics use `OrbitalDynamics.Schema`, `Validation`, `CampaignPlanner` or other top-package modules, so they stay. The three search tests (already in residual core) moved.

## DEC-E4c-1: model-validation records are registered by provider modules
- Context: `ModelValidation.Registry` hard-coded 15 records (astro, nx, events, orbit_data) and imported astro modules, so assurance could not stand alone.
- Choice: behaviour `OrbitalDynamics.ModelValidation.Provider` (`records/0`, optional `implementation_ids/0`, `output_ids/0`). Each owning package lists its provider under `:model_validation_providers` in its `application/0` env (same mechanism as B1's `:propagator_backends`). Providers: astro `Propagators.ValidationRecords` (force_model + scalar propagators; also supplies module => id from the propagator registry, so nx backends resolve), nx `Propagators.NxValidationRecords`, events `Events.ValidationRecords` (+ output ids), orbit_data `OrbitData.ValidationRecords`. Record content is unchanged.
- Consequence: `Registry.all/0` is empty without providers; records are only visible when their package is a loaded application. `Registry.propagator_ids/0` became `implementation_ids/0` and now also contains `AtmosphericDrag`; harmless for result sets.

## DEC-E4c-2: DependencyPolicy takes backends as data
- Context: it read `Propagators.Registry` (astro). Choice: `DependencyPolicy.build(%{"nx" => [...], "exla" => [...]})`; `Validation.dependency_policy/0` in orbital_dynamics supplies them. Output identical.

## DEC-E4c-3: RuntimeTelemetry goes to orbital_foundation, not orbital_bench
- Context: `Benchmark.Study` (orbital_dynamics, runtime code) calls it; orbital_bench is dev-only and cannot be a runtime dependency. Choice: `packages/orbital_foundation` (leaf, no deps; renames map `Orbital.Foundation.RuntimeTelemetry`). Move to bench together with `Benchmark` when that moves.

## DEC-E4c-4: workbench library_version reads orbital_astro
- `Application.spec(:orbital_core, :vsn)` replaced by `:orbital_astro` (all workspace versions are 0.1.0).
## DEC-C2-1: Spec design (types, options, generated functions)
- `OrbitalDynamics.Artifact.Spec` (orbital_artifact) per SPEC_GUIDE.md "Design". Specs implement `Artifact.Contract`, so the registry is unchanged; `contracts/0` adds `"spec_module"`, which `Schema.JsonDocument` uses to derive the schema. Extras beyond the brief: `required: :standalone`, `fragment: true`, `Spec.Group`, `const_message:`, `schema:`/`schema_keywords:` escape hatches (non-derivable JSON Schema keywords), lazy vocabulary sources `{M,f,args[,key]}`.
- Semantic checks run only when primitives pass. Issues are emitted in declaration order, not reversed. Messages follow the dominant old ones (`must be a binary`, `must be a map`, ...).

## DEC-C2-2: Old validators are replaced by recorded snapshots
- Equivalence compares the spec against `test/fixtures/equivalence/<contract>.json` (old outcomes over the corpus) so old code can be deleted. Recorded with `refactor/scripts/C2/record_snapshot.exs` (restores old module from git rev 3ea5b2d89). Tightening on mutations is allowed; real artifacts must stay valid.

## DEC-C2-3: Deliberate schema differences from pilot conversion
- accepted_planning_state.v1 / spacecraft_state_estimate.v1 / maneuver_execution_delta.v1: `$defs` entries and the standalone row schemas are now the full derived row schema (were coarse top-level types); embedded row `source` is an object only (was string|object, while the validator already required a map); embedded `schema_contract` property carries its description; bare `source`/`quality` no longer say `additionalProperties: true` in maneuver delta items.
- campaign_plan.v1: `timeline_activity_precondition_summaries` is `"type": "array"` (was `"object"`, a FieldTypeHints default contradicting the artifact and the validator). contact_allocation_report.v1: no difference.
- Schema files regenerated.

## DEC-C2-4: contact_allocation_report.v1 and campaign_plan.v1 keep a validator bridge
- Their 1800+/2100+ line hand validators mix primitive and semantic checks and are shared with sibling contracts; `semantic_checks/2` delegates to them (SPEC_GUIDE "Bridging"). Registry, schema and harness are on the spec. Schema-side hand modules (row schemas, property routers/dispatch, providers, field hints) stay because sibling contracts share them. Their specs live in orbital_dynamics (not beside the producer in orbital_planning) because the bridge calls top-package validators; move them when the bridge is removed.

## DEC-C2-5: formatter
- orbital_artifact exports `locals_without_parens` for the DSL; packages declaring specs add `import_deps: [:orbital_artifact]` to `.formatter.exs`. Zero-arity macros keep their parentheses (`schema_contract_field()`).

## DEC-C2-6: message wording and two edited campaign tests
- Spec string errors read `must be a string` (the majority wording in campaign tests; accepted-state tests never asserted on it), `must be a non-empty string` for pattern `\S`/`min: 1`.
- Two tests in `campaign_plan_activity_cadence_contracts_test.exs` / `campaign_plan_activity_source_window_contracts_test.exs` expected `must be a map` for a *deleted* `cadence_import`/`source_window` on `candidate_activities[0]`; the shared `Activities` row spec reports `is required` (as every other activity surface already did). Expectations changed accordingly (malformed values still `must be a map`).

## DEC-E5-1: Manifest sections are registered modules (`Study.Manifest.Section`)
- Context: `candidate_refresh` was woven through the manifest loader (scenarios, metadata) and through the ground-station and target catalog parsers.
- Choice: behaviour `Study.Manifest.Section` (`key/0`, `scenarios/2`, `metadata/1`, optional `ground_stations/1`, `targets/1`), read by `Study.Manifest.Sections` from `:study_manifest_sections` of every loaded app. `OrbitalDynamics.CandidateRefresh.ManifestSection` (+ `PlanningState`, `RunInputSources`, `Catalogs`) lives in orbital_dynamics and is registered in its mix.exs env. Catalog parsers keep explicit lists and call sections only as a fallback. Manifest JSON, metadata and error order are unchanged.
- Consequence: without orbital_dynamics loaded a manifest containing `candidate_refresh` is silently ignored (the key is not a core key), as for any unknown key.

## DEC-E5-2: StudyResultArtifact extensions (`StudyResultArtifact.Extension`)
- Context: the artifact builder called CampaignPlanner, CandidateRefresh, Constraints.ArtifactMetric and the central Schema, all in orbital_dynamics.
- Choice: behaviour with `contribute/4` (stages `:primary`, run right after the base artifact; `:evaluation`, after execution report and rankings, where constraints are evaluated as before) and `validate_artifact/2` (used by `resume_check`), registered under `:study_result_artifact_extensions`. `OrbitalDynamics.StudyResultArtifact.DynamicsExtension` provides them. Artifact content unchanged. `encode_value/1` became public (`@doc false`) for the extension.
- Consequence: building an artifact without orbital_dynamics skips those sections; `resume_check` raises without a validator.

## DEC-E5-3: studies keep a transitional orbital_planning edge; ManeuverReview still called directly
- `MissionPlan`/manifest activity inputs use planning's Activity and ResourceSummary, and the artifact uses `ManeuverReview`. F7 must decide where those go. packages.exs lists `orbital_optimization` as a studies dep (Search.Grid/MonteCarlo).

## DEC-E5-4: tests that need the central Schema / Nx stay in orbital_dynamics
- study_checkpoint_test (Schema), study_runner_test, study_result_artifact_test, manifest_test, golden tests, and the manifest.lint task test (needs the Nx propagators) were not moved.
## DEC-C3-1: catalogue registration by application env, aggregate resolver in orbital_artifact
- `Artifact.Catalog` behaviour callback is `contract_modules/0` (the contract modules a package owns: specs, `Spec.Group`s, legacy contract modules), not `specs/0`, because legacy modules coexist with specs until C5. Optional callback `infer/2` lets a catalogue recognise wrapped artifacts (used by `Contracts.CentralCatalog` for the old `Inference` rules).
- Registered under `:artifact_catalogs` in each package's `mix.exs` (same pattern as `:model_validation_providers`). The aggregate (`fetch/1`, `contracts/0`, `validate/2`, `infer/2`) reads every loaded application and caches the name index in `:persistent_term` keyed by the catalogue list; duplicate names raise on index build (was a compile-time raise).
- `catalog:` stays as a test-only override of the Spec DSL; the default is the aggregate. Pilot specs no longer set it.
- `Schema` no longer snapshots contracts at compile time (`@contracts`): it reads `RegistryCatalog.contracts()` at runtime so lower packages' catalogues are visible.
- Optimizer (orbital_optimization) and planning (orbital_planning) contract modules moved from the central list to their own catalogues; `AcceptedStateContract` to `OrbitData.ArtifactCatalog`.
- `Artifact.TestHelpers` lives in orbital_artifact's lib (no ExUnit dependency; raises `InvalidArtifact`) so every package can import it without sharing test/support.
- A nested contract name no registered catalogue knows still validates as no issues (as before).

## DEC-R1-1: mix task names after the rename barrier
- Tasks defined in the R1 packages dropped the `orbital_dynamics.` prefix (module `Mix.Tasks.OrbitalDynamics.X` -> `Mix.Tasks.Orbital.X`, files `orbital.<area>.<task>.ex`); the area/task part is unchanged except `manifest.lint`, which joins the study tasks. Tasks that stay in orbital_dynamics (schema.*, study.run/demo/benchmark, campaign.*, manifest.reference/schema.export, benchmark, capabilities, events.verify, test.shard, policy.export) keep their names until R3.
  | old | new |
  |---|---|
  | orbital_dynamics.events.demo | orbital.events.demo |
  | orbital_dynamics.manifest.lint | orbital.study.lint |
  | orbital_dynamics.study.report | orbital.study.report |
  | orbital_dynamics.mission.{assessment, attitude, benchmark, check_baseline, checkpoint, explain, maintenance_benchmark, operations, predict_state, resolution, revision, run, scaling, sweep, validate, verify, verify_wheels, wheels, workload} | orbital.mission.<same> |
- Script: refactor/scripts/R1/rename_tasks.py. The `orbital_dynamics.manifest.lint` test stays in orbital_dynamics (file renamed to `orbital.study.lint_test.exs`, module name unchanged).

## DEC-R1-2: identity "keep" mappings for dynamics/planning modules under renamed prefixes
- Four modules in orbital_dynamics/orbital_planning sit under renamed prefixes (`StudyResultArtifact.DynamicsExtension`, `Study.ManifestTest`, `ResultSet.ReportTest`, `MissionAnalysis.Scheduling.CommandDeliveryTest`). `refactor/renames/keep.exs` maps them to themselves (longest prefix wins) so R1 leaves them alone. Their `OrbitalDynamics.*` names go in R2/R3 or when they move.
- New map entries for test modules, mix tasks and `IndependentPlanFixture`; the plan's rule `OrbitalDynamics.X -> Orbital.<Pkg>.X` where the existing entries of a package drop a leading `Optimizer.` / `Propagators.` (PropagatorsNx, Optimization) keeps their test modules consistent.

## DEC-R1-3: module names in prose strings are left alone
- `mix orbital.rename` flags 461 strings. Error messages in lib (scenario.ex, study.ex, planning activity.ex) are not renamed by the tool either; artifact/evidence prose and checked-in JSON (reference_fixtures "evidence", external_truth, study_results/*.json `ScenarioSupervisor` and `created_by`, mission_analysis docs observation JSON) are left unchanged so artifact content, hashes and the oracle corpus do not change. They are stale text, not behaviour. Listed by `refactor/scripts/R1/check_old_names.py --strings`.
- Exception: task names inside artifact text (`orbital_dynamics.manifest.lint` in the study manifest schema/field reference, validation reference fixtures) were rewritten consistently with their lib sources; declared in oracle_expected.md.

## DEC-R1-4: layers.exs rewritten from file moves
- The tool does not rename layer path prefixes. `refactor/scripts/R1/rewrite_layers.py` assigns each old file its layer and writes the highest new directories whose whole subtree belongs to that layer; the bare `"orbital"` catch-all entries (placeholder root modules) are dropped. `orbital.layers` namespace detection now also understands `lib/orbital/<pkg>/<namespace>`; a layer may set `namespace_cycles: false` (BUG-R1-1).

## DEC-C4-1: closure definition and exceptions
- `refactor/scripts/C4/contract_closure.py` walks the file-level `mix xref graph` of orbital_dynamics from the validator files named in each artifact's `validate_contract/3` clause (or its Spec file). "Campaign" = the `:campaign` layer paths (minus the `contract_registry` behaviour) plus campaign-owned contract entry files and files named `campaign_*`, `candidate_refresh_*`, `cadence_*`, `operator_review_*`, `operational_readiness_*`, `timeline_feedback_*`, `recommendation_risk_*`.
- Subject package: planning = `planning_produced_artifacts.txt`; core = owner file's lowest package is `core`; the four artifacts the owner file puts at `planning` but that only campaign code produces (cadence_import_manifest, execution_report, operator_review_package, realized_activity) are campaign-owned. Producer grep is printed as evidence only (lower packages mention names they merely accept).
- Exception 1: edges into `*_registry_contracts.ex` files are data lookups (`contracts/0`, required_fields), not expanded, because a registry file holds the clauses of all its siblings. Two mixed registries are still read by planning/core validators: `optimization_registry_contracts.ex` (also holds constraint_report, branch_comparison_report) and `timeline_feedback_state_registry_contracts.ex` (also holds timeline_feedback_report). C5 dissolves them per artifact.
- Exception 2: the 8 targets without a clause in orbital_dynamics (accepted_planning_state, activity_template, downlink_link_budget, local_search_optimization_certificate, maneuver_execution_delta, resource_state_trace, spacecraft_state_estimate, study_manifest) live in lower packages and cannot reach campaign by construction.

## DEC-C4-2: how each campaign edge was cut
- Generic halves stay under contracts/: `ChangeFieldContracts`, `SourceWindowLineageContracts` (from `CandidateDiffContracts`, which keeps the campaign report/row checks and `CandidateRefresh.model_limits`), `BranchComparisonRowContracts` (from `BranchComparisonReportContracts`), `ScopedContextFieldContracts` (was `CandidateRefreshScopedContextContracts`), `ReconciliationRowContracts` (was `TimelineFeedbackRowContracts`), `ContactIntentRoutingContracts` (was `CandidateRefreshContactIntentRoutingContracts`).
- Campaign halves: `CampaignDecisionSupportValidation` (branch comparison, constraint, objective tradeoff/satisfaction, score term), `CampaignObjectiveReportContracts` (from `OptimizerObjectiveContracts`, which keeps the ranking comparison), `TimelineFeedbackReportValidation` (from `TimelineArtifactValidation`; it embeds the operator review package), `TimelineFeedbackCapabilityContext` (from `TimelineCapabilityContext`).
- Vocabulary: `TimelineFeedback.capabilities()` report statuses, match strategies, protection decisions, realized statuses and known limits moved to `OrbitalDynamics.Timeline.FeedbackVocabulary` in orbital_planning (TimelineFeedback reads them from there; its capabilities output is unchanged). Feedback kinds / cadence import statuses are read from `Timeline.capabilities()`.
- Embedded campaign artifact: authority_context's `source_recommendation` is validated through the catalogue (`Orbital.Artifact.Catalog.validate_embedded/4`, new in orbital_artifact; resolves `"strategy_recommendation.v1"` at validation time) instead of `CampaignArtifactValidation`. The embedded `operator_review_package` of timeline_feedback_report is now reached only from the campaign half.
- Not done as catalogue references: the `PolicyValidation -> AuthorityContextContracts`, `HandoffFieldContracts`, `ActivityContextContracts`, `BranchEventContracts`, `QualityGateHandoffContracts` chains turned out to reach campaign only through the helpers above; after the splits the script proves they do not, so they were left whole.

## DEC-C5c-1: spec `model_limits` export `const`, producer-referenced assumptions
- Context: the old exported schemas listed `model_limits` as an array of enum items only. A spec that declares `model_limits` equal to the producer's list (`const: {:source, ...}`, the SPEC_GUIDE way) also exports `"const": [...]`.
- Choice: accept the added `const` (it states what the validator already enforced: the field must equal the producer's `known_limits`) rather than hide it. Same for per-field `const` on `assumptions` entries that the old validator compared with the producer (resolved from the producer, not copied). Schema files are regenerated and every such diff is listed in oracle_expected.md (C5c entry).
- Consequence: `Spec.Types.resolve_const/1` accepts `{:source, {m, f, a, key}}` (the form `model_limits/1` builds). Producers expose a public function for values that were private (`ContactFilter.capability_assumptions/0`, `CommandWindow.no_review_actions/0`).

## DEC-C5c-2: shared policy/activity fragments live in orbital_planning
- The policy/activity fragments of the contact_allocation_report pilot (`ActivityContext`, `PolicyDecision`, `ApprovalRequirements`, `ApprovalRuleMatches`, `AuthorityContext`, `AuthorityContextEvaluation`, `Escalations`, `Provenance`) moved to `OrbitalDynamics.Communications.SpecFragments.*` (packages/orbital_planning/lib/orbital_dynamics/communications/spec_fragments/) and every C5c spec nests them. C5b (policy/activity) may replace them with its own fragments; C6 should dedupe.

## DEC-C5c-3: `source` of the provider-counteroffer artifacts is a string
- The exported schemas typed `source` as `"object"` (a global `FieldTypeHints` default) while the old validator required a binary and every artifact holds a string (`"station_calendar_report.affected_contacts"`). The spec types it `:string`; the schema files of the four provider_counteroffer artifacts now say `"type": "string"` (listed in oracle_expected.md C5c entry).

## DEC-C5c-4: orbital_planning layer opts out of namespace cycles
- Contract helpers moved down from orbital_dynamics (`OrbitalDynamics.Contracts.*`) and the specs (`OrbitalDynamics.Communications.*`) reference each other, so `communications <-> contracts` forms a namespace cycle in the `ops_planning` layer. Used the existing `namespace_cycles: false` option (as orbital_mission_analysis does; BUG-R1-1). Resolves when R3 renames the namespaces and C6 folds helpers into the specs' packages.
## DEC-C5a-1: lazy `schema_keywords` for conditions that depend on a runtime registry
- `Orbital.Artifact.Spec` accepts `schema_keywords: {Module, :fun, args}` besides a static list; the function is called each time the schema is built (`Spec.JsonSchema`). Used where the old exporter added `allOf` conditions from code: `validation_record.v1` (`Orbital.Assurance.ModelValidation.RecordConditions`, filled by the model-validation providers of every loaded package) and the two environment capabilities (`Orbital.Astro.Environment.KnownLimitConditions`). The `JsonDocument` branches for them are deleted. Static keywords stay compile-time data.
- Also fixed: `vector(n)` raised on an improper list (reported as a whole-artifact failure); it now reports the field.

## DEC-C5a-2: exported types the old schemas got wrong are corrected, not copied
The generator reads the exported schema, which was typed by the global `FieldTypeHints` default (`object`) for fields the validator always checked as something else. Each is corrected in the spec (so the schema file changes, declared in oracle_expected.md):
- `validation_record.v1`: `implementation`, `covered_regime` are strings (object before).
- `backend_acceptance_policy.v1`: `benchmark_reference_cases` is a list; `reference_backend.tier` (required) and `validation_basis` are declared.
- `manifest_field_reference.v1`: `reference_mode` is the string `study_manifest_schema_field_reference`; `top_level_required`, `activation_sections` are string lists; `lint_command` a string; the two policy versions integers. `schema_contract` is the documented manifest contract (`study_manifest.v1`), because the real artifact carries that value and the old validator never compared it; the schema advertised `manifest_field_reference.v1`, which no real artifact satisfied.
- `study_manifest_lint.v1`: `schema_id`, `manifest_schema_id` are URI strings (the schema said stable ID; the producer emits `https://...`); `outputs` is a string list; `supported` and `manifest` are declared objects.
- `study_benchmark.v1`: `results` is a list of declared row objects (object before); `benchmark_options` declared.
- `capability_catalog.v1`: `validation.schema` declared (the old validator checked it as an untyped map).
- `schema_validation_report.v1` / `_batch_report.v1`: `status`/`validation_mode` enums, issue rows carry the optional `remediation`, `schema_contract`, `artifact_path` the old validator typed; the batch's embedded report is the report spec (no `$id`/`$schema`/`x-orbital-dynamics` wrapper copy).
- `validation_safety_case_summary.v1`: evidence rows declare the four optional count/id maps the old validator typed. `model_acceptance_report.v1`: `records` / `rows[].validation_record` are the full record spec (required fields; the old exported schema listed none).
- `result_artifact.v1`: `execution_report` is validated through its own contract (`contract("execution_report.v1")`, `$defs` keep the schema); payload-metric counts carry `minimum: 0`.

## DEC-C5a-3: `model_limits` / `known_limits` are exported as `const`
- Specs declare the producer's list as the exact value (`const: {:source, ...}`), as the C2 pilots do. The schema files of pareto_frontier_report, ranking_comparison_report, monte_carlo_reproducibility_report (`known_limits`, `model_limits`) and their parents' `$defs` gain the `const`; the validators already enforced equality.

## DEC-C5a-4: local_search_optimization_certificate.v1 is bridged; cascade behaviour of its public tests
- The 1,588-line replay checker (`LocalSearchCertificate.ContractChecks`: content identities, enumeration order, score arithmetic, evidence registry) stays and is called from `Spec.semantic_checks/2`; the spec derives the shape, enumerations and closed objects, and keeps `fit_report/2`. Because semantic checks run only after the shape passes, a certificate with a malformed leaf is reported at that leaf (or below it), and the `$.id` / nested-identity errors the old validator also reported for the same mutation are no longer emitted. `optimizer_local_search_certificate_test.exs` was adapted accordingly (helpers accept a descendant path; the `$.id` expectation is waived when a shape error exists; routed reports are compared as bounded envelopes; atom-only keys are reported as missing required fields). `ContractChecks` itself is still asserted directly with the old expectations.

## DEC-C5a-5: `study_checkpoint.v1` is a new contract; registry-size constants move by one
- `Orbital.Studies.CheckpointSpec` describes the checkpoint document `Orbital.Studies.Checkpoint` writes (identity, completed scenario payload entries, content hash); it checks the declared count, unique scenario indexes and that every entry is declared by the identity's scenario manifest. Hash and payload verification stay with the Checkpoint module (they need the study).
- Registering it raises the contract count from 128 to 129: `capability_catalog_artifacts.ex`, `schema_compatibility_artifacts.ex` (reference fixtures) and the tests that assert the counts (capabilities, validation policy, core policy, schema compatibility fixture, local search capability) are updated. New schema file `schemas/study_checkpoint.v1.schema.json`.

## DEC-C5a-6: `study_manifest.v1` stays schema-only
- Its JSON Schema is composed in code (`Schema.StudyManifest.SchemaDocument`) from `Orbital.Studies.Manifest.Sections` extensions (the `candidate_refresh` section is contributed by orbital_dynamics) and activity input schemas, is marked `executable_contract: false`, and `Orbital.Studies.Manifest.from_map/1` is its validator. A static spec in orbital_studies would either drop the extension sections from the exported schema or, once registered, make `schema.export --all` overwrite `schemas/study_manifest.v1.schema.json` with a different document than `manifest.schema.export` writes. Left for the F-nodes that move manifest sections (follow-up listed in the C5a report).

## DEC-C5a-7: embedded spec contracts export their derived schema
- `Schema.EmbeddedContractJsonSchema.build/2` returns the spec's inline schema when the registry entry carries `spec_module`, so contracts that embed a converted artifact through the legacy builder (campaign_strategy.v3 embeds pareto_frontier_report) show the spec shape instead of a router-built copy.

## DEC-C5a-8: semantic checks that stay on top of null-tolerant optionals
- `result_artifact.v1`: a trajectory that carries `final_radius_km`, `final_speed_km_s`, `semi_major_axis_km`, `eccentricity` or `node` must hold a number/string (`null` is rejected, as before) and atom-key aliases of those keys are rejected; both are semantic checks because the derived optional fields accept null.

## DEC-C5a-9: shared validator stubs left for C6
- `ValidationArtifactValidation`, `SchemaOperationsValidation` (optional-embedding helpers, now through `Catalog.validate_embedded/4`), `ValidationRecordContracts.validate_embedded/3`, `ValidationAcceptanceReportContracts.safety_case_count_fields/0`, `ValidationPolicyContracts.level_names/0` and `DecisionSupportValidation.validate_{ranking_comparison,pareto_frontier}_report/3` remain only because campaign/candidate-refresh code (other C5 batches) still calls them.
## DEC-BF1-1: `Encoding.stringify_keys/2` options instead of per-module copies
- A2 merged the private `stringify_keys` copies into one that maps `:null` to `nil` and atom values to strings. Two callers relied on the old pass-through, so `Encoding.stringify_keys/2` takes `preserve_null: true` (keep `nil`/`:null`; for outputs that JsonSafety validates, which accepts `:null` but not `nil`) and `keys_only: true` (convert keys only). `stringify_keys/1` is unchanged. This supersedes the "maneuver_review returns nil" widening in DEC-A2-2.

## DEC-BF1-2: ResourceSummary rejects atom `trust_boundary` / `source_quality` again
- The old tests were right: provenance classification fields are caller-declared strings, and an atom there (`:operator`) is most likely a mistake that previously raised. `from_map!` now calls `stringify_keys(keys_only: true)`, so the existing "must be a non-empty string" / "must be a string" checks fire as before. Atom values elsewhere in a summary are unchanged from the old behaviour (they were never converted).

## DEC-BF1-3: OrbitData export accepts the schema-derived error for mistyped time scales
- `export_ccsds_opm/oem` validate `accepted_planning_state.v1` first; since C2 the spec requires `epoch.time_scale` to be a string, so mistyped values (nil, number, atom, list, invalid UTF-8) now yield `{:invalid_accepted_planning_state, report}` with the path and "must be a string". Well-typed but unsupported scales still yield `{:invalid_field, "epoch.time_scale"}`. A spec `message:` cannot change the error tag, the report is at least as specific, and re-ordering the checks would make the export inspect unvalidated artifacts. The test now asserts both contracts.
## DEC-D1-1: layout of the lineage engine and the family declarations
- Context: PLAN asks for "one declaration table per stage" so stage migrations are file-disjoint.
- Choice: the engine is `orbital_lineage` (`Orbital.Lineage.{Collect, Summary, Aggregate, Project, Flags, Provenance, Risk, Context, Rows, Branch, Profile}`) and names no family or campaign term. The campaign layer (orbital_dynamics, later `orbital_campaign_evidence`) holds, per stage, one registry module `OrbitalDynamics.CampaignEvidence.Families.<Stage>` (family atom -> declaration module, the stage's public API) and, per family and stage, one declaration module `Families.<Family>.<Stage>` (`declaration/0` or `spec/0` plus the hook functions that declaration names). A stage migration therefore touches its registry plus `families/<family>/<stage>.ex` files only.
- Consequence: D2 agents add a registry line and one file per family; they never edit another stage's files. Registries exist for collect, summary, provenance, risk, risk_context and handoff_rows; review_rows and branches have no registry yet (their callers use the family module directly; D2f / D3a add a registry when they declare more families).

## DEC-D1-2: one tuple order, one encoding, one trust-boundary placement
- Entries are `{path, report}` everywhere (the candidate-refresh order); the planner collection (`{report, path}` before) was switched and its consumers for the two pilot families updated.
- Reports are encoded with `Orbital.Artifact.Encoding.encode_value/1` only. The old `:maps` / `:lists` / `:string_keys` encodings differed only for keyword lists, tuples and `Date` structs inside reports, none of which occur in collected reports.
- A report found inside a wrapping artifact inherits the artifact's trust boundary as `provenance.trust_boundary` (the candidate-refresh policy, `ResultArtifactTrustBoundary.inherit/2`, kept as the profile's policy). The planner side used to put it at the top level of the report; every planner reader of these two families reads `trust_boundary || provenance.trust_boundary`, so the placement change is not visible in the oracle corpus.

## DEC-D1-3: hooks stay as code, declared by reference
- Where a family's logic is genuinely irregular (the readers of one report's values, correlation of counts and ids, pressure thresholds, relay data path rules) the declaration names a function (`{field, kind, &Reader.fun/1}`, `{:fun, fun}`, `{:acc, fun}`, `{:merge, fun}`). The hook is a plain function of the family module, called directly, never threaded through a callbacks keyword list.
- Pilot hooks that were moved, not shrunk: `Families.ContactAllocation.Summary.*` (readers and correlations, 3.3K lines), `Families.LinkCapacity.Summary.Report`, the review-row builders of `Families.*.ReviewRows`, `Families.ContactAllocation.SummaryReviewRows`. Their further decomposition belongs to D2b (readers) and D2f (review rows).

## DEC-D1-4: unification of flag evaluation
- The replay-summary pressure checks were chains of `or` over fields. They are `Orbital.Lineage.Flags` rules now (`Enum.any?` over conditions). For well-formed summaries the result is identical; a malformed value used to raise at the first check reached and now yields a flag value without raising. No test relies on the raise.

## DEC-C5d-1: list-valued report fields typed as arrays (schema bug found by the harness)
- `resource_filter_report.v1.invalid_resource_summary_inputs` and `resource_projection_report.v1.invalid_activity_inputs` were exported as `"type": "object"` (a `FieldTypeHints` default by field name) while every producer emits a list. The first derived spec rejected the real artifacts. The specs declare `list_of(:map)`; the exported schemas now say `array` of `object`. Parent `$defs` (campaign_plan, campaign_repair, candidate_refresh, resource_filter_summary, resource_projection_flow_summary, bundle) follow.
- Fields that used `:json_term` plus a hand-written array schema (`projected_resources`, `invalid_resource_summary_inputs` of the summary, `source_station_calendar_overlaps`, `timeline_integrity_issues`) are `list_of(:map)`; the exported `items` lose the redundant `additionalProperties: true` (default, same meaning).

## DEC-C5d-2: bridges and moved validator closure (resource family)
- The old resource validators are entangled with the policy/approval/authority row validators (`PolicyValidation`, `ApprovalRequirementContracts`, ...). 45 files of that closure (`refactor/scripts/C5d/closure.py`) moved unchanged to orbital_planning under the same relative path and module names; planning's `layers.exs` lists `orbital_dynamics/contracts` in `ops_planning`. The resource specs bridge to the validators through `semantic_checks/2` (filter report/summary, projection report/flow summary, resource_summary, resource_state_trace); subsystem_model_capability is converted fully (the producer's drift check is a plain function).
- Equivalence needs real base artifacts: `study_results` holds no resource_state_trace, so `extract_trace_fixture.exs` builds five from the producer; the sampled base artifacts live in orbital_planning's test fixtures (`resource_artifacts.json`) with the old validators' recorded outcomes.
- Equivalence: 0 unexpected differences. `new_stricter` on mutations only (type checks of fields the old validators left to the schema, e.g. array element types); never on a base artifact.
- Exported schema: `subsystem_model_capability.v1` keeps its per-id `allOf` known-limit conditions as a static `schema_keywords` copy (the keyword map cannot be lazy yet); a planning test pins it to `SubsystemModel.capabilities/0`.
- Message change (DEC-C5d-1): `resource_projection_report.v1` `$.source` type errors now read `must be a string` (the spec's wording) instead of `must be a binary`; `communications_report_fixtures_test.exs` expectation adjusted.
- Duplicate type errors (DEC-C5d-1): the old `resource_filter_report.v1` validator reported a wrong-typed `suppressed_candidate_ids_by_resource_*` map twice (`must be a map` from two checks); the spec reports it once (SPEC_GUIDE error format). `resource_filter_test.exs` expects one.
## DEC-D2e-1: one feedback normalization, declared as section kinds
- Context: CP `OperationalFeedbackNormalization` (594 lines, callbacks keyword list) and CR `OperationalFeedback.Normalization` (736 lines) normalized the same 17 feedback sections with the same token lists.
- Choice: `OrbitalDynamics.CampaignEvidence.Feedback.Normalization` declares `{section, kind}` (`:factor :nonnegative :string :string_list :object :uncertainty :margin :availability`) plus alias tables and the availability tokens as data; one entry function per kind. Hooks are plain functions; no callbacks.
- Where the two sides differed, the planner behaviour wins (it was the richer one): margin aliases include temperature bounds and derive `thermal_margin_c`; every margin number is coerced to a float or dropped; normalized numbers are floats (`Encoding.numeric_or_nil`). Keys are accepted by `Encoding.stable_id?` and stored with `Encoding.key_string`.
- Consequence: `Normalization.normalize/1` (planner shape, all sections present) and `normalize_explicit/1` (refresh shape: non-empty sections + trust_boundary/provenance). The `normalize_operational_feedback` callback and the `*normalization_callbacks` keyword lists are gone from the planner.

## DEC-D2e-2: validation keeps two wordings behind a profile
- Context: planner and refresh both report invalid feedback input (sections, realized-activity rows), with the same field lists and identity paths, but they word two reasons differently and the tests of both sides pin their wording (`value_must_be_between_0_and_1` + `invalid_feedback_value` vs `entry_must_be_unit_interval_number` + `invalid_feedback_shape`; `entry_must_be_number` vs `entry_must_be_unit_interval_number` for a non-number; refresh skips number checks for entries with an invalid key).
- Choice: `Feedback.Validation` has one implementation; `:planner | :refresh` selects the wording (table in its moduledoc). Unifying the wording is a content change to artifacts and tests; not done here.
- Follow-up: pick one wording in a declared change and drop the profile.

## DEC-C5b-1: bridged validators, leaf modules moved down
- All 24 C5b artifacts are specs in orbital_planning whose `semantic_checks/2` calls the hand-written leaf validator (SPEC_GUIDE "Bridging"): the 54 `contracts/*` files in the leaf closure (`refactor/scripts/C5b/leaf_closure.py`) were `git mv`ed unchanged to orbital_planning. The wrappers (`TimelineArtifactValidation`, `PolicyValidation`, `DecisionSupportValidation`, `ActivityArtifactValidation`) stay in orbital_dynamics (campaign validators call them) and read required fields from `Orbital.Artifact.Catalog` instead of the deleted registry entries. `OperationalTimelineValidation.required_fields`, `PlannedActivityContracts.validate_semantics/3` and `ActivityTemplateCatalog.ContractChecks.validate/4` lost their registry argument. planning `layers.exs` gained `contracts`, `artifact_fragments`, `artifact_specs`, `catalog` layers (bridged specs call upward into the validators; separate layers avoid the namespace cycle).
- Fragments shared by several specs (activity context, protection decision, rule matches, diff rows, transition detail, ...) are promoted to `OrbitalDynamics.Planning.ArtifactFragments.*` (`dedupe.py`); inline `source_window` objects use one shared fragment.

## DEC-C5b-2: schema bugs found by the equivalence harness
- `maneuver_review_report.v1`: `source` is a string (validator and real artifacts), the schema said object (FieldTypeHints default). `timeline_preservation_status.v1`: `protection_category`, `protection_decision`, `protection_reason` are strings, schema said object. Spec and schema follow the validator.
- `timeline_activity_state.v1`: the embedded `rows[].planned_activity` / `realized_activity` advertised the full nested required lists, which the old validator never checked and real artifacts do not meet; the spec requires only `id`.
- `activity_template.v1`: boolean schema `true` for `precondition_hints[].value` exported as `{}` (same meaning).
- Every spec-derived schema gains `description` on `schema_contract` ("Stable executable contract identifier"), as the C2 pilots.
- Equivalence: 0 unexpected differences (mutation tightening allowed, every real artifact keeps its verdict) for all 24; two artifacts (authority_context, timeline_revision) only have malformed base artifacts in study_results, so their coverage is the mutation corpus of a rejected base (follow-up: add valid fixtures).
## DEC-C5e-1: schema type corrections found by the equivalence harness
- The exported schemas typed `accepted_state_quality_level`, `state_quality_status` (freshness_report.v1), `invalidated_reason` (invalidated_candidate.v1) and `invalid_resource_summary_inputs` (embedded resource_filter_report in candidate_refresh.v1) as `object` through global `FieldTypeHints` defaults, while the artifacts hold strings / a list. The spec types follow the data; schemas regenerated. `resource_filter_report.v1`'s own schema still carries the wrong `object` type for `invalid_resource_summary_inputs` (not in C5e; its owner converts it).
- `candidate_refresh.v1` `$defs/candidate_activity.v1` is now the real candidate_activity schema instead of a reduced legacy rebuild (consequence of spec-backed nested contracts).

## DEC-C5e-2: catalogue and spec placement
- The 15 specs are registered in `Contracts.CentralCatalog` (no new campaign catalogue: C6/D4 decide when the campaign package splits). Module names follow the producers (`OrbitalDynamics.CandidateRefresh.*Spec` (12), `OrbitalDynamics.CampaignPlanner.{PlanDelta,RealizedActivity,RealizedStateSnapshot}Spec`) but the files live under `lib/orbital_dynamics/contracts/<name>_spec/` like the C2 pilots: while a spec bridges to hand validators in the contracts layer, a file in the campaign layer would be an upward dependency (`mix orbital.layers` fails). Move them beside the producers when the bridges are gone.
- `candidate_refresh.v1`'s per-report `provenance.source_reports` schema (1.2 MB) is data in `candidate_refresh_spec/source_reports.schema.json`, loaded at compile time; D2a replaces it with a derived declaration when it rewrites those producers.
- Old validators shared with unconverted embedders (campaign repair) keep their full entry points; the specs call new semantic-only entry points (`*_semantics`) that hold only cross-field checks.
## DEC-D2a-1: one family per report kind; planner-only families
- A report kind (candidate diff, candidate rejection, freshness, refresh budget, resource projection, resource filter, ...) is one family with its own `Families.<Family>.Collect`, even where the old module held two kinds. A family may declare only a `planner` part (`operator_review_package`, `cadence_import_manifest`, `quality_gate_summary`, `operational_readiness_gate_summary`, `contact_intent_summary`, `provider_counteroffer_{plan_impact,import_readiness}`, `timeline_preservation_{report,status}`) or only a `refresh` part. This keeps the planner's per-kind key lists and orderings data instead of per-module code.

## DEC-D2a-2: collect engine extensions
- `Orbital.Lineage.Collect` gained, generically: direct key groups, a predicate language (`:list :contract :present :keys :all`), `:as_summary` rules, `:also` sources with their own inherit policy, review `row:` / `defaults {:fun}` / `report.rows|counts|extra`, `matching_rows/3`, `embedded_reports/2`, `with_provenance/2`, public `planner_artifacts/3`, and planner `self / suffix / transform / keep / inherit` options. Unit tests in `collect_test.exs`.
- Review defaults follow `||` (first truthy value, else the last), as the old row builders did, so `false` survives a single-source default.

## DEC-D2a-3: `CampaignPlanner.SourceEntries` keeps the `{report, path}` order for planner consumers
- The registry returns `{path, report}` (DEC-D1-2). The planner's pressure rows, branch sources and the operational feedback sources (D2e's files) still destructure `{report, source_path}`; flipping them would edit the pressure-row modules (D2d / D3a) and the feedback files (D2e) in parallel. `SourceEntries` (about 80 lines) is the one place that swaps the order; the `*SourceReports` modules keep their public functions as one-line calls into the registry. D3c1 removes `SourceEntries` when its consumers take `{path, report}`; the top-level `trust_boundary` helper `SourceEntries.inherit/2` is used by the feedback files only.
- Feedback files (`prior_activity_context`, `strategy_prior_plan_candidates`, `operational_feedback_sources`, `activity_source_rows*`, `direct_operational_feedback`, `maneuver_review_result_artifact_rows`, `branch_refresh_source_inputs`) changed only their alias and the calls of the deleted `Collection` (`Collection.` -> `SourceEntries.`).

## DEC-D2a-4: moved hooks
- `Families.QualityGate.Summaries`, `Families.ProviderCounteroffer.Summaries`, `Families.StationReservation.HoldSummary` (1.1K lines) are summary-to-report conversions moved from `candidate_refresh/source_reports/`; they are hooks named by `{:fun, ...}` rules and belong with the summary readers D2b handles.

## DEC-D2b-1: one summary registry entry per family, declared in `Families.Summary`
- `Families.Summary` replaces the 60-file `SourceReportSummary.InputProvenance` tree (definitions, report sources, collection functions, deduplication): one table `family => {summary key, :plain | :deduplicated, declaration module | legacy summarizer}`, `input_provenance/1` (the callers' `&InputProvenance.build/1`) and `report_input_summary/2`. The deduplication of result artifact reports shadowed by a direct mission state report is a private part of the registry (campaign vocabulary: `mission_state.` paths, `branch_` trust boundaries). The old per-group `mode` quirk is kept: the objective/resource group always deduplicated, so those families are `:deduplicated`.
- Families not yet declared keep a `&Legacy.X.report_input_summary/1` entry (a transitional capture); a declared family is a module with `declaration/0`.

## DEC-D2b-2: engine additions are generic (`orbital_lineage`)
- `Aggregate.fields/2` readers may be `"key"`, `{:token, key}`, `{:rows, key}`, `{:rows_token, key}`, `{:tokens, key | fun}`; `{:or_empty, kind}` keeps the old "present but empty" result (`[]` / `%{}`) where the old summaries did; `Aggregate.table/2` turns the `{kind, field}` tables of the evidence families into field specs.
- `Summary` headers: `trust: :report | {:report, entries}`, `{:fun, f}` trust entries, `counts: false` (the old summaries that did not report the three source token counts), and the `{:routes, field, routes, opts}` step (per-key route maps with `directions:`), shared by every "direction routing" field.
- The old reports' empty-vs-missing differences are preserved on purpose (`{:or_empty, ...}`), because `tools/oracle check` and the replay tests compare whole summaries.

## DEC-C5f-1: bridged specs sit in `contracts/<name>_spec/`, namespace `OrbitalDynamics.CampaignPlanner.*`; shared fragments in `campaign_spec_fragments/`
- The 12 specs delegate to validators in the contracts layer (layers.exs forbids the upward call from the campaign layer), so they live under `packages/orbital_dynamics/lib/orbital_dynamics/contracts/<name>_spec/` and are registered in `Contracts.CentralCatalog`. Fragments that were byte-identical across the 12 generated roots (activity context, policy decision, rule matches, events, source window, ...) are one module each under `OrbitalDynamics.CampaignPlanner.SpecFragments.*` (`refactor/scripts/C5f/dedupe.py`).

## DEC-C5f-2: embedded reports stay `:map` fields with their old callbacks (no `contract("x.v1")` fields yet)
- Tried first: declaring the embedded reports of `campaign_repair.v2` / `campaign_strategy.v3` as `contract(...)` fields. The spec engine counts a nested contract's own semantic issues as primitive issues of the parent, so the parent's replay/handoff checks (about 150 tests assert their paths: `CampaignRepairSource*HandoffContractsTest`, constraint/objective handoffs, produced-surface drift) stopped running whenever an embedded report was malformed. Reverted; the old `validate_optional_*` callbacks stay.
- Done instead: `CampaignDecisionSupportValidation.validate_*` (branch comparison, constraint, objective tradeoff/satisfaction, score term) and `DecisionSupportValidation.validate_optimizer_contract` are `Catalog.validate_embedded/4` calls, so no old validator is the entry point of a converted artifact. C6u can switch the callbacks to `contract(...)` fields once the engine runs a parent's `semantic_checks` after a nested-contract failure (or the handoff checks become nested specs).

## DEC-C5f-3: schema corrections (the old exported schema disagreed with the artifacts the producers emit)
- BUG-INT-1: `cadence_import.schema_contract` no longer has `const "planned_activity.v1"` (planned_activity, plan_delta `planned`, campaign_repair `activities`/`planned`, timeline_activity_state). Contact activities carry `proposed_contact.v1` there and no old validator enforced the constant.
- Types the schema had wrong, fixed to what is produced: `objective_satisfaction_report.v1.source` string (was object); `strategy_branch.v1` `label` / `derived_source` string (were object); `risk_indicators[].value` and `trust_boundaries` free (booleans, strings and lists occur); `events[].required_observations` number (fractional counts occur); the strategy cadence-manifest rows' `station_calendar_pressure_*_entry_ids` / `*_values_s` are lists of anything (they hold per-source lists); `campaign_repair.v2.source_candidate_activities[]` no longer requires `score`, `score_terms`, `source_window_id`, `source_window` (the old validator did not).
- Enums/lists that stay exported but are not enforced per item, because the old validators reported the violation at the list path (tests assert those paths): `requirement_type`, `provider_counteroffer_negotiation_state`, `preconditions[].type`, `station_calendar_pressure_sources`, `contact_intent_pressure_statuses`, `constraint_report.model_limits`, `source_candidate_refresh_model_limits`; the old semantic validators still enforce them. Implemented as `schema: %{"items"/"enum" => ...}` merges.
- New exported constraints the old validators already enforced: `model_limits` `const` (branch comparison, objective tradeoff/satisfaction, score term, quality gate) from the producer functions, `campaign_request_lint.v1.semantic_validator` const, `campaign_repair.v2.planner` const, `campaign_strategy.v3.planner` const, `campaign_repair.v2.approval_status` enum; `campaign_request_lint.v1` error rows gain the optional strings `remediation`, `schema_contract`, `artifact_path`. `schema_contract` properties gain the standard description (as DEC-C5b-2).

## DEC-C5f-5: message and cascade changes in tests (SPEC_GUIDE "Error format")
- `must be a binary` / `must contain only strings` became the spec's `must be a string` at the item path: `strategy_recommendation_eligibility_test.exs`, `strategy_model_governance_pressure_test.exs`.
- A drift that the old validators reported together with a derived-field failure is now reported only when the derived checks pass (no cascade): `campaign_strategy_produced_surface_contracts_test.exs` asserts the `operational_feedback_provenance.source_count` replay check on its own artifact; `campaign_repair_replacement_ranking_contracts_test.exs` expects the derived `$.activities[i].id is required` for the deleted-id case.
- `campaign_plan_search_trace.v1`: the old validator skipped its `status` enum check on a structurally invalid trace; the spec derives it (`path_mismatch` allowed in the equivalence test for that contract).

## DEC-C5f-4: strategy corpus is smaller
- `campaign_strategy.v3` is validated at ~1 s per call by the old validator; its snapshot uses `max_artifacts: 1, max_mutations: 800` (the equivalence test passes the same options). `campaign_repair.v2` uses the defaults (16,872 entries, 4.7 MB fixture).
## DEC-C5c2-1: `model_limits` const on three reports whose schema did not advertise it
- `contact_contention_report`, `contact_contention_resolution_report` and `station_calendar_report` validators already required the producer's exact `model_limits`; the exported schema only listed the item enum. The specs now declare the equality (`const` from the producer's `capabilities/0`), as every other C5c spec does (DEC-C5c-1).

## DEC-C5c2-2: station_reservation summary `source` is a string
- The old exported schema typed `source` of `station_reservation_{review,hold,hold_import_readiness}_summary` as object (FieldTypeHints default); the artifacts and the old validator (`expect_type ... :binary`) use a string. The spec declares a string; the real study artifacts stay valid.

## DEC-C5c2-3: spec const sources stringify nested atoms
- `Spec.Types.resolve_const/1` now turns atoms into strings inside nested lists and maps (keys and values), so `%{unit: :fraction, path: [...]}` capability entries compare equal to decoded JSON (`required_capacity_value_paths` and friends). Previously only top-level list elements were converted.

## DEC-C5c2-4: validators moved to orbital_planning stay bridged and untrimmed
- The old contract validators of the 17 artifacts (`ContactAllocation*Contracts`, `ContactContention*Contracts`, `LinkCapacity*Contracts`, `Station*Contracts`, the `*Validation` facades, capability contexts, `PriorityOverrideContracts`) moved to `packages/orbital_planning/lib/orbital_dynamics/contracts/` with the same module names. Their inner primitive checks remain (embedded callers of the campaign validators still use them directly); what was removed is every `require_fields`/registry lookup and the facade entry points now validate through the catalogue. Trimming inner primitive pipelines is left for C6.


## DEC-C5c2-5: tests that relied on the old cascade
- The old validators reported cross-field errors next to missing required fields; the spec runs `semantic_checks` only after the derived checks pass (SPEC_GUIDE "Cascades"). `link_capacity_test` (stale provider summary) now builds its summary with the empty `selected_contact_ids` list the producer omits; `station_calendar_test` expects `must be a string` / `must be one of [...]` instead of `must be a binary` / `must equal "..."` (message text of the derived checks). The producer omits empty id lists from `link_capacity_summary` (`compact_map`), which the old schema and the spec both require: an artifact with no selected contacts does not validate (pre-existing; for C6 to decide whether the field becomes optional/nullable).

## DEC-C5c2-6: required lists follow the old validators, not the schema
- Where the exported schema required a row field the old hand validator never required, the spec follows the validator (the producers omit the field): `recommendations[].selected_contact_id` of the contention resolution report and of the allocation report's `source_contention_recommendation`. The schema `required` shrinks accordingly. The equivalence harness cannot see this (a dropped required field is an allowed `new_stricter` mutation); checked by comparing spec-required names against the old `require_fields` lists.

## DEC-C5g-1: C5g schema fixes found by the equivalence harness
- `operational_readiness_report.v1.assumptions` is an array of strings (the exported schema said `object`, a FieldTypeHints default; real artifacts and the validator hold a list). Parents that embed it (`$defs` of campaign_plan, campaign_repair, quality_gate_report, validation_safety_case_summary, ...) follow.
- `timeline_feedback_report.v1` `operational_feedback_provenance.sources[].feedback_trust_boundaries` is `{metric => {key => [source]}}` (schema said `{metric => [source]}`).
- `execution_report.v1.status` is exported as an enum of the validator's statuses (old schema `string`; the validator already enforced them).
- All 13 generated schemas gain the `schema_contract` description (DEC-C5b-2).

## DEC-C5g-2: embedded evidence is carried as schema data, not derived checks
- Product code embeds copies of source rows in review artifacts (a feedback row's `planned_activity` / `realized_activity` keep malformed provider inputs "for review"; package and manifest rows embed `source_*` rows, approval requirements, hold id maps, ...). The exported schemas advertise detailed shapes for them that the hand-written validators never enforced, and ~100 product-built artifacts in the existing tests violate them (missing `scenario_id`, non-string results, maps typed as lists, ...). Deriving those checks would reject them.
- So `operator_review_package.v1` and `cadence_import_manifest.v1` declare `rows` as `:list` with the old `rows` schema as exported data (`rows.schema.json`, same precedent as C5e `source_reports.schema.json`), and `timeline_feedback_report.v1` declares a row's `planned_activity` / `realized_activity` as `:map` with their old schema (`*.schema.json`). The exported schema files are unchanged by this; the row validators (reached through the bridge) remain the enforcement. Splitting the row validators and turning this data back into declarations is C6 work (it needs the products fixed first or the schema weakened deliberately).

## DEC-C5g-3: bridges, and entry points that skip derived checks
- Specs for the 14 artifacts live in `contracts/<name>_spec/` (contracts layer, upward bridges like C5e), registered in `CentralCatalog`; the one fragment shared by two specs is `OrbitalDynamics.Contracts.OperationalFragments.NonPassedGates`.
- The remaining checks are reached through new "semantics" entry points that skip the `require_fields` step the spec derives (`CadenceImportValidation.validate_manifest_semantics`, `OperatorReviewValidation.validate_package_semantics`, `TimelineFeedbackReportValidation.validate_semantics`); the full entry points are unchanged because unconverted campaign validators embed them (C5e precedent). `execution_report.v1` is not bridged: its validator was reduced to `ExecutionReportContracts.validate_semantics/3` (model limits, resumability/checkpoint plan, count identities).
- `timeline_feedback_report.operator_review_package` is a `contract("operator_review_package.v1")` field; the bridge no longer calls `OperatorReviewValidation`. The full `TimelineFeedbackReportValidation.validate/3` (used by campaign validators) still does.
- The model-limit functions of `OperationalReadinessValidation` moved to `OperationalReadinessCapabilityContext` (they are the spec's limit sources).

## DEC-D2b2-1: two engine steps for the remaining summaries: `:subset` and `parts`/`merge`
- `{:subset, predicate, steps, opts}` runs steps on the reports a predicate selects and lays the result over the fields so far (`drop: :empty` first drops `nil/0/[]/%{}`): the provider counteroffer sub-summaries (import readiness, plan impact, review) replace row fields only where present. `%{parts: [{predicate, declaration}], merge: declaration}` summarizes report kinds apart and merges the part summaries (`header: false` for the merge): contact intent (raw intents plus compact summaries). Both are domain-free and unit tested (`summary_test.exs`).
- A "correlation engine step" was not needed: the correlation families (`contact_contention`, `station_calendar`, `station_reservation`) differ in the correlations, not in the shape. Per-report derived values are computed once in the declaration's `prepare` (contact contention stores a `"__view"` in the prepared report) or by per-report reader hooks; the correlations stay hooks. Station calendar and station reservation share the row trust boundary function.
- Registry: every entry is now `family => {summary key, mode, declaration module}`; the transitional function (legacy summarizer) clause is gone.

## DEC-D2b2-2: legacy modules that outlive their summaries
- `SourceReportSummary.{CommandManeuverReview, OperationalTimeline, TimelineFeedback}` keep only their operational feedback `*_report_source/1` functions (D2e territory). The helpers other callers used moved to the family `Summary.Report` modules (`build_warnings`, `resource_report_sources` now call them). `report_from_summary` conversions live in the family summary module (`ContactContentionResolution.Summary`) or its report module (`ResourceFilter.Summary.Report`).
- `ContactIntent`: a compact summary without `contact_ids_by_direction` no longer raises (`string_list_map_counts(nil)` is `nil`): the old crash was an accident, not behaviour.

## DEC-D2c-1: the provenance registry is the only entry point; the facade and the assembly are gone
- `Families.Provenance` (`replay/2`, `source_report_fields/2,3`, `summary/4`, `source_reports/1`, `branch_summary/2`) replaces `CandidateRefresh.ReplaySummary` (35 delegating functions), the 105 `replay_summary/` modules and the 19-module `SourceReportSummary.Assembly` tree. `CandidateRefresh.*_replay_summary/1` call `Provenance.replay(family, refresh)`. A family's replay no longer builds the whole source report summary (`SourceReportSummary.build`) to read one entry: it reads the refresh's source reports (`Families.Provenance.source_reports/1`), which is what `build` did first, so the output is the same.
- Declaration options added beyond D1: `plain_name` (the scope name of a summary read from the source reports, `timeline_activity_precondition_summary`), `input_fun`, `replay_fun`, `fields_fun`, `also`, `projection.branch`, `projection.identity`.

## DEC-D2c-2: timeline preservation reads review packages as data
- The preservation stage (`Families.TimelinePreservation.Provenance`) is the one family not computable from the refresh alone: it reads operator review rows. Its input is `%{"package" => review package, "branch_package" => review package | nil}`; the stage has no `OperatorReview` reference. The back-edge moved to the orchestration module `CandidateRefresh.TimelinePreservationInput`, the only place that builds packages from a refresh (`OperatorReview.from_*`), used by `CandidateRefresh.timeline_preservation_replay_summary/1` and `SourceReportSummary.Assembly`. Removing that last call would need the collect stage to rebuild preservation reports from the refresh and the preservation row builder (352 lines of `OperatorReview.TimelinePreservation`) to move below both stages: a D2f/D3 follow-up. The family is therefore not in the registry's `@families`.

## DEC-D2c-3: engine additions (`orbital_lineage`, domain-free, unit-tested)
- `Provenance`: `identity: true` projections, `{suffix, replay_field}` flag names, `contract_mode: :any`. `Project.copy`: `{output, how, field}`, `:strict_map`, `:nonempty_map`; ops `:all_families_count`, `:counts_by_family`, `:merge_numeric_list_maps`. `Flags`: `:positive_at :any_present :any_nonempty_list :member :map_except :map_key_prefix`. `Aggregate.integer/2` (`Project.integer/2` delegates; breaks the `Flags`/`Project` namespace cycle).

## DEC-D2c-4: provider counteroffer's candidate-source `source` keeps its old value
- The old provider counteroffer replay put `...request_source_report_summary.timeline_activity_state` as the `source` of a summary read from the candidate source (a copy-paste from the timeline activity state module). `strategy_provider_counteroffer_source_report_test.exs:151` asserts it, so the declaration keeps it through `branch_source_key` and BUG-D2c-1 logs it; fixing it changes an artifact value and belongs to a node that declares it.

## DEC-D2d-1: the risk stage is three registries over one match language
- `Families.Risk` (rows per family from the provenance summary, `indicators/2` for a candidate source), `Families.RiskContext` (recommendation context per family, `all/2`, `context_keys/1`, `field_pairs/1`) and `Families.RiskKinds` (the one lookup table of risk indicator kinds: `match?/2`, `count/2`) replace the 27 `*_replay_risk` modules, `RecommendationRiskContext` (28 modules + facade) and `StrategyPressureRisk` (11 modules, ~50 `*_count` functions). `Orbital.Lineage.Match` is the predicate language the last two share (maps are conjunctions, lists alternatives, `{:ref, kind}` composes kinds).
- The concept is no longer "replay": the rows are the risk of a provenance summary (`Families.<Family>.Risk`, `Provenance.replay/2` keeps its D2c name). The artifact values (`candidate_source.<family>_replay_summary` feedback sources) are unchanged.
- `Families.Risk` keeps the old row order (`@families` is a keyword list in pipeline order, not sorted): two rows with equal severity, type and reason are ordered by it in `StrategyRiskIndicators`' stable sort.
- Each declaration carries `suppressed_by`: the kind of indicator that, when the branch's own events already carry it, replaces the family's provenance rows. The old `StrategyPressureRisk.*_event_pressure_risk?` predicates are the `*_event` kinds.
- The family summaries are no longer computed up front: the old code replayed all 27 families for every branch and then dropped the suppressed ones.

## DEC-D2d-2: risk context matching is any-of over alternatives (a tiny, harmless widening)
- The old modules matched a risk by function clauses, e.g. `%{"type" => type} when is_binary(type) -> type in [...]` followed by a `risk_type` clause: a risk with a `type` that is not listed was rejected even if its `risk_type` was listed. The declarations say `%{["type", "risk_type"] => {:in, [...]}}` (any of the keys), so such a risk now matches. Risks always carry a `type` equal to their `risk_type`, the differential test over 30 contexts found no other difference, and the oracle is unchanged.
- The validation refresh context became five families (`model_acceptance`, `schema_validation`, `validation_safety_case`, `refresh_budget`, `freshness`); `RiskContext.contexts/0` still reports them as one group (`validation_refresh`), which keeps the contract coverage report (30 contexts) and `Map.take` callers unchanged.

## DEC-D2d-3: event risk indicators are one table keyed by event type
- The seven fall-through modules (`GovernancePressure -> TimelinePressure -> OperationalFeedback -> ResourcePressure -> StationDownlinkPressure -> ReviewPressure -> BranchSignal`) matched disjoint event types except `provider_counteroffer_pressure` (governance wins; the review clause was dead). `CampaignPlanner.EventRiskIndicator.declarations/0` maps an event type to `Risk` rows over the event (`copy:` the pressure field list, constants, `{:first, ...}` fallbacks, `{:text, ...}` reasons); four events need code (`EventRiskIndicator.Hooks`: dynamic resource field names, activity-type rows of a degraded spacecraft, relay severity and reason, the downlink gap reason).
- `PressureRiskFields` is one table (`fields(kind)`) instead of a facade and five modules.

## DEC-D2d-4: engine additions (`orbital_lineage`, domain-free, unit-tested, 50 tests)
- `Match`: the predicate language above (`{:in, _}`, `{:not_in, _}`, `:present`, `:map`, `{:contains, _}`, `{:member, _}`, `{:any_prefix, _}`, `{:numeric_not_in, _}`, `{:path, _}` keys, `{:all, _}`, `{:not, _}`, `{:ref, _}`, `{:fun, _}`).
- `Context`: `match` is a `Match` spec, `{:first, spec, keys}` field sources, `field_pairs/1`.
- `Risk`: row options `copy:`, `keys:`, `merge:`, ordered `bind:`; expressions `{:values, _}`, `{:union, _}`, `{:first, _}`, `{:priority, _, order}`, `{:if_any_in, ...}`, `{:tokens, _}`, `{:cond, ...}`, `{:keys_except, ...}`, `{:nested_values, ...}`, `{:fun, _}`; `Risk.keys/2` and `Risk.sorted/1` for hooks. The same engine builds event indicators (a row declaration over an event with an empty gate).
- Out-of-scope edit: `contracts/strategy_handoff_contracts.ex` reads the context field pairs, keys and contexts from `Families.RiskContext` instead of the deleted `RecommendationRiskContext` modules (reflection over `__info__` became `RiskContext.contexts/0`); the context atoms in `@strategy_recommendation_risk_context_specs` lost their `_context` suffix. C5f edits the same file: a textual conflict there is mechanical.

## DEC-D3a-1: branches declared per family under `families/<family>/branches.ex`, no branches registry yet
- Context: only call sites that name one family (derived_* orchestrators, fanout) exist, so a registry would be a dispatch table with one caller. Chosen: direct family modules (`Families.ContactFilter.Branches`, `ResourceFilter`, `ResourceProjection`, `ContactContention`, `ProviderReservationRequest`, `ContactAllocation.Fanout`) plus `Families.BranchRows` (trust boundary expression, sorted source lists, suppressed-candidate rows). A registry is a follow-up once the remaining 30 modules are migrated.
- Engine additions: `Branch.fragment/1` (default), `metadata_from: :event`, list of events per branch, `Rows.fill_absent/4`.
## DEC-D2f-1: Review/handoff row specs keep per-row preambles at the call site; Rows gained merge and via
- The old row builders compute local values (matched policy rule, derived statuses) before the map literal. Specs read them as `bound` values (`bind:` in handoff specs, `bound:` env at the OperatorReview call site) and call public helpers of the OR module through remote captures, rather than inventing a bind language. `Rows` gained `merge:` (map expressions applied in order, including `{:update, f}` for merges that read the built row) and `via:` (keys read through one reader function) because the old builders end in `Map.merge(Map.take(...))` and `row_or_context_value(row, key)` chains.

## DEC-D3a2-1: callback-threading removal is a script over default-capture tables; branches registry still deferred
- Context: the remaining pressure-branch modules thread `callbacks`/`opts` keyword lists whose only producer is the module's own `default_callbacks/0`: every entry is a remote or local capture. Options: (a) rewrite each module by hand into `Branch`/`Rows` declarations, (b) mechanically replace the indirection by direct calls first. Chosen (b) as `refactor/scripts/D3a2/decallback.py` (+ `fixwarn.py` for unused functions/variables/aliases), because (a) at ~9K lines is not a reviewable change and the declarations need the direct calls anyway. The script refuses nothing silently: tables with non-capture entries (status lists, caller-supplied callbacks) are left alone and listed in the node report.
- `ValueEncoding.compact_map/branch_id_fragment/encode_value/stringify_keys` became `Orbital.Artifact.Encoding.*` / `Orbital.Lineage.Branch.fragment/1` (same behaviour; oracle identical).
- Registry: no `Families.Branches` yet. The remaining call sites (`DerivedBranchOrchestration`, `OperatorReviewPressureBranches.from_row`) dispatch by report kind with differing argument shapes (policy, index, prefix); a registry needs the event and row modules to share one signature first (D3c1).
- Consequence for D3c1: the callback webs that remain are `DownlinkConstrainedBranches` with `ActivityTiming`, `RealizedDownlinkEvents`, `RepairRealizedState`, `DownlinkCompletionCandidates`, `DownlinkObjectiveRequirements`, `DownlinkActivityNormalization`; `MissionStateResourceSources` with `ResourceMarginPressureEvents`, `FuelPreservationBranches`; and the `opts` of `OperationalTimelinePressureEvents`/`CandidateDiffPressureEvents`. `DownlinkConstrainedBranches` also has private `encode_value/stringify_keys` copies that use `Atom.to_string` (not `Identifier.encode`); replacing them is a behaviour question for the oracle.
## DEC-D3c2-1: evidence field lookup no longer needs a per-key atom table
- Context: `accepted_state_evidence_authority` built `key => String.to_atom(key)` maps at compile time for ~600 field names. Options: keep (a `String.to_atom` on a literal list), or look up by `Atom.to_string/1` and `String.to_existing_atom/1`.
- Choice: `Orbital.Artifact.JsonSafety.PublicFields.fetch/3` matches atom keys by name and, for oversize maps, probes `String.to_existing_atom` (an atom that does not exist cannot be a key). Known-field membership is a `MapSet` (`ProjectionSpec.encoding_projection_field_set/0`). Behaviour is identical for queried known fields.
## DEC-D3c2-2: CandidateRefresh.ValueEncoding kept
- It is still used by `campaign_evidence/**` (outside D3c2 scope). Duplicated functions inside candidate_refresh now call `Artifact.Encoding` (`stable_id_or_nil`, `numeric_or_nil`, `compact_map`, `encode_value`); the remaining `*_preserving_lists`, `stringify_keys`, `normalized_token` stay in ValueEncoding. Delete after D4 once campaign_evidence is moved off it.
## DEC-D3c3-1: Cadence manifest router is a rule table; the import builders call each other directly
- Context: `ManifestRouter.route/4` was 179 pattern clauses (string/atom pair per contract) with `dispatch` and `unsupported` callbacks; the 16 `*Import` builders received `&from_review_report/4`-style captures from `CadenceImport`.
- Choice: `ManifestRouter.route/2` matches an ordered `@rules` table (`{pattern, builder, guard}`) against the artifact, then against its stringified copy (atom-keyed input). Builders call `ReviewPackageImport`, `HandoffRows`, `ManifestBuilder.build/3` and `OperationalFeedbackManifestContext` directly.
- Consequence: an artifact carrying both a string key and an atom key for different contracts now routes by the string-key match first (before: first matching clause in source order). No fixture or test exercises this.

## DEC-D3c3-2: Candidate refresh walks are data (`CandidateRefreshWalk`)
- 12 operator review families declare `@walk` (direct key paths, result contract, result key paths); the other 16 `candidate_refresh_rows` have extra containers/groups and stay hand-written.

## DEC-C6-1: policy_bundle.v1 converted to a spec in C6 (last non-spec contract)
- `Policy.PolicyBundleSpec` (orbital_planning, `refactor/scripts/C6/gen_policy_bundle_spec.py` generated the ~190 action-rule fields from the exported schema). Bridged: `semantic_checks/2` calls `PolicyValidation.validate_bundle/3` (C6u).
- `model_limits` keeps a static copy of the items enum rather than `const:` so the export stays byte-identical and the mismatch is still reported at `$.model_limits`; `PolicyBundleSpecTest` pins the copy to `Policy.model_limits/0`.

## DEC-C6-2: CapabilityContext modules replaced by producer functions and `{Producer, :capabilities, [], key}` sources
- Specs read vocabularies straight from the producers' `capabilities/0` (`refactor/scripts/C6/repoint_capability_contexts.py`). New producer functions: `model_limits/0` (CadenceImport, OperatorReview, OperationalReadiness, ResourceFilter, StationCalendar, ContactContention, Policy; now public where a private one existed), `ManeuverReview.report_model_limits/0`, `StationCalendar.report_model/0`, `OperationalReadiness.artifact_model_limits/1` (the fixed per-artifact limit strings), `CadenceImport.manifest_scalar_count_fields/0`.

## DEC-C6-3: JSON export has one path
- `OrbitalDynamics.Schema.json_schema/1` derives every document from the spec (`Spec.JsonSchema.document/2`); the legacy `JsonDocument.build` path and its test were deleted. `OrbitalDynamics.Contracts` and `RegistryCatalog` are gone; `Orbital.Artifact.Catalog` is the single aggregate. The `OrbitalDynamics.ContractRegistry` port and the `:artifact_contract_registry` env are removed; campaign code calls `Orbital.Artifact.Catalog.validate/2`.

## DEC-D3c1-1: `CampaignPlanner.ValueEncoding` deleted; its non-duplicates live in `RowFields`, shared statuses in `RealizedStatuses`
- `stringify_keys/encode_value/compact_map` became `Orbital.Artifact.Encoding.*`, `branch_id_fragment` `Orbital.Lineage.Branch.fragment/1`. `get_key/2`, `put_default_if_present/3` and `reject_empty_values/1` moved to `CampaignPlanner.RowFields`. `get_key(map, "string")` no longer calls `String.to_atom/1`: it uses `String.to_existing_atom/1` and treats a missing atom as an absent key (a map cannot hold an atom key that does not exist), so results are unchanged.
- The realized status lists (`completed executed`, `missed failed canceled cancelled rejected`, `matched`, and the union with `partial` and `delayed`) were declared in nine modules and passed around as callbacks. They are now `CampaignPlanner.RealizedStatuses`. `all/0` includes `partial` (the `RepairRealizedState` definition); the downlink web used to pass a list without `partial` into `RepairRealizedState.activity_status/3`, so a downlink row with status `partial` is now normalised like every other activity. The test suite and the oracle show no change.
- Private copies of `encode_value`, `stringify_keys`, `compact_map` (69 files) and `numeric_or_nil` (18 files) were deleted; their callers use `Encoding`/`ScalarValues`. Variants that differed (`Atom.to_string` instead of `Identifier.encode`, `to_string(key)` keys) are replaced too (correctness over byte-identity); `RealizedFeedbackWeights.numeric_or_nil` keeps its own `Float.parse` prefix semantics and stays.

## DEC-D3c1-2: callback webs resolved by calling the owning module; helper functions moved to their owners
- `DownlinkActivityNormalization` owns `event_ground_station_id/1` and `activity_mb/1` (were private functions of `DownlinkConstrainedBranches` passed as callbacks); `ScalarValues.objective_number_from_fields/2` replaces five private copies. The four `*SourceMetadata` facade modules (`CommandWindow`, `ManeuverReview`, `TimelineFeedback`, `OperationalTimeline`) were deleted: `OperationalFeedbackSources` calls `ReviewSourceReports.*_source_metadata` directly (the trust-boundary function of each family is now the one fixed implementation, not an option).
- `refactor/scripts/D3c1/decallback.py` extends the D3a2 script with an overrides file (`overrides.txt`: key to target or value expression), `Keyword.fetch!(callbacks, :k).(…)` forms and guards; the webs that named local functions or reused variable names were finished by hand.

## DEC-D3c1-3: no branches registry, hand-built event modules stay
- The converted event and branch modules still differ in signature (`pressure_branch/3` vs `/4`, per-family index and prefix handling, policy argument), and the only dispatchers (`DerivedBranchOrchestration`, `OperatorReviewPressureBranches.from_row`) are per-kind case expressions with one caller each. A registry needs the signatures to be unified first, which is a behaviour-preserving but separate change (follow-up). `SourceEntries` is still `{report, path}` (the flip touches 29 modules and about 100 call sites; see the node report).
## DEC-BF2-1: nullable only where the old validator type-checked the field and still accepted null
- Context (BUG-INT-4): `schema_to_spec.py` takes nullability only from the old exported schema (`"type": [x, "null"]`), but many old validators accepted null through `expect_optional_*` helpers while the schema said plain `number`/`string`. `refactor/scripts/BF2/null_audit_*` runs 127 spec contracts x every declared field over the base artifacts in `study_results/`: null and a wrong-kind control value, through the old validators (`git archive 5670afaa9^`, the commit before C2) and through the specs.
- 251 fields were rejected by the spec for null but passed by the old validator. In 221 of them the old validator did not look at the field at all (the wrong-kind control passed too): those stay strict, because the old schema typed them and the old behaviour was an omission, not a nullable declaration. The other 30 (old type-checked, null accepted) got `nullable: true` (25 declarations covering 29 paths; `campaign_plan.generated_at` was left strict because `campaign_plan_identity_contracts_test` pins it as a plain date-time string; list in `refactor/scripts/BF2/nullable_fields.tsv`). `schema_to_spec.py --nullable` replays them.
- Limit: the audit only reaches fields present in a `study_results/` base artifact (first element of each list); fields of contracts without a checked-in base are unaudited.

## DEC-BF2-2: candidate_refresh `contact_intents[].approval_status` admits `not_evaluated`; `timeline_integrity_issues[].type`
- The embedded contact intent fragment enumerated the three policy classifications (copied from the old schema), but the old validator only checked them when the intent carries a `policy_decision`; passive intents carry `not_evaluated` (BUG-INT-4, not a null). The enum gains `not_evaluated`; the campaign_plan fragment keeps the three values (its old validator enforced them for every intent, recorded in the equivalence snapshot).
- `contact_intent.v1` `timeline_integrity_issues[]` declared a required `issue_type` that no producer emits (rows are copied from the timeline: the key is `type`); it now declares `type` (required, the timeline integrity vocabulary), the key the timeline contracts require (BUG-C5c-1).

## DEC-BF2-3: `link_capacity_summary` always carries `contact_ids` and `selected_contact_ids`
- The old registry and the spec both require the two lists; only the producer dropped them when empty (`empty_list_to_nil`, then `compact`). The old validator failed on such summaries too, so this is a producer bug, not a spec regression: the producer emits `[]` (BUG-INT-5). The optional station_calendar id lists stay omitted when empty; the spec marks them optional.

## DEC-BF2-4: timeline report `model_limits` keeps the old wording
- `operational_timeline_report.v1` reports "must match timeline model limits" (old validator and the recorded equivalence snapshots); the converter's default "timeline report model limits" stays for the other timeline contracts, whose old validators used it (BUG-INT-2).

## DEC-F1-1: Lifecycle vocabularies and rules live in `Activity.Lifecycle`, accessed by form
- Context: `Activity` (atoms) and `Timeline` (strings) each declared the status, approval-status and event vocabularies, plus separate rule modules.
- Choice: `OrbitalDynamics.Activity.Lifecycle` declares each vocabulary once as atoms and serves both forms (`approval_statuses(:string)`, `event_aliases(:string)`, ...). It also holds the atom transition rules (formerly `Activity.LifecycleTransition`) and the string-form row normalization/categories (formerly `LifecycleStateNormalizationPolicy`, `LifecycleStatusMembershipPolicy`, and the Timeline `status_lifecycle_category` helpers). Row-level policies stay as submodules `Activity.Lifecycle.*` (EventPolicy, StatePolicy, StateInputPolicy, StateSummary*Policy, TransitionPolicy, TransitionReviewPolicy, InvalidStateInputPolicy).
- The atom rule results ({bool, bool, reason}) and the string review maps are different shapes and are NOT merged; only the vocabularies and normalization are shared.
- Consequence: the spec modules (`Timeline.Activity*StateSpec`, `LifecycleStateSummarySpec`) were left in place to avoid conflicts with BF2; they can reference `Lifecycle.*_statuses(:string)` when BF2 lands.

## DEC-F1-2: Normalization closure moved whole into `Activity.Normalize`; comms facets under `Activity.Facet`
- Context: `normalize_activity(ies)` calls 106 private Timeline functions (row builder, timeline identity, integrity annotation, protection decision, cadence import context).
- Choice: moved that call closure (found by `refactor/scripts/F1/analyze_timeline.exs`, applied by `extract_normalize.exs`) into `OrbitalDynamics.Activity.Normalize` rather than leaving thin wrappers. Timeline now calls `Activity.Normalize` for the shared row pieces. No Timeline delegates were kept; all callers were repointed. The `Timeline.Activity*` context/policy modules became `Activity.Normalize.*` (prefix `Activity` dropped). StationCalendarContext, ThroughputContext, ProviderResult, CommandWindowContext and ExecutionUncertaintyContext became `Activity.Facet.*` (they build activity facet payloads, not communications reports). `ProviderContactNormalizationPolicy`, `StationCalendarStatusNormalizationPolicy` and `ContactDirectionNormalizationPolicy` are row-normalization steps and went to `Activity.Normalize.*`.
- Consequence: F2a/F2b replace the flat-row code in `Normalize`; F3 finishes Timeline's own callbacks. `ContactDirection` (orbital_foundation) is unchanged; F7 places it.

## DEC-D4-1: `{source_path, report}` is the planner's entry order; row tuples keep `{row, source_path}`
- `CampaignPlanner.SourceEntries` no longer swaps the registry's `{path, report}` entries. Every consumer of collected entries (pressure rows, operational feedback sources, direct operational feedback, source metadata, station reservation pressure reports, contact intent pressure branches, `Families.BranchRows` and the resource/contact branch modules in campaign_evidence) destructures `{source_path, report}`.
- The row tuples built from entries (`{row, source_path}` in `ActivitySourceRows`, `SourceRowTuples`, the cadence import and operator review `Rows`, the 3-tuples `{row, source_path, index}`) keep their order: they are a different shape (a row, not a collected report) with their own producers and the `Branch.build(declaration, row, event, source_path)` convention. `SourceEntries.inherited_entries/2` takes a function that returns `{row, path}` rows. Flipping those too is a separate change.

## DEC-D4-2: `AvailabilityReasons`, `SummaryLineage`, `SourceIdentity` live in `CampaignEvidence`
- `SummaryLineage` needs `SourceIdentity` (pure id derivation), so the three modules moved together to `OrbitalDynamics.CampaignEvidence.*`. Readiness, contracts and the campaign summaries now call them in the evidence group.
- The timeline preservation review-row builders (`candidate_refresh_rows`, `report_rows`, `status_rows`, `source_report_rows`, `source_status_rows`, `review_row`) moved to `CampaignEvidence.Families.TimelinePreservation.Rows`; `OperatorReview.TimelinePreservation` keeps the two package builders and delegates the rest. `CandidateRefresh.TimelinePreservationInput` builds `%{"rows" => rows}` from `Rows` instead of an operator review package (the provenance stage reads only `rows`; the package's `rank`/`review_queue` fields were never read).
## DEC-F4-1: Approval wrappers become `Policy.Approval` plus per-domain `ApprovalRequirements` builders
- Context: five `*ApprovalPolicy` modules (ContactAllocation, ContactContention, StationCalendar, ResourceFilter, ResourceProjection) each repeated the `Policy.decide` call and the four `Map.put` lines per entry point (12 copies). The brief said 7; only these five exist in orbital_planning (CampaignSpec `approval_policy` fragments and `ApprovalPolicyNormalizer` are a different thing).
- Choice: `OrbitalDynamics.Policy.Approval.apply/5` takes the subject, policy, decision id and a requirements builder (returning requirements or `{requirements, risks}`), with `:status_key` for the recommendation `review_status`. The per-domain requirement construction (long field lists and domain reasons) stays as pure builder modules renamed `*.ApprovalRequirements`; callers call `Approval.apply` with a builder. The builders are not turned into data because they contain branching reasons and types; only the adapter/boilerplate is shared.
## DEC-C7-1: observation extractors become declarations plus one operation vocabulary
- Context: 126 per-contract `ArtifactObservations` modules (13.5k lines). Options: hand-written paths only (cannot express the row aggregates), or data declarations over a shared operation set.
- Choice: `Orbital.Evidence.Observations` evaluates `priv/observations/<contract>.json` (variables, dotted paths, `{"op": [args]}` calls). `Observations.Ops` holds the general operations and the row/summary helpers the old modules duplicated (deduplicated by name; 107 helpers). The 33 candidate-refresh "branch local pressure" predicates are data (`_pressure_rules.json`, `pressure` op); row predicates are data specs (`test/2`).
- Consequence: only keys that reference fixtures or tests use are declared (the old modules emitted every key). Add a key by editing the contract's JSON. Some one-off helpers remain code in `Ops` (follow-up: reduce further).

## DEC-C7-2: observations that need runtime domain code stay with the dynamics tests
- `authority_context`, `downlink_link_budget`, `resource_state_trace`, `local_search_optimization_certificate` compute content identities or validation status with runtime modules. `orbital_evidence` is dev-only and has no such dependency, so they live in `packages/orbital_dynamics/test/support/validation/runtime_observations*` (`RuntimeObservations.build/2`).

## DEC-C7-3: the public facade for reference fixtures is removed
- `OrbitalDynamics.validation_reference_fixture(s)`, `verify_validation_reference_fixture`, `validation_artifact_observations`, `validation_reference_fixture_report` and the `Validation.*` equivalents are gone (a runtime package cannot call a dev-only one). `Orbital.Evidence` offers them; the `public_facades` list of the validation capabilities lost the four names. Tests asserting facade == internal parity were dropped (nothing left to compare).
- `validation_reference_report.v1`, `validation_check.v1`, `validation_reference_fixture_report.v1` specs moved to orbital_assurance (`Orbital.Assurance.Validation.Reference*Spec`) so Catalog validation works without dynamics. `CapabilityCatalogSpec` -> `OrbitalDynamics.CapabilityCatalogSpec`, `SchemaMigrationReport(+Spec)` -> `OrbitalDynamics.Schema.MigrationReport(+Spec)`; `lib/orbital_dynamics/validation/` is gone (`validation.ex` facade stays).

## DEC-C7-4: mix tasks renamed
- `orbital_dynamics.events.verify` -> `orbital.events.verify`, `orbital_dynamics.test.shard` -> `orbital.test.shard` (now in orbital_evidence).
## DEC-C6u-1: `semantic_checks: :after_own_primitives` is opt-in per spec; default unchanged
- Context: C5f could not use `contract("x.v1")` for embedded artifacts because a nested contract's issues suppressed the parent's `semantic_checks/2`.
- Options: change the default for every spec (moves ~hundreds of outcomes, semantic checks written for fully valid data would crash on invalid nested values); or a per-spec option.
- Choice: `Spec.Validator` tags issues found inside `nested/1`/`contract/1` values as nested (internal marker, stripped before returning). A spec declared with `semantic_checks: :after_own_primitives` runs its `semantic_checks/2` unless its own fields failed. Default `:after_primitives` is the old behaviour, so no existing outcome changes (`test/.../spec/semantic_mode_test.exs`, all equivalence snapshots unchanged).
- Consequence: specs that convert callback validators to `contract(...)` fields must opt in and read nested values defensively.

## DEC-C6u-2: C6u (first run) relocates hand validators as `Spec.Checks` modules instead of pruning every redundant check
- Context: ~90 bridged specs delegated to ~60 old `*Contracts`/`*Validation` modules (about 20k lines), mostly already reduced to cross-field checks by C5, and entangled through the campaign hub (`CampaignArtifactValidation` and ~150 callback entries).
- Choice: single-spec validators moved with `git mv` beside their spec as `<Spec>.Checks` (script `refactor/scripts/C6u/move_checks.py`, rewrites every consumer including `{Mod, :fun, args}` vocabulary tuples); family validators moved to `<Family>.Checks`. Real inlining (primitive duplicates dropped, embedded calls replaced by `Catalog.validate_embedded`/`contract(...)`) done for planned_activity, campaign_request_lint, strategy_branch, policy_bundle and the three campaign objective reports. The hubs and their callback chains are left to C6u2.

## DEC-F2a-1: Activity is a core struct plus five facet structs; the field table is the single declaration
- Context: the 226-field `OrbitalDynamics.Activity` struct and ~2.2K lines of field-by-field `common_fields!` / `common_opts_from_map!` validation.
- Choice: `Activity` keeps the core (id, type, interval/epoch, delta-v, frame, target/ground station, direction, status/approval/lock, dependencies, exclusivity, source window, cadence import, execution uncertainty, provenance, metadata, allow_overlap, `timeline_id`/`scenario_id`/`spacecraft_id`; 28 fields) and gains five facet fields, each a struct built from `Activity.Facets` (`activity/facets.ex`, one `name: {kind, options}` table; the structs, option validation, map decoding/coercion, flat codec and `get/put` all derive from it):

  - `contact` (32 fields): `station_availability`, `station_calendar_entry_id`, `station_calendar_provider_id`, `station_calendar_provider_entry_id`, `station_calendar_directions`, `station_calendar_status`, `station_calendar_trust_boundary_status`, `source_station_calendar_entry`, `source_station_calendar_overlaps`, `station_calendar_overlap_count`, `station_calendar_overlap_entry_ids`, `station_calendar_overlap_availabilities`, `station_calendar_entry_ambiguous`, `station_calendar_ambiguous_entry_count`, `station_calendar_ambiguous_entry_ids`, `station_contention_status`, `station_calendar_reservation_overlap_count`, `station_calendar_reservation_expires_at_s`, `station_calendar_reservation_ids`, `station_calendar_reserved_by`, `station_calendar_reservation_statuses`, `station_reservation_id`, `station_reservation_expires_at_s`, `station_reserved_by`, `station_reservation_status`, `station_reservation_match_status`, `capacity_fraction`, `station_capacity_fraction`, `capacity_pack_capacity_fraction`, `command_window_id`, `command_window_type`, `command_window`
  - `link` (45 fields): `data_volume_mb`, `planned_data_volume_mb`, `actual_data_volume_mb`, `estimated_data_volume_mb`, `estimated_storage_mb`, `estimated_downlink_mb`, `required_downlink_mb`, `min_downlink_mb`, `selected_downlink_mb`, `selected_downlink_shortfall_mb`, `data_volume_shortfall_mb`, `actual_data_volume_shortfall_mb`, `missing_data_volume_mb`, `required_data_volume_gap_mb`, `downlink_requirement_status`, `downlink_completion_source`, `downlink_completion_sources`, `collection_ends_at_s`, `planned_delivery_at_s`, `actual_delivery_at_s`, `max_latency_s`, `planned_latency_s`, `actual_latency_s`, `planned_estimated_throughput_mb`, `actual_throughput_mb`, `link_protocol`, `frequency_band`, `modulation`, `coding_scheme`, `polarization`, `data_rate_mbps`, `data_rate_mb_s`, `actual_data_rate_mbps`, `actual_data_rate_mb_s`, `actual_duration_s`, `contact_duration_s`, `link_margin_db`, `snr_db`, `eb_no_db`, `bit_error_rate`, `packet_loss_rate`, `frame_loss_rate`, `carrier_lock`, `symbol_lock`, `link_quality_status`
  - `resource` (21 fields): `resource_id`, `resource_source_quality`, `resource_trust_boundary`, `resource_trust_boundary_status`, `resource_provenance`, `resource_blocking_dimension`, `fuel_margin`, `power_margin`, `storage_margin`, `downlink_margin`, `battery_capacity_wh`, `battery_energy_used_wh`, `battery_energy_generated_wh`, `battery_state_of_charge`, `spacecraft_available`, `payload_available`, `antenna_available`, `degraded`, `mode`, `incompatible_activity_types`, `suppressed_activity_types`
  - `observation` (40 fields): `collection_id`, `product_id`, `product_ids`, `payload_id`, `instrument_id`, `target_priority`, `target_priority_source`, `target_priority_objective_ids`, `target_priority_objective_type`, `observation_objective_count`, `observation_objective_ids`, `observation_objective_source`, `observation_objective_types`, `contact_success`, `contact_result`, `contact_success_factor`, `contact_success_factor_source`, `command_success`, `command_result`, `command_success_factor`, `command_success_factor_source`, `observation_success`, `observation_result`, `observation_success_factor`, `observation_success_factor_source`, `image_quality_score`, `image_quality_status`, `image_quality_source`, `cloud_cover_fraction`, `blur_score`, `maneuver_success`, `maneuver_result`, `maneuver_success_factor`, `maneuver_success_factor_source`, `feedback_weight`, `feedback_weight_source`, `collection_latency_objective_count`, `collection_latency_objective_ids`, `collection_latency_objective_source`, `collection_latency_objective_types`
  - `thermal_pointing` (32 fields): `pointing_mode`, `pointing_target_id`, `boresight_axis`, `off_nadir_angle_deg`, `slew_angle_deg`, `slew_rate_deg_s`, `pointing_error_deg`, `pointing_status`, `pointing_model`, `pointing_source`, `pointing_confidence`, `roll_deg`, `pitch_deg`, `yaw_deg`, `thermal_zone_id`, `temperature_c`, `planned_temperature_c`, `actual_temperature_c`, `min_operating_temperature_c`, `max_operating_temperature_c`, `thermal_margin_c`, `thermal_status`, `thermal_model`, `thermal_source`, `thermal_confidence`, `eclipse_overlap_fraction`, `eclipse_overlap_s`, `lighting_condition`, `lighting_condition_detail`, `lighting_condition_model`, `lighting_detail_model`, `lighting_confidence`
- Facet struct modules: `Activity.Contact`, `Activity.Link`, `Activity.Resource`, `Activity.Observation`, `Activity.ThermalPointing`. Assignment is by field meaning: station calendar/reservation/capacity/command window -> contact; data volume, delivery timing, latency, throughput, link configuration/rates/quality -> link; resource identity, margins, battery, availability, suppression -> resource; collection/product/objective identity and every realized-outcome and image-quality field -> observation (the "observation feedback" facet); pointing, attitude, thermal, eclipse, lighting -> thermal_pointing.
- Deviation from the brief: validation is "table-derived" rather than `Artifact.Spec`-derived. `Artifact.Spec` validates string-keyed JSON, while constructors take atoms, tuples and loosely-typed option values, and the spec cannot express unit intervals, defaults or synonyms. Agreement with the JSON-side declaration is enforced by `test/orbital_dynamics/activity/facets_test.exs` (every facet field `planned_activity.v1` declares has the facet kind's JSON type and range).
- Core `dependencies` / `dependency_activity_ids` (and `exclusive_with_activity_ids`) are kept as is; they are related but not pure synonyms (`dependencies` can carry maps). F2b may decide.


## DEC-F2a-2: Synonym fields collapse to one canonical field (table)
- Context: the old struct stored `planned_volume_mb` and `planned_data_volume_mb` (and 24 more pairs) as independent fields, while `from_map!` already treated them as aliases of one value.
- Choice: one canonical name per group; the other names stay accepted on input (constructor options, `from_map!`, `Activity.get/2`, `Activity.put/3`) and resolve to the canonical field; `to_map/1` emits only the canonical key. Precedence when several are given: the canonical name, then the synonyms in the order listed (the order `from_map!` already used). `capabilities().preserved_fields` still lists every accepted flat name.
- Deliberately NOT collapsed (distinct meaning, or distinct units): `min_downlink_mb` (still also an input alias of `required_downlink_mb`, as before), `data_rate_mbps` vs `data_rate_mb_s` (megabits vs megabytes), `contact_duration_s`, `delivered_*` timing fields, `station_reservation_*` (single value) vs `station_calendar_reservation_*` (lists), the three `*capacity_fraction` fields, `data_volume_mb` / `estimated_*` / `*_shortfall_mb`.
- Table (canonical <- synonyms):
  - `planned_data_volume_mb` <- `planned_volume_mb`
  - `actual_data_volume_mb` <- `actual_volume_mb`, `delivered_data_volume_mb`, `received_data_volume_mb`
  - `required_downlink_mb` <- `required_volume_mb`, `required_data_volume_mb`, `target_downlink_mb`, `target_volume_mb`, `target_data_volume_mb`
  - `selected_downlink_mb` <- `selected_data_volume_mb`, `selected_volume_mb`
  - `selected_downlink_shortfall_mb` <- `selected_data_volume_shortfall_mb`
  - `data_rate_mbps` <- `downlink_rate_mbps`
  - `data_rate_mb_s` <- `downlink_rate_mb_s`
  - `actual_data_rate_mbps` <- `actual_downlink_rate_mbps`, `delivered_rate_mbps`, `received_rate_mbps`
  - `actual_data_rate_mb_s` <- `actual_downlink_rate_mb_s`, `delivered_rate_mb_s`, `received_rate_mb_s`
  - `actual_duration_s` <- `actual_contact_duration_s`
  - `pointing_mode` <- `attitude_mode`
  - `pointing_target_id` <- `attitude_target_id`
  - `pointing_error_deg` <- `attitude_error_deg`
  - `pointing_status` <- `attitude_status`
  - `pointing_model` <- `attitude_model`
  - `pointing_source` <- `attitude_source`
  - `pointing_confidence` <- `attitude_confidence`
- Consequence: an activity carrying two different values under two synonyms (never produced by the code base; one test did) keeps only the canonical one. Tests adjusted: `activity_test.exs` (MB/s alias, attitude artifact map, string-map normalization), `study/manifest_test.exs` (`attitude_*` keys of the mission-plan activity maps).

## DEC-F2a-3: JSON stays flat; the nested-facet switch is F2c's (or a dedicated bump), not done here
- Context: the brief targets nested facet JSON with a version bump of every artifact embedding activities, and allows keeping JSON flat if that proves too large.
- Choice: kept flat. `Activity.to_map/1`, `to_artifact_map/1` and `from_map!/1` are the compatibility codec and emit the same keys as before, minus the collapsed synonym keys (DEC-F2a-2). Nested JSON would change `planned_activity.v1`, the `activity_context` fragment (copied into ~14 specs), timeline/candidate/campaign rows and all their schemas and fixtures; it needs F2b to stop reading flat rows first (`Normalize` still builds flat string-keyed rows).
- Consequence for F2c: switch the codec to nested facets (`"contact" => %{...}` etc.), bump the artifact versions, regenerate schemas and fixtures, and declare it in oracle_expected.md.

## DEC-ORCH-1: activity JSON stays flat; facets are internal
- Context: F2a introduced the Activity core and facets, and deferred the nested-JSON switch (DEC-F2a-3). The plan was nested facets in JSON with version bumps for every embedding artifact.
- Choice (orchestrator): keep the flat wire format through the codec. Activities are an interchange format (scheduler handoff, studies, timelines). Nesting would bump many artifact versions and regenerate most fixtures for little consumer benefit. Facets stay an internal modelling and validation structure.
- Consequence: F2b1/F2b2/F2b3 collapse into F2c. The compatibility API (`Activity.get/put`, 20 test call sites) is removed. `to_map`/`from_map!` stay as the documented JSON boundary, not as compatibility.

## DEC-F2c-1: planned_activity.v1 facet fields derive from the Facets table; unit-interval kinds tightened
- Context: the spec declared ~45 facet fields by hand next to the `Facets` table (two declarations that could drift).
- Choice: the spec loops over a list of facet field names and takes type and range from `Facets.spec/2` (synonyms resolve to the canonical field). Table kinds of `*_success_factor`, `cloud_cover_fraction`, `blur_score` became `:unit_interval` (the spec already required 0..1), so constructors now reject out-of-range values for them. `suppressed_activity_types` stays declared by hand (table: id list; wire format: strings). Generated schema is unchanged (oracle identical).
- Codec call sites reviewed: the remaining `from_map!`/`to_map`/`to_artifact_map` uses are facade ingress (`mission_plan_activity_*` take maps), and row/JSON emission (`mission_plan.ex`, `Normalize`, `timeline_feedback.ex`); none reads fields through a round trip, so none changed.
## DEC-F6-1: Roll-forward moves to ResourceProjection; ResourceSummary owns the alias tables
- Context: ResourceSummary called ResourceProjection (`flow_report`, `capabilities`), and ResourceProjection re-normalized summary input in a separate 597-line module with its own copies of the alias tables.
- Choice: `ResourceProjection.roll_forward/3` and `ResourceProjection.summary_roll_forward_capabilities/0` replace `ResourceSummary.roll_forward/3` and the `roll_forward_*`/`public_facades` keys of `ResourceSummary.capabilities/0`. The top-package catalogue merges the two maps, so `capability_catalog` is unchanged. `ResourceSummary.alias_tables/0` is the single source of alias/token tables; `ResourceSummary.normalize_inputs/1` (non-raising) replaces `ResourceSummaryInput`.
- Consequence: dependency direction is projection -> summary. Facade `OrbitalDynamics.resource_summary_roll_forward` unchanged.
## DEC-F3-1: Timeline split by report family; shared helpers in Rows and Model; facade kept
- Context: timeline.ex (3.7K lines, 231 functions) mixed nine report families plus shared row helpers.
- Choice: `Timeline.{Report, Integrity, Diff (incl. dependency impact), Publication, Transition (single-activity lifecycle), TransitionApplication (reports/summaries), ActivityState, Preservation}`; helpers used by several families live in `Timeline.Rows`; vocabulary attributes shared by several modules and `capabilities/0` live in `Timeline.Model` (users re-declare `@x Model.x()`). `OrbitalDynamics.Timeline` stays as a delegating facade because about 600 call sites (mostly tests) use it. Mechanical split in `refactor/scripts/F3/split_timeline.exs`.
- Consequence: F7 moves the modules as they are; the facade name is revisited in F8.

## DEC-F3-2: candidate rejection vocabulary stays in planning
- Context: the brief moves candidate rejection to the top package. `Timeline.capabilities/0` (declared rejection reasons/actions, station capacity fields) and `Activity.Normalize` (token normalization) use the vocabulary.
- Choice: report building, derived reasons and summaries moved into `OrbitalDynamics.CampaignPlanner.CandidateRejection` (packages/orbital_dynamics); reason/condition/station vocabulary became `Timeline.CandidateRejectionVocabulary` in planning.
- Consequence: F7/campaign nodes may move the capabilities entries up with the catalog; the facade no longer has `candidate_rejection_report/2`.

## DEC-F3-3: callbacks left in place
- Context: dropped every Timeline-owned and Lifecycle callback (`drop_callbacks.exs`, `drop_callback_keywords.exs`).
- Left: `Timeline.*Checks` (spec validators receive Contracts validators as arguments; Contracts sit above), `Activity.Normalize.*` internal first_number/first_value/stable_activity_id? captures and `PreconditionContext` `callbacks` (F2c area).
- Choice: out of scope for F3.

## DEC-F7-1: orbital_governance depends on orbital_activity (PLAN said artifact only)
- Context: Policy rules match activities (`Policy.ActivityMatcher`), and `ApprovalRequirement`/`PolicyDecision` specs nest the `activity_context` fragment and `ActivityContextContracts`. Activity itself never uses Policy.
- Choice: governance deps `[:orbital_activity]`; activity stays at `[artifact, foundation]`. packages.exs updated. Timeline/resources still reach governance and activity as PLAN says.
- Consequence: the dependency table in PLAN.md should read `governance | activity`.

## DEC-F7-2: the lower layer of the timeline vocabulary lives in orbital_activity
- Context: `Activity.Normalize`, the lifecycle policies and the activity contracts call `Timeline.Rows`, `Model`, `Integrity`, `IntegrityAnnotation`, `ActivityState`, `Preservation`, `Report`, `CandidateRejectionVocabulary`, `CadenceImportPolicy`, `OperationalActionPolicy` and `SourceWindowNormalizationPolicy`; PLAN's activity -> timeline direction would be a cycle.
- Choice: those 11 modules (plus the new `Timeline.RevisionIdentity`, split from `RevisionReplay`) move to orbital_activity under their current names; Diff, Transition, TransitionApplication, TransitionIntegrity, Publication, RevisionReplay, feedback, checks and specs stay in orbital_timeline. `Rows.maybe_preserve_transition_application_provenance/2` moved from TransitionApplication; `CadenceImportPolicy.statuses/0` now owns the cadence status list (Policy delegates); `Timeline.Model.capabilities` is called directly instead of the `Timeline` facade from activity/governance code.
- Consequence: R2 maps them to `Orbital.Activity.Timeline.*`. A later node can fold them into Activity proper.

## DEC-F7-3: ContactDirection moved from orbital_foundation to orbital_activity
- No foundation or astro code uses it; users are activity, resources and contacts. Rename map entry `Orbital.Foundation.ContactDirection` -> `Orbital.Activity.ContactDirection` (the module was already renamed by R1).

## DEC-F7-4: ManeuverReview specs go to orbital_governance
- They are specs plus checks over policy decisions (`Policy` capabilities, `RuleMatches` fragment); the review package (G3) does not exist yet and sits above replanning. G3 may move them.

## DEC-F7-5: shared contract helpers and fragments live in the lowest package that uses them
- `Contracts.{Change,Branch,Execution,ScopedContext,ScopedDownlinkContext,ActivityContext,TimelineIntegrityEvidence}*` and the `activity_context`/`source_window` fragments: activity. `RuleMatches` fragment, `PolicyFieldGroups`, `SchemaContractField`: governance. FilterReportCount, SourceWindowLineage, SuppressedCandidate, resource_*: resources. PriorityOverride, contact/station/link_capacity contracts: contacts. Timeline contracts, protection/lifecycle/reconciliation/handoff contracts and the remaining fragments: timeline.
- Catalogues: `OrbitalDynamics.{Activity,Governance,Timeline,Link,Resources,Contacts}.ArtifactCatalog` replace `Planning.ArtifactCatalog`.
- Files keep their `lib/orbital_dynamics/...` paths; R2 moves them. `Policy` reads `priv/policy_bundles` through a path relative to its source file (`../../priv`), which R2 must adjust when it moves the file.

## DEC-F8-1: neutral scheduler-handoff vocabulary
- Context: PLAN replaces the Cadence vocabulary with a scheduler-neutral one, `provider: "cadence"` becoming data on the activity's handoff facet.
- Choice (applied by `refactor/scripts/F8/rename_vocab.py`, over code, tests, schemas, fixtures, docs): snake `cadence_import` -> `scheduler_handoff` everywhere it forms an identifier (activity facet field `scheduler_handoff`; row fields `scheduler_handoff_{status,type,id,contract,provider,adapter,adapter_version,trust_boundary}`; `scheduler_handoff_statuses`/`_status_counts`; `invalid_scheduler_handoff*`; `has_scheduler_handoff`; policy match keys); artifact family `cadence_import_manifest` -> `scheduler_handoff_manifest`; `cadence_<x>_row` row kinds -> `scheduler_handoff_<x>_row`; statuses are unchanged except `blocked_missing_cadence_import` -> `blocked_missing_scheduler_handoff`; actions `prepare_scheduler_handoff`, `review_invalid_scheduler_handoff`; built-in rule `missing_scheduler_handoff_review`; boundary strings `artifact_only_no_cadence_write` -> `artifact_only_no_scheduler_write`, `..._no_cadence_api_writes` -> `..._no_scheduler_api_writes`, `operator_review_or_cadence_adapter_must_authorize_import` -> `..._or_scheduler_adapter_...`; ContactIntent `cadence_activity_type/2` -> `handoff_activity_type/2`.
- Modules: `CadenceImport` -> `OrbitalDynamics.HandoffManifest` (children keep their names under it: ManifestRouter, ManifestBuilder, Capability, the `*Import` builders); `OperationalReadiness.CadenceImportGate` -> `HandoffGate`; every other `CadenceImport*` -> `SchedulerHandoff*` (`Timeline.SchedulerHandoffPolicy`, `Contracts.SchedulerHandoff*`, `CampaignPlanner.SchedulerHandoff{SourceReports,PressureBranches,DirectPressureBranches,FeedbackRows}`, evidence family `SchedulerHandoffManifest`); `Contracts.CadenceSourceReviewRow*` -> `SchedulerHandoffSourceReviewRow*`.
- Unrelated "cadence" (output/sample/scan/replanning cadence, in time) is untouched. The Cadence adapter vocabulary (`cadence_consumer_dry_run_adapter.v1`, `cadence_consumer_conformance.v1`, `cadence_consumer_dry_run_request.v1`) stays: it names the Cadence consumer contract, not the manifest.
- Consequence: R2/G-nodes use the new names in the renames maps (`refactor/renames/orbital_activity.exs` already updated by the script).

## DEC-F8-2: the Cadence adapter namespace is `OrbitalDynamics.Cadence` (moves to `Orbital.Cadence` in G3)
- `Adapter` (behaviour), `ConsumerConformance` (+ `.Lifecycle`) and `OuterAdmission` moved out of `CadenceImport` into `lib/orbital_dynamics/cadence/`; the public `dry_run/3`, `bounded_dry_run/4` live on `OrbitalDynamics.Cadence` (removed from `HandoffManifest`); the `consumer_conformance` block of the manifest capability moved to `OrbitalDynamics.Cadence.capability/0` (it is no longer under `OrbitalDynamics.HandoffManifest.capability().consumer_conformance`). `HandoffManifest` itself builds, routes and validates the neutral manifest; its target package is orbital_review (G1), recorded in `refactor/renames/orbital_cadence.exs`.

## DEC-F8-3: version bumps follow the exported schema
- Rule: every artifact whose exported JSON schema changed after the vocabulary rename gets the next contract version (67 contracts, `refactor/scripts/F8/` and the list in the node report), including `scheduler_handoff_manifest` (new family name, starts at `.v2` so no consumer sees a v1 of the new name) and the three schema_version-dispatched campaign artifacts. `schema_version` moves with the contract: `campaign_plan` 1->2, `campaign_repair` 2->3, `campaign_strategy` 3->4, `candidate_refresh` 1->2, `result_artifact` 1->2, `operational_readiness_report`/`quality_gate_report`/`resource_projection_flow_summary`/`validation_safety_case_summary`/`station_reservation_report` family. Router/inference/operator-review dispatch tables on `schema_version` were updated to the new numbers (plan 2, repair 3, strategy 4, result 2).
- `study_manifest.v1` -> `.v2` is the JSON Schema family of the manifest (its policy match-key vocabulary changed); the manifest's own input `schema_version` (1) is unchanged, so existing manifests still load.
- Artifacts that carry no changed field (e.g. `realized_activity.v1`, `execution_report.v1`) keep their version.
- Fixture files named `<contract>.vN.json` / `<contract>_vN.json` (study_results, equivalence, priv/observations) were renamed with their contract; `refactor/scripts/F8/bump_*.py` replay the bump.

## DEC-F8-4: pins and recorded snapshots updated after the rename
- Pinned digests changed because the artifacts they hash carry the renamed vocabulary and bumped versions: `strategy_recommendation_eligibility_test` legacy digest `bcf6c727...` -> `39783740...`, `strategy_authority_context_test` legacy digest `5314397f...` -> `7dded756...`, `GoldenArtifactTest` repair id / strategy id (regenerated `leo_constellation_campaign_{repair_v2,strategy_v3}.json`), the pinned local-search source-evidence registry id in `docs/feature_set/level5_workflow.md` (`eee800f7...` -> `20f9144c...`), and the hash ids inside `orbital_evidence/priv/reference_fixtures` (timeline revision ids). The oracle diff (classified over all 29K changed paths) shows only renames, version bumps, sort-order and derived-hash consequences.
- Sort order: strings that sort differently under the new spelling (`scheduler_handoff` after `operator_review`, `rows` before `scheduler_handoff_manifest`) reorder id lists, field lists (`manifest_field_reference.fields`) and strategy branch order. Checked-in lists that were sorted before were re-sorted by `refactor/scripts/F8/fix_*.py`; the key paths used with `get_in/update_in` were restored by hand (the text fixer cannot tell them apart).
- Tests that used a stale `X.v2` as an invalid mutation of a `.v1` artifact (`contact_intent.v2`, `timeline_diff_report.v2`, `schema_version 2`) now use `.v1` / `1`.
- `test/fixtures/equivalence/operational_readiness_report.v2.json` was re-recorded from the spec validator (`refactor/scripts/F8/rerecord_readiness_snapshot.exs`): the evenly spaced sample of base artifacts (found in `study_results`) changed with the regenerated study results, so the retired validator's per-base outcomes no longer line up. The mutation outcomes are unchanged in kind. The spec was proven equivalent in C5g; this snapshot no longer is an independent check for that one contract.
- `study_manifest.v2` (JSON-schema family of the manifest) keeps the manifest input `schema_version` at 1: that number versions the user-authored manifest, not the exported schema.

## DEC-R2-1: mix task names after rename barrier 2
- Only task in the seven R2 packages: `orbital_dynamics.policy.export` (orbital_governance, module `Mix.Tasks.OrbitalDynamics.Policy.Export`) -> `orbital.policy.export` (module `Mix.Tasks.Orbital.Policy.Export`, file `lib/mix/tasks/orbital.policy.export.ex`). References updated in the oracle job (`policy_bundles`), oracle README, dynamics README and docs. Its test stays in orbital_dynamics (file renamed to `orbital.policy.export_test.exs`, module name unchanged), as with the R1 lint test.
  | old | new |
  |---|---|
  | orbital_dynamics.policy.export | orbital.policy.export |

## DEC-R2-2: R2 map corrections and identity entries
- `orbital_governance.exs` had two junk entries from a bad regex in F7 (`Orbital.Governance -> Orbital.Governance.ce`, `UnsupportedEvidence -> Orbital.Governance.nce`): removed; the nested `AuthorityContext.UnsupportedEvidence` is covered by the `AuthorityContext` prefix.
- Four test modules (`*ArtifactSpecsTest`, `ResourceContractsEquivalenceTest`) and `CommandDeliveryTest` (the orbital_contacts test that lived under `MissionAnalysis.Scheduling`, renamed to `Orbital.Contacts.CommandDeliveryTest`) got entries.
- The eight `Communications.*Test` modules still in orbital_dynamics (command window, contact allocation/contention/filter/intent, downlink link budget, link capacity, station calendar) had F5/F7 map entries that would have renamed top-package tests into `Orbital.Contacts.*`/`Orbital.Link.*`. They were removed from the maps and `keep.exs` now holds identity entries for them plus `OrbitalDynamics.TimelineFeedback.ReportSpec` (top-package specs under the renamed `TimelineFeedback` prefix). R1's four keep entries no longer apply and were dropped. Drop the new ones in R3.
- Files whose path did not follow their module (spec `x_spec/x_spec.ex`, `x_checks.ex` holding `X.Checks`) were moved to the path of their new module (`refactor/scripts/R2/move_mismatched.py`, 75 files).

## DEC-R2-3: governance policy bundles resolved with `Application.app_dir/2`
- `Orbital.Governance.Policy` read `priv/policy_bundles` at compile time through `Path.expand("../../priv/...", __DIR__)`, which broke when the file moved one level deeper. It now uses `Application.app_dir(:orbital_governance, "priv/policy_bundles")` (works at compile time because the app's `_build` dir is on the code path). No other `__DIR__`/`priv` path in lib/ of the seven packages. One test fixture path in orbital_resources (`../fixtures` -> `../../fixtures`) moved with its test.

## DEC-R2-4: layers.exs rewrite
- `refactor/scripts/R2/rewrite_layers.py` (R1's script with rename detection at 10%, ties resolved to the first layer like the checker, and entries kept when another layer has a path between them and their cover). Result: `Checks` files that moved under `*_spec/` keep their old layer through explicit paths; the `contracts` layer in activity/contacts/governance/resources/timeline, which was a dead duplicate of an `ops_planning` path (the first layer wins ties), is now an empty `paths: []` (behaviour unchanged; a later node can give contracts their own layer).

## DEC-C6u2-1: the campaign hub is dissolved into per-spec Checks modules; embedded artifacts become `contract/1` fields
- Context: `CampaignArtifactValidation` passed ~160 helpers to `CampaignPlanContracts`, `CampaignRepairContracts` and `CampaignStrategyContracts` as keyword lists (`callbacks:`), and re-validated every embedded artifact (resource reports, command window, operator review package, handoff manifest, ...) by calling the validator of its family although the embedded contract is itself a registered spec.
- Choice: the hub is deleted. `CampaignPlanSpec.Checks`, `CampaignRepairSpec.Checks`, `CampaignStrategySpec.Checks` and `StrategyRecommendationSpec.Checks` (the former `*Contracts` modules, `git mv`) call every helper directly (`refactor/scripts/C6u2/inline_callbacks.py` rewrote the repair module mechanically; plan, strategy and recommendation by hand). The three campaign specs declare their embedded artifacts as `contract("x.v1")` fields and `semantic_checks: :after_own_primitives`, so cross-field and replay checks still report next to a failing embedded artifact (as before). The exported schemas are unchanged: every contract was already listed in `nested_contracts`, and `contract/1` fields export `{"type": "object"}` like the `:map` fields they replace. Embedded artifacts that the hub validated with extra arguments or at `source_*` paths that have no spec field of their own (the ~120 `source_*` timeline/contact/provider fields of the repair) keep their direct calls.
- Fields not converted: `campaign_plan.timeline_activity_precondition_summaries` (a `list_of(contract(..))` adds an `items` schema, which the exported `campaign_plan.v2` schema does not have), the nested-fragment `scheduler_handoff_manifest` of `campaign_strategy.v4` (fragment typed, DEC-C6u-2).
- Consequence: the dropped hub entry points `validate_delta_artifact` / `validate_recommendation_artifact` had no callers.

## DEC-C6u2-2: remaining spec bridges become `*.Checks` modules next to their spec
- Resource specs (`resource_projection_report`, `resource_projection_flow_summary`, `resource_filter_report`, `resource_filter_summary`): `ResourceValidation` is deleted; the four `*Contracts` entry validators moved to `ResourceProjection.{ReportSpec,FlowSummarySpec}.Checks` and `ResourceFilter.{ReportSpec,SummarySpec}.Checks` and call their helpers directly (no validator arguments; PolicyValidation and StableIdValidation are called by name). The shared review-status row check is `Orbital.Resources.Contracts.InvalidInputChecks`.
- Their top-level primitive checks (required fields, types, integer counts, stable-id lists, schema_contract/model constants) were dropped by `refactor/scripts/C6u2/prune_primitives.py`; the recorded snapshots (`orbital_resources` `ResourceContractsEquivalenceTest`) verify that the specs derive them (a missing derivation would show as `missing_in_new`).
- `contact_filter_report`: the spec was already fully derived, only its count helper was a `*Contracts` module. `FilterReportCountContracts` became `Orbital.Resources.ResourceFilter.ReportCounts` (shared by the resource and contact filter specs). The dead dynamics `ContactFilterReportContracts` was deleted; `CandidateRefreshChecks` validates its embedded filter reports through `Catalog.validate_embedded`.
- `source_window_lineage`: `SourceWindowLineageContracts` moved to `Orbital.Resources.SourceWindowLineage.Checks` (it also serves embedded `source_window` rows of many artifacts).
- `operator_review_package` / `scheduler_handoff_manifest`: `OperatorReviewValidation` / `SchedulerHandoffValidation` became `OperatorReview.PackageSpec.Checks` / `HandoffManifest.ManifestSpec.Checks`; the row-level callback tables of the review rows and handoff rows (`*RowCallbacks`, about 1500 lines) are not rewritten here (follow-up).
- `strategy_branch_checks` checks its embedded projection report with `Catalog.validate_embedded("resource_projection_report.v2")` (the same contract as before; `strategy_branch` keeps the semantic family validators for the other embedded artifacts, DEC-C6u-2).
- How bridges are recognised: `refactor/scripts/C6u2/find_bridges.py` lists specs whose `semantic_checks/2` names a module ending in `Contracts` or `Validation` (other than `PrimitiveValidation`). It reports none of the 12; three C6u specs still call a helper module by that name (`contact_intent` `StationCalendarContactCountContracts`, `planned_activity` `ExecutionMetricContracts`, `model_validation` `ModelValidation`); they are helper calls, not delegation to a hand validator.

## DEC-G1-1: package order evidence <- review <- campaign <- replanning (deviates from PLAN.md and the G1 orchestrator note)
- PLAN had campaign <- evidence <- replanning <- review <- cadence; the orchestrator note proposed evidence <- campaign <- replanning <- review <- cadence. The file-level graph supports a third order: review (OperatorReview, OperationalReadiness, HandoffManifest, TimelineFeedbackReport and the per-family review/handoff row specs) depends only on evidence and itself, and the planners call it to attach review sections. Evidence <- review <- campaign <- replanning leaves 9 cuts (21 line edges) against 17 (38) for the plain inversion and 31 (116) for the D4 order. cadence depends on review only. PLAN.md updated (target table, dependency table). Proposed DAG change: G2 evidence, G3 review and cadence, G3b campaign and replanning. See `refactor/analysis/G1_split_report.md`.

## DEC-G1-2: evidence reaches review through a registered behaviour; the CampaignPlanner facade is split
- U3: `Orbital.CampaignEvidence.ReviewServices` (callbacks `operational_readiness_report/1`, `timeline_feedback_report/3`), implemented by `orbital_review` and registered through an application-env key scanned like `:artifact_catalogs`. U1: the V2/V3 entry points of `CampaignPlanner` move to a new `Orbital.Replanning` module; the facade keeps V1. U2: three files call the evidence-side delegates instead of the `CandidateRefresh` facade. Not executed in G1.

## DEC-G1-3: contracts follow their artifact and rise to the highest package they call
- 418 `Contracts.*` files get an owner by name (`split_model.py:contract_pref`) and are raised to the highest target they reference (campaign 165, replanning 187, review 53, evidence 5, dynamics 8). The placement is a proposal; the contracts node running concurrently may change it. Re-run `split_model.py --write`.

## DEC-G1-4: the G1 checker resolves `__MODULE__`
- `refactor/scripts/G1/campaign_split_check` is D4's checker plus `alias __MODULE__.Foo` resolution and nested `defmodule` names. D4's version missed 112 file edges; D4's counts are not comparable with G1's.

## DEC-ORCH-2: campaign split order and carve sequence (G1 review)
- Accepted G1's recommended order evidence <- review <- campaign <- replanning, cadence on review,
  dynamics on top: 9 residual cuts vs 17 (plain inversion) and 31 (planned). Review reads plan
  artifacts as data and is called by the planners, so it belongs below them.
- Carve sequence: G2 evidence, G3 review+cadence, new G3b campaign+replanning, then G4a.
- Evidence at ~94K lines (2x PLAN estimate) is accepted for now; a further seam (e.g. per-family
  sub-packages) is a follow-up after M4, not a blocker.
- The 28 contract files placed above their artifact's owner follow the move map; G3b lists them as
  follow-ups to push down once their upward calls are removed.
- U3 behaviour `Orbital.CampaignEvidence.ReviewServices` registered via app env: approved.
- `CandidateRefresh.ValueEncoding` (private copy of Artifact.Encoding, float-returning
  `numeric_value/1`) is a BF candidate requiring an oracle run.


## DEC-G2-1: ReviewServices behaviour and registration (U3)
- `OrbitalDynamics.CampaignEvidence.ReviewServices` (renamed `Orbital.CampaignEvidence.ReviewServices` by R3) declares `operational_readiness_report/1` and `timeline_feedback_report/3` and dispatches to the module listed under the `:campaign_evidence_review_services` app env key of any loaded application (first by application name; same scan as `Orbital.Artifact.Catalog.catalogs/0`). It raises `ArgumentError` with the registration hint when none is registered.
- Until orbital_review exists, `orbital_dynamics` registers `OrbitalDynamics.ReviewServices` (lib/orbital_dynamics/review_services.ex), which calls `OperationalReadiness.report/1` and `TimelineFeedbackReport.reconcile/3`. G3 moves it to orbital_review and changes the env owner.
- Consequence: evidence's own test suite has no implementation loaded; none of its 70 moved tests exercises these two paths (all 159 pass). Tests that do belong to dynamics/review.

## DEC-G2-2: evidence package registers no artifact catalogue
- The move map assigns evidence only five hand-written contract helper files (`Contracts.SourceEvidenceContracts`, ...), no `Orbital.Artifact.Catalog` spec modules (the `CentralCatalog` entries are all campaign, replanning or dynamics). So no `ArtifactCatalog` or `:artifact_catalogs` env was created; `CentralCatalog` is unchanged and no schema bundle changes.

## DEC-G2-3: single layer, namespace cycles allowed (BUG-G2-1)
- The package `layers.exs` has one layer covering `orbital_dynamics/` with `namespace_cycles: false`; see BUG-G2-1.

## DEC-G3-1: review and cadence register no artifact catalogue
- The move map assigns review and cadence only helper/check/row modules; every catalogued `*Spec` module of the review artifacts (`OperatorReview.PackageSpec`, `OperationalReadiness.ReportSpec`, `HandoffManifest.ManifestSpec`, `TimelineFeedback.ReportSpec`, ...) is placed in campaign or replanning (contracts rise to the highest package they call, DEC-G1-3). So no `ArtifactCatalog` was created and `CentralCatalog` is unchanged; G3b creates the catalogues where those specs land. Schemas regenerate unchanged.

## DEC-G3-2: ReviewServices implementation lives in orbital_review; registered from its mix.exs
- `OrbitalDynamics.ReviewServices` moved to `packages/orbital_review` (renamed `Orbital.Review.ReviewServices` by R3; entry added to `refactor/renames/orbital_review.exs`). `:campaign_evidence_review_services` is now set in orbital_review's `mix.exs`; orbital_dynamics no longer sets it and depends on orbital_review and orbital_cadence.

## DEC-G3-3: review deps are evidence and optimization only
- `packages.exs`: `orbital_review` deps changed from `[:orbital_replanning]` to `[:orbital_campaign_evidence, :orbital_optimization]` (G1 report section 7); compiles and gates green with just those.

## DEC-G3b-1: U1 split: `OrbitalDynamics.Replanning` entry module, `RepairOrchestration.repair/1` breaks the cycle
- `repair/1,2`, `repair!/1`, `repair_from_file!/2`, `strategy/1`, `strategy!/1`, `strategy_from_file!/2` and `request_validation_report/3` moved from `OrbitalDynamics.CampaignPlanner` to `OrbitalDynamics.Replanning` (orbital_replanning; target `Orbital.Replanning`, in the renames map). The facade in orbital_campaign keeps V1 (`build`, `build_with_local_search`, four `*_model_limits`). `request_validation_report` moved too because it validates V2/V3 request files only. `StrategyOrchestration` now passes `&RepairOrchestration.repair/1` (new, normalize + run) instead of calling the facade, so there is no replanning-internal cycle through the entry module; `Replanning.repair/1` calls the same function. Callers retargeted by `refactor/scripts/G3b/retarget_callers.py` (orbital_dynamics.ex, 9 test files, `test_support.ex`). The string `"created_by" => "CampaignPlanner.strategy"` in artifact content is deliberately unchanged.

## DEC-G3b-2: artifact catalogues for campaign and replanning; four aggregators stay in CentralCatalog
- `OrbitalDynamics.Campaign.ArtifactCatalog` (32 specs) and `OrbitalDynamics.Replanning.ArtifactCatalog` (7 specs) are registered in their `mix.exs`; they are generated from the rename maps by `refactor/scripts/G3b/catalogs.py` (`Orbital.Campaign.ArtifactCatalog` / `Orbital.Replanning.ArtifactCatalog` after R3). `CentralCatalog` keeps only `CampaignPlanSpec`, `CampaignRepairSpec`, `CampaignStrategySpec`, `StrategyRecommendationSpec` (the aggregators that the move map keeps in orbital_dynamics). `study_manifest_sections: [CandidateRefresh.ManifestSection]` moved to orbital_campaign's `mix.exs`. Exported schemas: no diff.

## DEC-G3b-3: shared source-reports schema file moved to orbital_campaign priv
- `candidate_refresh_spec/source_reports.schema.json` is read at compile time by `CandidateRefreshSpec` (orbital_campaign) and by `CampaignRepairSpec` (stays in orbital_dynamics), so a `__DIR__`-relative path cannot serve both. It now lives at `packages/orbital_campaign/priv/schemas/candidate_refresh_source_reports.schema.json` and both specs use `Application.app_dir(:orbital_campaign, ...)` (as DEC-R2-3). The one-line edit to `campaign_repair_spec.ex` is the only touch to a file C6u2 may change.

## DEC-G3b-4: support-bound tests stay in orbital_dynamics
- 12 of the 61 tests the map assigns to campaign/replanning load dynamics-only test support (`TestSupport`, `support.exs`, the strategy fixture) or call `Schema`/`Contracts` validators; they stay for G4b3 (listed in the node report). Their rename entries are not in the renames maps. 40 tests moved (37 campaign, 3 replanning).
## DEC-BF4-1: `link_capacity_report.assumptions.downlink_rate_mb_s` reports the numeric rate the planner used (BUG-INT-6)
- Context: the campaign planner's `ActivityCandidate` parses `scoring_policy.downlink_rate_mb_s` with `ScalarValues.numeric_or_nil` (strings such as `"2.0"` are accepted and used: `estimated_throughput_mb == 140.0`), but `LinkCapacity.report` copied the raw policy value into `assumptions.downlink_rate_mb_s`. A manifest-style policy with string numbers therefore produced a report whose assumption (`"2.0"`) disagreed with the rate actually used, and the `link_capacity_report` spec (`:number`, not nullable) rejected it.
- Choice: the producer was wrong, the spec is right. The report now carries `Encoding.numeric_value(policy["downlink_rate_mb_s"]) || 1.0` (numbers and numeric strings parse, anything else falls back to the documented default 1.0), i.e. the effective rate. The field stays a required, non-null number.

## DEC-BF4-2: certificate error-path expectations follow the spec-derived validators (BUG-C7-1)
- Context: DEC-C5a-4 made `local_search_optimization_certificate.v1` spec-derived with the 1,588-line replay checker bridged behind the shape checks; replay checks (content identities, `$.id`) run only on a well-formed certificate. Four tests still carried pre-C5a expectations.
- Engine change (kept, `orbital_artifact`): a struct is a carrier, not a JSON object. `Spec.Validator` now reports a struct value of an object/nested field once, as `must be a map` at the field path (`$.claim`), instead of listing `__struct__` and every struct field as undeclared keys. That is the typed path the observation test wants.
- Test updates (justified, each still asserts the behaviour that exists): (a) fixture test multi-corruption no longer expects `$.id` (identity replay is skipped when leaves are malformed); (b) "non-JSON certificates report identity as unverifiable" asserts the `$.id` "cannot verify identity" issue on the replay checker (`ContractChecks.validate/3`) and the typed leaf error on the public contract; (c) "one hostile leaf ..." accepts shape errors at or below the expected path (a closed row reports its undeclared key as `$.evaluations[2].unexpected`) and asserts the identity paths on the replay checker, which it already did; (d) "issue budget" requires the exhausted/truncated marker exactly once when the list hits the bound (replay checker, 1000 malformed rows) and at most once for spec-derived reports that stay within the JSON safety limits (25 large-key bounds produce 50 issues, no truncation needed).

## DEC-BF4-3: spec validator caches per validation, not globally; facet name tables are compile-time constants
- `Spec.Validator` resolves lazy vocabulary / constant sources and compiles `pattern:` regexes once per outermost validation call, in the process dictionary, cleared when that call returns (so registries and reloaded code are never stale across calls). It also skips building `"$.a.b"` path strings for valid scalar values and valid scalar list items (`quick_valid?/2`), and accepts a literal-list enum value without resolving the list. Issue output is unchanged (oracle identical).
- `Orbital.Activity.Facets.flat_names/0` and `synonyms/0` are module attributes (they were recomputed by a comprehension on every call, and `Activity.capabilities/0` appended a 1000-name list to it on every call; validators call `Timeline.Model.capabilities/0` per row). `Activity` keeps `preserved_fields` as a compile-time attribute.

## DEC-G4a-1: thin facade keeps eight functions; removed ones live in a test-only compat shim until G4b
- Kept in `OrbitalDynamics`: `validate_artifact/2`, `schema_validation_report/2`, `artifact_contracts/0`, `artifact_json_schema/1`, `artifact_json_schema_bundle/0`, `capability_catalog/0`, `capability_catalog_artifact/0`, `run_study/2` (2516 -> about 270 lines). The catalogue aggregation is `Orbital.Artifact.Catalog` over `:artifact_catalogs` (`CentralCatalog`, `SpecCatalog` stay registered in this package's `mix.exs`); no new module.
- The other 267 public function names (426 name/arity pairs counting default-argument arities: 288 direct, 138 not) are removed. `packages/orbital_dynamics/test/support/facade_compat.ex` (`OrbitalDynamics.FacadeCompat`) is generated from their original bodies by `refactor/scripts/G4a/facade_split.exs`; 246 test files were rewritten to call it (`rewrite_test_callers.py`). G4b1/2/3 retarget callers and delete the shim.
- G4b handoff: `refactor/analysis/G4a_facade_removed.exs` maps `{old_fun, arity} => {Module, fun, arity}` for every pure argument-forwarding delegation (verified exported); `refactor/analysis/G4a_facade_removed_nondirect.exs` holds the original source of the rest (pipelines, bang/non-bang pairs, multi-clause, argument shaping). Module names there are current (`OrbitalDynamics.*`); apply the renames maps after R3.
- Markdown docs that named removed facade functions were retargeted to the package API (`retarget_docs.exs`, direct entries only).
- Left alone on purpose: the capability catalogue's `optimizer.public_facades` list still names `explainable_local_search` etc. (artifact content; changing it would alter `capability_catalog.v1` output), and `Orbital.Astro...validation_records` still cites `OrbitalDynamics.atmospheric_drag_acceleration/4` in artifact text. Fix when the capability shape is next versioned.

## DEC-G4a-2: mix tasks renamed `orbital.<area>.<task>` when they move; schema and capability tasks stay
- old -> new: `orbital_dynamics.benchmark` -> `orbital.bench.propagation`; `orbital_dynamics.benchmark.report` -> `orbital.bench.propagation.report`; `orbital_dynamics.study.benchmark` -> `orbital.bench.study`; `orbital_dynamics.study.benchmark.report` -> `orbital.bench.study.report` (orbital_bench); `orbital_dynamics.study.run` -> `orbital.studies.run`; `orbital_dynamics.study.demo` -> `orbital.studies.demo` (orbital_studies); `orbital_dynamics.campaign.lint` -> `orbital.replanning.lint`; `orbital_dynamics.campaign.run` -> `orbital.replanning.run` (orbital_replanning).
- Stay in orbital_dynamics (they need the central `Schema` or the full capability catalogue): `orbital_dynamics.schema.export`, `.schema.lint`, `.manifest.schema.export`, `.manifest.reference`, `.capabilities`.
- The campaign tasks used `Schema.validate_artifact/2`, which is `Orbital.Artifact.Catalog.validate/2`; they call that directly now. The oracle jobs (`tools/orbital_oracle/lib/orbital_oracle/jobs.ex`) keep running in the orbital_dynamics cwd; the moved tasks are visible there because dynamics depends on studies, replanning and (dev/test) bench. The `lint_task` text inside `campaign_request_lint.v1` artifacts names the new task (declared in oracle_expected.md).
- Tests of the campaign tasks stay in orbital_dynamics (they read `studies/*.json` of this package); G4b3 moves them. Tests of the other moved tasks moved with them.

## DEC-G4a-3: benchmarks to orbital_bench; dynamics depends on bench for dev/test only
- `Benchmark.*`, `OperationalScale`, their tests and `Benchmark.Study.ReportSpec` (own `OrbitalDynamics.Benchmark.ArtifactCatalog`, registered in bench `mix.exs`) moved to orbital_bench, which has no upward dependency (it needs astro, studies, propagators_nx, exla optional).
- orbital_bench is dev/test only, so a release of orbital_dynamics no longer carries `study_benchmark.v1` in its catalogue; `capability_catalog/0` includes `reporting.study_benchmark` only when the module is loaded (apply/3, so no undefined-module warning). orbital_dynamics lists bench as `only: [:dev, :test]`.
- orbital_bench gained `mix.lock` (copy of orbital_propagators_nx's: nx, complex, telemetry, exla, xla, fine, elixir_make, nimble_pool) and an `exla` optional dep so the EXLA benchmark tests run there. A fresh checkout needs `mix deps.get` in packages/orbital_bench.
- `report_test` of `Benchmark.Study.Report` stays in dynamics (it reads this package's `study_results/` through `OrbitalDynamics.Validation.BenchmarkFixtures`); G4b1 moves it with the fixtures.

## DEC-G4a-4: other leftovers distributed; what the top keeps
- To orbital_studies: `Schema.StudyManifest.FieldReference`, `FieldReferenceSpec` (+ `.Checks`), catalogued in `Orbital.Studies.ArtifactCatalog`. To orbital_campaign: `StudyResultArtifact.DynamicsExtension` (it contributes candidate refresh and campaign plan sections), registered in campaign `mix.exs` under `:study_result_artifact_extensions`; its `Schema.validate_artifact` became `Orbital.Artifact.Catalog.validate`.
- Stays in orbital_dynamics: the facade, `Schema` and `Schema.*` (export, lint, report, identity scopes, migration report and specs, `StudyManifest` + `SchemaDocument`, which call `Schema`), `Validation` (needs `Schema.MigrationReport`), `CapabilityCatalogSpec`, `SpecCatalog`, `Contracts.CentralCatalog`, `Contracts.Inference` (names contract versions of artifacts from many packages), `Contracts.SchemaOperationsValidation` (validates `Schema` reports), and the five campaign aggregator specs (C6u2).
- Studies result tests need a validating extension, which only campaign registers; orbital_studies' test_helper registers `Orbital.Studies.TestSupport.CatalogValidationExtension` (catalogue-only validation). Production behaviour is unchanged.
- Pruned dynamics deps that are only transitive: orbital_campaign_evidence, orbital_lineage.

## DEC-G4a-5: the oracle project depends on orbital_bench explicitly
- Dependencies of a dependency are loaded as env :prod, so orbital_dynamics' `only: [:dev, :test]` bench dep is invisible to the oracle project; without it `study_benchmark.v1` left the schema bundle and the checked-in benchmark artifacts failed lint. `tools/orbital_oracle/mix.exs` lists `orbital_bench`. Any other dev tool or app that needs the benchmark contracts (the workbench) must do the same.

## DEC-G4b2-1: ops tests mostly stay in orbital_dynamics; `Schema.validate_artifact` retargeted to `Orbital.Artifact.Catalog.validate` only for tests that move
- Context: nearly every governance/activity/timeline/resources/contacts test also needs top-package code (`OrbitalDynamics.Schema` json_schema/identity_policy, `HandoffManifest`/`OperatorReview` in review, `Validation.*` fixtures, schema export tasks, or the shared `study_results/` fixtures). `Schema.validate_artifact/2` is a pure delegate to `Orbital.Artifact.Catalog.validate/2`.
- Choice: tests that only need the package plus `validate_artifact` were retargeted to the Catalog call and moved (`timeline_lifecycle_state_test` to orbital_timeline, `resource_summary_test` to orbital_resources). Tests with other `Schema`/review/fixture needs stay and only drop FacadeCompat. The three contacts tests that read `study_results/*.json` (`communications_report_fixtures`, `contact_allocation_report_contracts`, `link_capacity_summary_empty_ids`) stay because that fixture directory is shared with oracle jobs and many other tests; moving them would need a fixtures package or cross-package paths.
- Consequence: once `Schema`/`HandoffManifest`/fixtures are distributed (post-G4), the STAY-MINE list in `refactor/analysis/G4b2_test_classification.txt` is the move list.

## DEC-ORCH-3: test relocation is gated on fixtures and Schema helpers (G4b2 review)
- G4b2 moved only 2 of 55 ops-package tests. The rest need the top package's `Schema` helpers
  beyond `validate_artifact`, review modules, `Validation.*` fixtures, or the shared
  `study_results/*.json` fixtures.
- Accepted for M4: the shim callers are retargeted, so no test depends on the removed facade.
- Follow-up node G4c (after M4): move shared `study_results` fixtures into a dev/test-only
  fixture location that lower packages can read, and retarget `Schema.*` test helpers to
  `Orbital.Artifact.Catalog`. Then move the STAY-MINE rows of the G4b*_test_classification files.
## DEC-G4b3-1: shared test support lives in the lowest package that needs it; higher packages add its directory to elixirc_paths(:test)
- Node: G4b3
- Dynamics `CampaignPlanner.TestSupport` and the pressure fixtures moved to orbital_replanning/test/support (they call `Replanning`); `LocalSearchSupport` and `SourceReportInputProvenanceFixture` to orbital_campaign/test/support. Path deps compile with the prod env, so a lower package's test/support is not visible to a higher one; replanning and dynamics therefore list the lower support directories in `elixirc_paths(:test)` as absolute `Path.expand(.., __DIR__)` entries (relative `..` paths fail in Mix). No support package was created. `Code.require_file("support.exs")` shims are dropped from moved tests; the .exs shims stay for tests still in dynamics.
## DEC-G4b3-2: tests reading checked-in `studies/`, `study_results/`, `schemas/`, running dynamics mix tasks, or using `Schema.json_schema|identity_policy|contract(s)|lint_file`, `Validation`, `capability_catalog` stay in dynamics
- Node: G4b3
- Those fixtures are shared with docs, oracle and golden tests; relocating them is a separate step. `Schema.validate_artifact` and `OrbitalDynamics.validate_artifact` are retargeted to `Orbital.Artifact.Catalog.validate`, `OrbitalDynamics.run_study` to `Orbital.Studies.Runner.run`, so those tests move.
## DEC-C6u2-3: engine and checks tolerate what `:after_own_primitives` newly lets through
- `Spec.Validator` reports an issue once when the semantic checks repeat it (same path and message; the internal nested marker is ignored). With `:after_own_primitives` the campaign checks run beside failing nested rows they also inspect, which doubled the "must be one of" messages of rows (tests assert exactly one).
- `CampaignPlanSpec.Checks` does not repeat the activity validator's "must be a map" for an absent `source_window` / `scheduler_handoff` (the spec says "is required"), and `CampaignPlanActivitySchedulerHandoffContracts` ignores a null or list envelope (the spec reports the type).
- Paths of embedded-artifact errors are now rooted at the field (`$.objective_tradeoff_report.tradeoffs[0]`, `$.constraint_report.row_count`, `$.optimizer_contract.assumptions`, `$.score_term_report.rows[0]`), where the old callbacks reported them at `$` (a defect of the injected validators, which ran with the embedded artifact as root). Four schema tests that asserted the old root paths were updated to the field-rooted paths; no assertion was weakened.
- `SchemaOperationsValidation` (a 25-line catalogue wrapper) moved to orbital_replanning, next to its only caller (`CampaignRepairSpec.Checks`), after G3b split the packages.
## DEC-G4b4-1: `public_facades` stays in the capability catalogue as operation identifiers; the test checks its shape, not exports
- Node: G4b4 (resolves BUG-G4a-1)
- Context: 22 package capability modules advertise `public_facades: [...]`; since G4a those names are no longer functions of `OrbitalDynamics`. Dropping the key or renaming it to package API names changes artifact content (capability_catalog, validation_reference_fixtures, evidence observations) and ~40 test files assert the lists.
- Choice: keep the lists unchanged (no artifact change, no oracle diff). They are documented as stable operation identifiers of the capability artifact. The `capabilities_test` check no longer requires them to be exported from `OrbitalDynamics`; it asserts each list is non-empty, unique and atom-valued. The `FacadeCompat` clause is gone with the shim.
- Consequence: a future capability-catalogue redesign may replace `public_facades` with `{module, function, arity}` entries (oracle-declared change); nothing depends on that now.
## DEC-G4b4-2: `CentralCatalog` deleted; its `infer/2` moved into `OrbitalDynamics.SpecCatalog`
- Node: G4b4
- With the four campaign aggregator specs registered in orbital_campaign (campaign_plan) and orbital_replanning (campaign_repair, campaign_strategy, strategy_recommendation), `CentralCatalog` held no contracts. The wrapped-artifact inference it supplied (`Contracts.Inference.resolve/3` over the aggregate) is a genuine top-package job, so it now lives in `SpecCatalog`, the only catalogue orbital_dynamics registers.
## DEC-G4b4-3: a test moves to the lowest package whose loaded catalogues cover every contract it names
- Node: G4b4
- `classify.py` adds the owning package of every `"name.vN"` literal in a test to the package set; the operator_review and campaign_planner strategy/repair tests therefore land in orbital_replanning (which owns `operator_review_package.v2`, `campaign_strategy.v4`, `campaign_repair.v3`), not orbital_review.
## DEC-G4b4-4: campaign-plan-family inference lives in the owning catalogues; `Catalog.infer` probes loaded catalogues only
- Node: G4b4
- `OrbitalDynamics.Contracts.Inference` recognised campaign_plan (wrapper, `campaign_planner.v1`), campaign_repair and campaign_strategy artifacts. Tests moved to orbital_replanning/campaign have only those catalogues loaded, so `Campaign.ArtifactCatalog.infer/2` now recognises plans and `Replanning.ArtifactCatalog.infer/2` repair and strategy (same rules, removed from `Inference`). `SpecCatalog.infer/2` returns `:pass` for what it does not recognise so later catalogues can try (the error comes from `default_infer`). `Orbital.Artifact.Catalog.infer` calls `Code.ensure_loaded?` before `function_exported?(catalog, :infer, 2)` (an unloaded catalogue module was silently skipped).
- Remaining inference rules in dynamics (execution_report/result_artifact wrappers, candidate_refresh, accepted_planning_state, proposed_contact, study_benchmark, manifest_field_reference) still belong to their owners; moving them is a follow-up when a moved test needs one.

## DEC-R3-1: R3 applies the maps with a replay-only keep list; `refactor/renames/keep.exs` is emptied
- Node: R3
- 48 test/support modules that stay in `orbital_dynamics` sit under prefixes the R3 maps rename (`CampaignPlanner.*Test`, `OperatorReview.*Test`, ...). Identity entries for them are generated by `refactor/scripts/R3/top_covered.py` into `refactor/scripts/R3/keep.exs` (used only by `apply_rename.sh`). The six `Validation.CandidateRefresh*ReplayFixtures` entries were removed from `orbital_campaign.exs` (those fixtures stay in dynamics test/support and conflicted with the identity entries). `refactor/renames/keep.exs` is now `[]`.
- Added `OrbitalDynamics.CampaignEvidence` -> `Orbital.CampaignEvidence` (namespace with no module of its own; aliases of it were not renamed) and `Contracts.SchemaOperationsValidation` -> `Orbital.Replanning.Contracts.SchemaOperationsValidation`.

## DEC-R3-2: top-package tidy
- Node: R3
- `OrbitalDynamics.Contracts.Inference` -> `OrbitalDynamics.SpecCatalog.Inference` (its only caller), the `contracts` layer and directory removed from `orbital_dynamics/layers.exs`. Test modules renamed to match their files: `Mix.Tasks.Orbital.Policy.ExportTest`, `Mix.Tasks.Orbital.Study.LintTest`, `OrbitalDynamics.Schema.SchedulerHandoffRowContractsTest`.
- The top package keeps the `OrbitalDynamics` namespace and `lib/orbital_dynamics` (facade, Schema, SpecCatalog, Validation, CapabilityCatalogSpec).

## DEC-R3-3: prose in other packages
- Node: R3
- Error messages and comments naming `OrbitalDynamics.*` were updated to the real module (`Orbital.Foundation.Frame`, `Orbital.Activity`, `Orbital.Astro.Scenario`, ...); the Astro supervisor name is `Orbital.Astro.Supervisor`.
- Left unchanged because they are artifact content (reference fixtures / evidence text, "artifact content must not change"): `Assurance.Validation.ModelAcceptanceReport` reason string, `Astro.Propagators.ValidationRecords` evidence line, two Orekit comparison strings in `orbital_evidence`. The two `Astro.Scenario` ArgumentError messages are also unchanged: the BEAM md5 of the executable modules is part of `refresh_id` hashes (`CandidateRefresh.ExecutionPolicy.Executables`), so any edit to `scenario.ex` changes candidate-refresh ids.

## DEC-BF5d-1: row contracts move to orbital_replanning instead of nested contract() specs
- Node: BF5d
- Context: `OperatorReviewRowContracts`, `SchedulerHandoffRowContracts` and `SchedulerHandoffSourceReviewRowContracts` lived in orbital_review but needed helpers from campaign, governance, timeline and replanning, so every helper was injected as a keyword list (`*RowCallbacks`, 131/89/86 entries).
- Options: (a) nested `contract()` specs per row (the row shapes are not catalogue artifacts, so this changes exported schemas); (b) keep the modules where they are and invert the dependency with behaviours; (c) move the modules to the only package that calls them and call helpers directly.
- Choice: (c). Each module has exactly one caller (the replanning `Checks` for the package or manifest). They are now `Orbital.Replanning.Contracts.*RowContracts`; `scripts/BF5d/inline_row_callbacks.py` resolved every callback name to its capture and rewrote the call sites. The four callback modules and the keyword tables in both `Checks` are gone. `ReviewRowLinkContracts.validate/3` is called directly instead of through `PackageSpec.Checks.validate_row_links/3`.
- Consequence: no engine change. Orbital.Review no longer holds row-level contracts for these artifacts.
## DEC-BF5c-1: `CandidateRefresh.ValueEncoding` replaced by `Orbital.Artifact.Encoding`; two functions stay as `Common.TokenEncoding`
- Node: BF5c
- `stable_id_or_nil`, `stringify_keys`, `encode_value`, `numeric_value` (-> `numeric_or_nil`) and `compact_nil_values` (-> `compact_map`) now call `Orbital.Artifact.Encoding` (`stringify_keys_preserving_lists` -> `Encoding.stringify_keys`). Differences of the old copy that vanish: dates/times encode as ISO 8601 instead of struct maps, `:null` encodes as `nil`, `encode_value([])` stays `[]` (the old copy returned `%{}`), structs go through `Map.from_struct`.
- Kept, as `Orbital.CampaignEvidence.Common.TokenEncoding`: `normalized_token/1` (lowercase/underscore token; no Artifact counterpart) and `encode_value_preserving_lists/1` (keyword lists stay lists, atoms become their name, tuples become lists), which candidate-refresh rows rely on.

## DEC-BF5c-2: where the campaign_evidence helpers went
- Node: BF5c
- `Orbital.CampaignEvidence.Common.*` is the lowest namespace (layer `common`, together with `Feedback` and four small helpers listed in `layers.exs`). `CandidateRefresh.OperationalFeedback.*` split in two: the row helpers `Families` read are `Common.OperationalFeedback.*`; the source readers that call the families are `CandidateRefresh.FeedbackSources.*`. `SourceReportSummary` (minus its `Common`/`Counts` helpers), `OperationalReadinessSourceReports`, `SourceEntries` and `TimelinePreservationInput` moved into `Families`.
## DEC-ORCH-4: P5d accepted with the separate-package variant (orbital_replanning_evidence)
- **P5d recommends** moving code by consumer instead of splitting evidence internally:
  - the 249 replanning-only files (41.5K lines) go to replanning;
  - the 24 campaign-only files go to campaign;
  - 1 review-only file goes to review;
  - the shared core and the review kernel (48K lines) stay in orbital_campaign_evidence.
- **The ownership map is accepted. The destination of the replanning-only body is not.** orbital_replanning is already about 50K lib lines, so absorbing 41.5K would make it about 91K. That is larger than evidence is today, which only moves the size problem DEC-ORCH-2 deferred.
- **Choice: a new package `orbital_replanning_evidence`** (namespace `Orbital.ReplanningEvidence`). It uses P5d's map, with `orbital_replanning` replaced for those modules, and depends on orbital_campaign_evidence plus what the moved code uses. orbital_replanning depends on it.
  - The campaign-only and review-only files move as P5d proposed.
  - The 68 replanning-only evidence tests go to the new package.
  - The two campaign tests go to replanning, or to the new package if that is the lowest one they need.
- **Resulting sizes:** evidence about 48K, replanning_evidence about 41.5K, replanning about 50K, campaign about 49K, review about 44K. No package is above about 50K.
- **Follow-up:** the 8–12K lines of declaration-shrinking (P5d section 4) after P5e.

## DEC-P5a-1: shared fixtures live in `packages/orbital_fixtures`; every package that reads them has a relative symlink
- Node: P5a (resolves DEC-ORCH-3, supersedes the "stay in dynamics" part of DEC-G4b3-2)
- `studies/`, `study_results/` and `schemas/` were `git mv`'d to `packages/orbital_fixtures/` (a dev-only package with no dependencies, `Orbital.Fixtures.root/0|path/1|directories/0`). `packages/orbital_dynamics/<dir>` and each package whose tests read them hold a relative symlink (`study_results -> ../orbital_fixtures/study_results`, created by `refactor/scripts/P5a/link_fixtures.sh`). Tests and tools keep their cwd-relative literals (`"study_results/x.json"`, many of them are also artifact *content* such as recorded paths, so a textual rewrite to a helper call was unsafe), docs, README commands, `tools/oracle` and regeneration commands (`mix orbital.studies.run ... --output study_results/..`, run in `packages/orbital_dynamics`) are unchanged and write through the link. The test of `orbital_fixtures` fails if a package keeps a real copy of a fixture directory or a link points elsewhere.
- Alternatives rejected: moving each fixture to the lowest owning package (hundreds of path rewrites, shared by docs/oracle/golden tests, many fixtures nest several packages' contracts); `File.cd!` in test helpers (global side effect).

## DEC-P5a-2: `Schema` test helpers are retargeted, whole-registry and golden-export checks stay with the top package
- Node: P5a
- `Schema.validate_artifact` -> `Orbital.Artifact.Catalog.validate`; `Schema.identity_policy()["stable_id_pattern"]` -> `Orbital.Artifact.StableIdValidation.pattern()`; `Schema.contract(n)` -> `Map.fetch(Orbital.Artifact.Catalog.contracts(), n)`; `Schema.json_schema(n)` -> new `Orbital.Artifact.JsonExport.json_schema/2` (spec-derived document with the generic compatibility and identity policy; lives in `JsonExport` because `Catalog` -> `Spec` would be a namespace cycle). The published identity policy (generated-id scopes, `IdentityScopes`) and the whole registry are top-package data, so tests that compare derived schemas with the checked-in `schemas/`, enumerate `Schema.contracts()`, or use `bundle`/`lint_file`/`validation_report`/`capabilities`, and tests naming the contracts the top package owns (`schema_validation_report.v1`, `schema_validation_batch_report.v1`, `schema_migration_report.v1`, `capability_catalog.v1`) stay.
- `refactor/scripts/P5a/classify.py` marks those as STAY with the reason; the remaining ones move to the lowest package whose closure (plus dev-only test deps, e.g. `orbital_evidence`) covers everything the test needs: module references, support modules, contracts named by literal, contracts embedded in the fixtures it reads (`P5a_contract_owners.tsv`, from the live catalogue), mix tasks run by name. Test modules take the receiving package's namespace (`OrbitalDynamics.X` -> `Orbital.<Pkg>.X`), files follow the R3 path convention; `Path.expand(.., __DIR__)` depths are rewritten.
- Test support moves with its users to the lowest package that satisfies every user and the support's own needs; higher packages (and dynamics) list the support directory in `elixirc_paths(:test)` (DEC-G4b3-1). Support module names are unchanged (`OrbitalDynamics.Validation.*Fixtures`): renaming them would touch every user and the remaining top tests.

## DEC-P5a-3: remaining inference rules live in their owners' `ArtifactCatalog.infer/2`; `OrbitalDynamics.SpecCatalog.Inference` is deleted
- Node: P5a (completes DEC-G4b4-4)
- orbital_campaign: `candidate_refresh` wrapper, bare `candidate_refresh` artifact, `proposed_contact` (by `scheduler_handoff`, unless the artifact names a registered contract itself, as before); orbital_orbit_data: `accepted_planning_state`; orbital_studies: `result_artifact.v2`, the `execution_report` wrapper, `manifest_field_reference`; orbital_bench: `study_benchmark`. Catalogue order (sorted application names) preserves the old precedence of the wrapper rules. A test that relied on "nothing infers the accepted state" (`Map.put(state, "id", 7)` invalid) now breaks `snapshot_id`.

## DEC-P5a-4: capability-catalogue assertions are lifted out of package tests
- Node: P5a
- The catalogue (`OrbitalDynamics.capability_catalog/0`) is a top-package aggregate. The assertions on it inside activity, contact allocation, station calendar, downlink budget, atmospheric drag, frame transform, J2 drag, resource projection, resource state trace and handoff manifest tests moved to `test/orbital_dynamics/capability_catalog_entries_test.exs` (a test of the top module) so the tests could move; nothing was dropped.

## DEC-P5b-1: per-field semantic checks are a field option, `check: {module, function[, extra_args]}`
- Node: P5b
- Context: the repair spec's ~76 `source_*` fields validated through a hand-written `@declared_checks` table in `CampaignRepairSpec.Checks` (BF5d), outside the spec.
- Options: (a) `check:` field option named by `{module, function, extra_args}`; (b) a spec-level list of `{field, mod, fun}`; (c) a behaviour callback per field.
- Choice: (a). The check is called as `module.function(issues, path, value, ...extra_args)` and returns the extended accumulator (the shape every existing `validate_optional_*` helper already has, so none was rewritten). `path` is `"$.field"`; `value` is `nil` for an absent field (the helpers are `validate_optional_*`). Checks run in the semantic phase, after `semantic_checks/2` and under the same `:after_primitives` / `:after_own_primitives` rule; they apply to top-level fields of the spec. The option does not enter the exported JSON Schema (verified by the schema equivalence tests and the oracle). A repeated issue is reported once by the existing de-duplication.
- Consequence: `Field` struct gains `check`; `Spec.Validator` runs them. Whole-artifact validators (92 `{:artifact, Module}` steps) and 5 value-only helpers are not field checks; they stay as a module list / pipeline steps in `CampaignRepairSpec.Checks`.

## DEC-P5b-2: `:json_term` fields with `const:` are now enforced
- Node: P5b
- The validator's quick path accepted every `:json_term` value, so `const:` on a `json_term` only reached the schema. `quick_valid?` now defers to the constraint check when the type has constraints. No existing spec used `json_term` with `const:`; the repair replacement-ranking `model`, `selection_scope` and `global_optimization` fields now use `const:` instead of `schema: %{"const" => ...}` (same exported schema), which lets the replacement-ranking contract drop its `expect_equal` steps.

## DEC-P5b-3: operator-review package and handoff-manifest contracts move into their specs' namespaces
- Node: P5b
- Context: `OperatorReviewPackageContracts` and `SchedulerHandoffManifestContracts` lived in orbital_review and received four row/summary validators as function arguments or a callbacks keyword list, because the row validators live in orbital_replanning (above review).
- Choice: as in DEC-BF5d-1, move them to the only package that calls them: `Orbital.Replanning.OperatorReview.PackageSpec.Contracts` and `Orbital.Replanning.HandoffManifest.ManifestSpec.Contracts` (inside the spec namespaces, so the layer and namespace-cycle rules hold: a `Replanning.Contracts` home would depend upward on the spec Checks). They call the review contract helpers and the row validators directly and read the capability data themselves, so `validate/3` takes `(issues, path, artifact)`. `package_callbacks/0` is gone. `refactor/renames/orbital_review.exs` targets were updated.

## DEC-P5b-4: row shapes stay in the plan/repair specs; semantic remainder stays in the Checks
- Node: P5b
- Score, target-commitment and replacement-ranking checks were pruned with the C6u2 method. What the spec cannot derive stays: `score_terms` key requirements and numeric-map values, `priority` number-or-string, duplicate selected IDs, `rank`/`candidate_diff_priority` value checks, sorted/unique/known-value rules of the pressure lists, and `ActivityContracts` rows (the activity contact-family rule is a schema `allOf` the spec validator does not enforce). `ranked_timelines[*].score_terms` is declared `:map` (with the same exported schema override) so the type check is derived.

## DEC-P5g-1: typed declarations (`:null`, `map_of key_pattern:`) instead of enforcing JSON-Schema keywords on `:json_term`
- Node: P5g
- Context: the strategy spec declared `source_evidence_registry.entries`, `counterfactual`, and the hard-feasibility `parameter_content_identity` and `evidence_bindings.*` as `:json_term` with a schema override, so patterns and `oneOf` were exported but never enforced and the eligibility Checks re-implemented them.
- Choice: declare the shapes with typed fields instead of teaching the validator to interpret arbitrary `schema:` overrides. New engine pieces: type `:null` (accepts `nil`/`:null`, exports `{"type": "null"}`), so `one_of([:null, nested(Spec)])` exports exactly the old `oneOf`; and `map_of(type, key_pattern: regex)` (validates every key, exports `propertyNames.pattern`). New fragments `CampaignStrategySpec.{ContentIdentity, EvidenceBinding, RegistryEntry, Counterfactual}`; `StrategyRecommendationSpec`'s counterfactual reuses the first two. Exported schemas are byte-identical (schema export task: no diff). `:json_term` itself is unchanged (still no pattern/`oneOf` enforcement); it is reserved for genuinely free-form values.
- Consequence: a malformed `counterfactual` or identity/binding value is now reported by the spec as "must match one of the declared alternatives" at the field, instead of per-leaf messages from the Checks.

## DEC-P5g-2: eligibility replay contract pruned to replay rules, dead schema builders deleted
- Node: P5g
- `StrategyRecommendationEligibilityContracts` keeps only replay rules (derivations from branches, policy decisions and the registry; binding/copy checks; exact model limits; canonical registry id). Its hand-built JSON-schema functions (~300 lines, no callers since the spec derives the schema) and all shape steps (closed maps, required fields, types, enums, patterns, constants, content identities, thresholds, blockers, registry entries) were removed. It is now ~680 lines, so no split was needed.

## DEC-P5g-3: produced-surface contract split by pipeline section
- Node: P5g
- `CampaignStrategyProducedSurfaceContracts` (3874 lines) is a thin entry that runs seven section modules in the original order (`RecommendationEvidence`, `EventSummary`, `BranchEvidence`, `ResourceProjection`, `FeedbackEvidence`, `RepairEvidence`, `ReportSurfaces`) under its own namespace; the per-facet event-summary validators are in `EventFacets` and `TimelineFacets`, six helpers used by several sections in `Support` (imported). Generated by `refactor/scripts/P5g/split_produced_surface.py`; issue order is unchanged. Same layer (path prefix), so `layers.exs` is unchanged.

## DEC-P5g-4: slow equivalence snapshots get a 2 h module timeout
- Node: P5g
- `campaign_equivalence_test` `@moduletag timeout` raised from 30 min to 2 h (the strategy snapshot takes ~30-35 min). The two snapshots remain `slow`-tagged (excluded by default).

## DEC-P5i-1: risk-context grid as one table plus a field vocabulary; data-only Risk and Collect families fold into tables, logic families keep their module
`RiskContext` (34 per-family modules) becomes `Families.RiskContext.Declarations` (+ `.Timeline`) and `RiskContext.Vocabulary`: a field named bare in a declaration resolves to the source the vocabulary gives (names used by two or more families; a differing source stays a `{name, source}` pair). The registry expands before calling the `Orbital.Lineage.Context` engine; order of fields is preserved. Replanning `Risk` (22 of 27) and `Collect` (20 of 46) modules that hold only `declaration/0` become table modules; modules with helper functions (`defp`, attributes, other `def`s) keep their module and are named in the registry, so every family is either wholly in a table or wholly in its module. Equality of the declarations before and after is checked by `refactor/scripts/P5i/check_*.exs` against a snapshot taken before the change.

## DEC-P5i-2: `PressureSupport` for the pressure builders, not a per-family declaration engine
The `*_pressure_events` builders are mostly bespoke logic (which rows press, event fields, identity); the exact-duplicate parts were the single-event branch wrapper, the sources-to-branches loop and five row helpers. They move to `Orbital.ReplanningEvidence.PressureSupport` (`event_branch/4`, `branches_from_sources/3`, ...); 22 modules converted whole by `refactor/scripts/P5i/dedupe_pressure_helpers.py` (exact textual matches only). A full declaration engine for events was not attempted: the events differ per family beyond what a table can say without moving code into data.

## DEC-P5i-3: governance and resources deps removed from orbital_replanning_evidence; lineage and contacts kept
Governance (`Policy.normalize_approval_policy`, `ManeuverReview.report`) and resources (`ResourceSummary.to_maps`) have no lower wrapper, but both are in the transitive closure (via campaign_evidence and contacts) and `--strict` accepts that. Lineage is the family engine used by 48 files, so it is not a single-use dep and stays.

## DEC-P5k-1: feedback event tails are two `PressureSupport` helpers plus one shared builder, not one spec engine
- Node: P5k
- DEC-P5j-1 left the multi-kind feedback builders as code because each emits several event kinds per row. What they share is a tail, not a spec, so the tail is factored out and the per-kind parts stay code.
- `PressureSupport.operational_feedback_event/4` builds an event derived from an operational-feedback override (type, `operational_feedback.<field>` source, scope, zero-to-horizon window, trust boundary for `{field, key}`, `nil`s dropped). The seven `*_feedback_events` modules use it; `ActivitySuccessFeedbackEvents` also merges its command and maneuver paths into one kind table, `StationFeedbackEvents` its throughput and contact paths.
- `PressureSupport.review_feedback_tail/4` returns the `feedback_source`, `feedback_scope`, operator-review `trust_boundary` and, when asked (`reasons:`, `key:`), `derivation_reasons` and `feedback_key` of an event derived from a review row. It leaves a key out unless it is given, so events that were not compacted (timeline-diff events are compacted later by `TimelineDiffPressureEvents`) keep exactly their old key set.
- `Orbital.ReplanningEvidence.ReviewFeedbackEvents` is the shared builder of the contact, station-throughput, observation and maneuver-uncertainty events that the realized-feedback and operational-timeline builders (and the maneuver-review uncertainty event) emitted twice or three times; the callers pass `scope`, `reasons` and whether to copy image-quality fields.
- `TimelineDiffFields.changed_event_context/1` and `removed_event_context/1` name the row fields (ids, timeline, diff status, changed fields, status transition) that every timeline-diff event of a changed or removed activity carried as 5 to 12 literal lines. Applied by script to the command, downlink, maneuver, removed, contact, observation, identity, resource, latency and link-quality event builders and the application-pressure event.
- Left as literals: tails whose context differs (collection latency keeps its own activity-id helper; `objective_satisfaction`, `score_term`, `objective_tradeoff`, `station_calendar`, `recommendation` pressure builders carry a different tail with objective fields and `ObjectiveSatisfactionMetrics.trust_boundary`).
- Event content is unchanged; proved with `refactor/scripts/P5k/snapshot_tail.exs` and `compare_old_new.exs`.
## DEC-P5j-1: `PressureEvent` spec engine for review-row pressure families; bespoke feedback builders stay code
- Node: P5j
- `Orbital.ReplanningEvidence.PressureEvent` builds a family's event, one-event branch and source-report branches from a spec map (`type`, `scope`, `reason`, `reviewable`, `fields` copied verbatim, optional `extra` for computed fields, `key` and `identity` candidate lists whose entries are row fields or functions, `prefixes`, `rows`). Ten `*_pressure_events` modules (quality gate, model acceptance, schema validation, operational readiness, validation safety case, candidate diff, candidate rejection, provider counteroffer, refresh freshness, refresh budget) are converted whole; each keeps its public API (`pressure_event/2`, `pressure_branch/3`, `reviewable?/1`, `pressure_branches_from_sources/1`). Event content is unchanged (`Encoding.compact_map`, same trust boundary, same key fallbacks).
- The other pressure and feedback builders (realized feedback, operational timeline, timeline diff, the `*_feedback_events`) emit several event kinds per row with per-kind logic; they do not fit one spec and are left as code. Their data parts became tables: `PressureSupport.put_row_fallbacks/3` (row-fallback chains of candidate diff, freshness, budget, realized feedback), the shortfall field and context-path tables of `ConstraintDownlinkShortfallPressureEvents`, the metric-to-field clauses of `ConstraintResourceMarginPressureEvents`.
- Equivalence is proved by `refactor/scripts/P5j/snapshot_events.exs` (seeded fuzz of the module's keys and literals, stored rows replayed, results compared term for term before/after), `compare_old_new.exs` (old module from git vs new, dense rows) and `compare_downlink.exs`.
## DEC-P5h-1: schema_* report specs go to orbital_assurance, `capability_catalog.v1` to orbital_artifact, identity scopes to orbital_campaign
- Node: P5h
- `schema_validation_report.v1`, `schema_validation_batch_report.v1`, `schema_migration_report.v1` (+ the report builders `SchemaReport`, `SchemaMigrationReport`) are `Orbital.Assurance.Validation.Schema*`, registered in `Orbital.Assurance.ArtifactCatalog`: assurance is the lowest package that has both the artifact engine and the `ModelValidation` vocabulary the specs enumerate. `capability_catalog.v1` (`Orbital.Artifact.CapabilityCatalogSpec`, new `Orbital.Artifact.ArtifactCatalog`) only reads the registry, so it sits with the registry. `OrbitalDynamics.SpecCatalog` is deleted; the top package registers no catalogue. `OrbitalDynamics.Schema`/`Validation` keep their functions and delegate.
- `IdentityScopes` is ordered data (the published order interleaves four owners' scopes: candidate_refresh, accepted_planning_state, contact_contention x2/relay, timeline_publication), so it could not become registry-collected without changing every exported schema. It is now `Orbital.Campaign.IdentityScopes`, the lowest package whose closure holds all four owners; `Schema.identity_policy/0` calls it. Consequence: tests that compare derived JSON Schema with `schemas/` still need the top `Schema` (the generic `JsonExport.json_schema/2` has no scopes) and stay.
- Follow-up: a `generated_id_scopes/0` catalogue callback plus an explicit order key would let the artifact package own the policy.

## DEC-P5h-2: test-support modules in lower packages are `Orbital.<Pkg>.Validation.*`, files under `test/support/orbital/<pkg>/validation/`
- Node: P5h
- 46 modules renamed by `mix orbital.rename --map refactor/renames/p5h_test_support.exs` (the tool left the files in place; `refactor/scripts/P5h/move_support_paths.py` moved them to the path their name implies). Remaining `OrbitalDynamics.` text in lower packages: two test modules named after the `orbital_dynamics.campaign.*` mix tasks, one negative-fixture string, three recorded JSON fixtures, all content that must not change.

## DEC-P5h-3: `scheduler_handoff_manifest.v2` is owned by orbital_review; rows are checked through a `RowCheck` extension point
- Node: P5h
- The spec, its manifest-level checks/contracts and `rows.schema.json` moved to `Orbital.Review.HandoffManifest.ManifestSpec*`, registered by the new `Orbital.Review.ArtifactCatalog`, so orbital_cadence (depends on review) validates and dry-runs manifests with no higher package loaded. The only upward part was the per-row content checks (`SchedulerHandoffRowContracts`, which need campaign/replanning contracts): they are contributed through `Orbital.Review.HandoffManifest.RowCheck` modules listed under the `:handoff_row_checks` application key (same pattern as `:artifact_catalogs`); `Orbital.Replanning.HandoffManifest.RowChecks` registers them, in the old order (authority boundary first, then the three row-contract groups). With replanning loaded behaviour is unchanged; with review alone a row is checked for authority boundary and declared shape only.
## DEC-ORCH-5: the user confirmed the phase-5 scope (2026-12-07)
- The user confirmed that "phase 5" means the post-M4 follow-ups (P5a–P5j, M5, M5b), plus the two ideas M5.md had left: a shared helper for the multi-kind pressure-event builders (P5k), and moving the `OrbitalDynamics.Validation` facade builders down to free the remaining tests (P5l). M5c re-verifies.
- The user approved keeping the DistributedStudyRunnerTest skip when `Node.connect` fails (BUG-P5h-1).
