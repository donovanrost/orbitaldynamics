# Bug ledger

Append entries in the format given in AGENT_GUIDE.md. Fixed in batches after milestones (BF-* nodes).

## BUG-PRE-1: campaign planner prior-plan quality gate summaries never collected
- Node: (pre-existing) | Tags: orbital_dynamics, campaign
- Symptom: prior-plan embedded operational quality-gate summaries are effectively never collected.
- Suspected cause: packages/orbital_dynamics/lib/orbital_dynamics/campaign_planner/quality_gate_source_reports.ex:59 calls Collection.embedded(prior_plan, @summary_keys, ["prior_plan"]) but the signature is embedded(container, prefix, keys, suffix), so prefix and keys are swapped.
- Files: campaign_planner/quality_gate_source_reports.ex, campaign_planner/source_reports/collection.ex
- Status: fixed in S3 (call is now Collection.embedded(prior_plan, "prior_plan", @summary_keys), matching sibling mission_state call). Oracle corpus unchanged by the fix.

## BUG-PRE-2: three GoldenArtifactTest failures pre-exist the refactor
- Node: (pre-existing) | Tags: orbital_dynamics, test
- Symptom: 3 failures in GoldenArtifactTest on main 77094fcd (see S1 baseline for exact names).
- Status: open

## BUG-S1-1: README study.run command for studies/mission_plan_checkout.json fails manifest validation
- Node: S1 | Tags: orbital_dynamics, [oracle]
- Symptom: `mix orbital_dynamics.study.run --manifest studies/mission_plan_checkout.json ...` raises `invalid study manifest: {:invalid_manifest, "{:activity_timeline_integrity, \"downlink_pass\", [\"missing_dependency_timeline\"]}"}`, although README.md documents the command and `study_results/mission_plan_checkout.json` is checked in. The oracle records this error in `_jobs.json` as baseline behaviour.
- Suspected cause: manifest validation gained a timeline-integrity rule after the checked-in artifact was produced.
- Files: packages/orbital_dynamics/studies/mission_plan_checkout.json
- Status: open

## BUG-S1-2: three GoldenArtifactTest regenerations differ from checked-in artifacts
- Node: S1 | Tags: orbital_dynamics, test
- Symptom: names recorded in refactor/BASELINE.md (this is BUG-PRE-2); the three tests compare the checked-in campaign, repair V2 and strategy V3 artifacts with freshly generated ones.
- Status: open (same as BUG-PRE-2; duplicated here only to point at the baseline)

## BUG-A1-1: checked-in `study_results/leo_constellation_campaign.json` is stale against current event timing
- Node: A1  | Tags: orbital_dynamics, [test]
- Symptom: `GoldenArtifactTest` "checked-in campaign plan matches the deterministic study run path" fails: the checked-in artifact still has `sampled_state_linear_boundary` access/eclipse timing, a fresh run has `bounded_root_on_explicit_state_source` (1658 differing paths, none identifier related). Not caused by A1; A1 only string-replaced identifiers in the file and did not regenerate it, so the repair/strategy/lint artifacts that embed its sha256 were regenerated from the replaced file.
- Suspected cause: the artifact was not regenerated when the shared event-search timing landed.
- Files: packages/orbital_dynamics/study_results/leo_constellation_campaign.json
- Status: open

## BUG-A1-2: CandidateRefresh RunnerTest "post-stage BEAM verification ..." is order-dependent
- Node: A1  | Tags: orbital_dynamics, [test]
- Symptom: `:erlang.trace_pattern({J2Drag, :propagate_captured, 3}, ...) >= 1` fails when the test runs alone or after some seeds (module not loaded yet); passes in most full-file runs.
- Suspected cause: test does not `Code.ensure_loaded(J2Drag)`; not touched by A1 (policy ids are captured at compile time).
- Files: packages/orbital_dynamics/test/orbital_dynamics/candidate_refresh/runner_test.exs:626
- Status: open

## BUG-A1-3: orbital_planning manifest lint test expects the Nx backends
- Node: A1  | Tags: orbital_planning, [test]
- Symptom: `Mix.Tasks.OrbitalDynamics.Manifest.LintTest` "prints a passing JSON manifest lint report" asserts `"j2_exla_cpu"` among supported propagators; orbital_planning no longer includes orbital_propagators_nx (B1). Fails on the integration tip independently of A1.
- Files: packages/orbital_planning/test/mix/tasks/orbital_dynamics.manifest.lint_test.exs:96
- Status: open

## BUG-C1-1: ValidationEvidenceContractsTest "validates reference fixture reports" reports status "fail"
- Node: C1  | Tags: orbital_dynamics, [test]
- Symptom: `schema/validation_evidence_contracts_test.exs:173`, `report["status"] == "pass"` fails (report schema validates; a hand-written fixture observation does not match). Seen when running `mix test test/orbital_dynamics/schema` (1196/1197). Oracle is identical to integration, and C1 touched no fixture or validation code, so believed pre-existing (not re-run on the integration tip).
- Suspected cause: observation literals in the test out of date against current reference fixtures (A1 regenerated validation_reference_fixtures).
- Files: packages/orbital_dynamics/test/orbital_dynamics/schema/validation_evidence_contracts_test.exs
- Status: open

## BUG-E4c-1: ExternalTruthTest (6) and ValidationTest reference-fixture report fail, unrelated to E4c
- Node: E4c  | Tags: orbital_dynamics, [test]
- Symptom: `validation/external_truth_test.exs` (6 tests: manifest byte_count 7694 vs 7555 in bundle verification) and `validation_test.exs:139` "builds deterministic reference fixture reports" fail. The oracle is identical to integration, and E4c does not touch `priv/validation`.
- Suspected cause: the external-truth bundle manifest is stale since A1 rewrote identifiers in priv (8093d7e55); the checked-in fixture report follows from it. Not re-verified on the integration tip itself.
- Files: packages/orbital_dynamics/priv/validation/external_truth/, packages/orbital_dynamics/study_results/validation_reference_fixtures.json
- Status: open
## BUG-C2-1: campaign_plan.v1 schema typed timeline_activity_precondition_summaries as object
- Node: C2  | Tags: orbital_dynamics, [oracle]
- Symptom: found by the equivalence harness: the real artifact failed the derived validator; exported schema said "object" for a list field (FieldTypeHints default).
- Suspected cause: field missing from Schema.FieldTypeHints.
- Files: packages/orbital_dynamics/schemas/campaign_plan.v1.schema.json
- Status: fixed in C2 (schema regenerated; DEC-C2-3)

## BUG-E5-1: golden_artifact_test "checked-in campaign plan matches the deterministic study run path" fails
- Node: E5  | Tags: orbital_dynamics, [test]
- Symptom: `test/orbital_dynamics/golden_artifact_test.exs:277` fails (campaign artifact differs from `study_results/leo_constellation_campaign.json` after normalisation). The oracle job `study_leo_constellation_campaign` is identical to integration, so the generated artifact did not change in E5; believed pre-existing (not re-run on the integration tip).
- Suspected cause: checked-in golden file stale since earlier identifier rewrites (compare BUG-E4c-1).
- Files: packages/orbital_dynamics/test/orbital_dynamics/golden_artifact_test.exs, packages/orbital_dynamics/study_results/leo_constellation_campaign.json
- Status: duplicate of BUG-PRE-2 (fails at the S1 baseline)

## BUG-R1-1: namespace-cycle check was blind to the mission packages' sub-namespaces
- Node: R1  | Tags: orbital_mission_analysis, orbital_mission_reference
- Symptom: after the rename `mix orbital.layers` derives namespaces from `lib/orbital/<pkg>/<namespace>`. Before R1 every mission module sat under `lib/orbital_dynamics/mission_analysis/`, so the whole tree was one namespace and cycles were never checked. Now real cycles show: mission_analysis layer `mission_foundation` (mission_analysis <-> native_data <-> path) and `mission_parts` (attitude <-> resource); mission_reference layer `reference_adapters` (reference_resolution <-> refined_screen <-> resource) and `revision` (attitude <-> plan_revision).
- Suspected cause: pre-existing structure, previously unchecked.
- Files: packages/orbital_mission_analysis/layers.exs, packages/orbital_mission_reference/layers.exs
- Status: open (those four layers carry `namespace_cycles: false`; remove the option when the cycles are broken)

## BUG-R1-2: pinned Orekit export scripts still name the old modules
- Node: R1  | Tags: orbital_mission_reference
- Symptom: `priv/validation/mission_analysis_orekit/export_inputs.exs` (`alias OrbitalDynamics.MissionAnalysis.ReferenceMission`, `OrbitalDynamics.Artifact.JsonSafety`) and `priv/validation/attitude_path_orekit/export_phases.exs` (`alias OrbitalDynamics.MissionAnalysis.Motion`) would no longer run. They are listed in SHA256SUMS, whose digest is pinned in `BaselineCheck`/`AttitudePathCheck` (`@manifest_sha256`) and echoed as `source_manifest_sha256` in verification reports, so rewriting them changes report content.
- Suspected cause: report content depends on the hash of generator scripts (module names are in those scripts).
- Files: packages/orbital_mission_reference/priv/validation/{mission_analysis_orekit/export_inputs.exs,attitude_path_orekit/export_phases.exs}
- Status: open (left byte-identical so reports and the oracle are unchanged; fix = rewrite the scripts, regenerate SHA256SUMS, update the two pins, declare the `source_manifest_sha256` change)

## BUG-R1-3: ManifestTest "checked-in study manifest JSON Schema matches the exporter" fails
- Node: R1  | Tags: orbital_dynamics, [test]
- Symptom: `test/orbital_dynamics/study/manifest_test.exs:755`: `schemas/study_manifest.v1.schema.json` differs from `Schema.StudyManifest.json_schema()` (e.g. `candidate_refresh.accepted_planning_state.spacecraft_states.items.source` is `oneOf` in the file, `type: object` from the exporter; some descriptions missing). The oracle exporter output is identical to integration apart from the declared lint_task text, so R1 did not change the exporter; believed to predate R1 (E5 reported this file passing, so check at M1 against the integration tip).
- Suspected cause: checked-in schema stale after C-node spec changes, or test-env-only difference.
- Files: packages/orbital_dynamics/schemas/study_manifest.v1.schema.json
- Status: open (unverified at integration; M1 to confirm)

## BUG-D1-1: campaign layer namespace cycle through campaign_evidence
- Node: D1  | Tags: orbital_dynamics
- Symptom: `mix orbital.layers` reports a namespace cycle in layer `campaign` once `campaign_evidence` exists (cadence_import <-> campaign_evidence <-> campaign_planner <-> candidate_refresh <-> operational_readiness <-> operator_review <-> recommendation_risk_context <-> timeline_feedback_report).
- Suspected cause: the stage registries and family declarations call the old stage code (collect adapters, `SourceReportSummary.build`, `ScalarValues`, review-row helpers) and that code calls the registries. Inherent while only two families are migrated; the old campaign namespaces were already acyclic only because the new one did not exist.
- Files: packages/orbital_dynamics/layers.exs (campaign layer carries `namespace_cycles: false`)
- Status: open (remove the option in D4 when the campaign back-edges are gone)
