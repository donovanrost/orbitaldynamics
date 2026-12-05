# C6u Remove spec bridges
Status: PARTIAL (engine change done; 80 of 92 bridged specs no longer delegate to an old validator module; the campaign hub and the resource projection/filter validators remain for C6u2)

## What changed
**Engine (orbital_artifact, domain-free).** New `use Orbital.Artifact.Spec` option `semantic_checks: :after_primitives | :after_own_primitives` (DEC-C6u-1). `Spec.Validator` tags issues that come from a `nested/1` / `contract/1` value as nested (internal marker, stripped before `issues/3` returns). Default `:after_primitives` is the old rule (any issue suppresses `semantic_checks/2`), so no existing spec changes outcome. `:after_own_primitives` runs the parent's `semantic_checks/2` unless the parent's OWN fields failed, which is what `contract("x.v1")` fields for embedded artifacts need (C5f/DEC-C5f-2). Documented in SPEC_GUIDE ("Semantic checks", "Bridging"). Unit tests: `packages/orbital_artifact/test/orbital/artifact/spec/semantic_mode_test.exs` (default mode unchanged, tolerant mode, own failures still suppress, marker never leaks). Equivalence: every existing snapshot (267 non-slow dynamics tests, 48 planning artifact-spec tests) unchanged.

**Unbridging** (DEC-C6u-2). Bridges (specs whose `semantic_checks/2` delegate to an old `*Contracts`/`*Validation` module): **92 before, 12 after**.
- Inlined and pruned (old module deleted): `planned_activity.v1` (193-line validator to ~100 lines in the spec), `campaign_request_lint.v1` (dead study-manifest half deleted), `strategy_branch.v1` (`StrategyBranchSpec.Checks`: only events, embedded policy/resource/approval checks and summary consistency), `policy_bundle.v1` (`PolicyValidation`'s dead `validate_artifact`/`validate_bundle` entry points removed), the three campaign objective reports (split from one shared module into one Checks module each, vocabularies now literal enums in the specs).
- Relocated, not pruned (`git mv` + rename, script `refactor/scripts/C6u/move_checks.py`, which also rewrites consumers and `{Mod, :fun, args}` vocabulary tuples): about 30 single-spec validators became `<Spec>.Checks` modules, and 10 family validators (`Communications.{LinkCapacity,ContactContention,StationCalendar,ContactAllocation}.Checks`, `Timeline.{ActivityLifecycleState,Preservation,TransitionApplication}Checks`, `CandidateRefresh.{Diff,Window}Checks`, `OperationalReadiness.Checks`) serve several specs. Files sit in the contract layer next to their spec directories (layers.exs forbids lower-layer hubs from depending on `*_spec` directories).
- `ContactIntent` summary, optimizer contract, constraint report, manifest field reference, candidate refresh: relocated as above.

## Remaining (12 bridged specs, for C6u2)
Hub chain through `CampaignArtifactValidation` and its callbacks: `campaign_plan`, `campaign_repair`, `campaign_strategy`, `strategy_recommendation`, `operator_review_package`, `cadence_import_manifest` (all in orbital_dynamics `contracts/*_spec`); `resource_projection_report`, `resource_projection_flow_summary`, `resource_filter_report`, `resource_filter_summary` (call `ResourceValidation`), `contact_filter_report` (calls `FilterReportCountContracts`) in orbital_planning; `source_window_lineage` (validator lives in planning, spec in dynamics). Next step there: replace the callback entries with `contract("x.v1")` fields declared `semantic_checks: :after_own_primitives` (schema `$defs` unchanged when the field already lists the contract in `nested_contracts`; fields typed by a nested fragment cannot switch without changing the exported schema, so use `Catalog.validate_embedded` inside the Checks). Warning: `Catalog.validate_embedded("approval_requirement.v1", ...)` for strategy branches was tried and is stricter than the branch fragment (enum), so strategy_branch keeps the semantic family validators (`PolicyValidation`, `ResourceValidation`). Then prune primitive duplicates inside the relocated Checks modules.

## Gate
`tools/gate orbital_artifact`: GATE PASS, 69 steps (all dependents).

## Targeted tests
orbital_artifact `mix test`: 85 passed. orbital_planning `mix test`: 79 passed. orbital_dynamics `test/orbital_dynamics/artifact_spec` (non-slow): 267 passed, 2 excluded. orbital_dynamics artifact_spec + schema + strategy_branch_feedback + operational_readiness (non-slow): 1497 passed, 2 excluded. `--only slow:true` (campaign_repair.v2, campaign_strategy.v3 equivalence): 2 passed.
Known failure unchanged: `CampaignContactIntentsTest` (BUG-INT-4).

## Oracle
`tools/oracle check`: identical to integration (397 files). The `study_mission_plan_checkout` job errors in both the integration corpus and this checkout (same message).
`refactor/scripts/C4/contract_closure.py`: exit 0.

## Out-of-scope edits
Consumers of the moved modules (hubs under `contracts/`, `source_evidence_validation.ex`, tests) were rewritten mechanically; dead `PolicyValidation.validate_artifact/validate_bundle` removed.

## Bugs logged
None.

## Decisions logged
DEC-C6u-1, DEC-C6u-2.

## Follow-ups / notes for downstream nodes
- Lines vs the merge base: +866 / -1071 (relocation dominates, so the net deletion is small). The real deletions are in C6u2 (hub callbacks, primitive duplicates in the relocated Checks).
- Gotcha for any module move: vocabulary tuples `{Mod, :fun, args}` are not compile references. A stale name compiles and fails at validation time. The script rewrites them; grep for the old short name after any manual move.
- `layers.exs` (planning and dynamics) still describes the contract layer as "bridged specs call"; update the comment when C6u2 finishes.
