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
- Status: fixed in BF-3 (the remaining failure is BUG-A1-1; see there). Previous: open. M2: unchanged, still 1 of 3. M1: only 1 of the 3 still fails ("checked-in campaign plan matches the deterministic study run path", golden_artifact_test.exs:277, same as BUG-A1-1/BUG-E5-1); the repair V2 and strategy V3 tests pass (A1 regenerated those artifacts).
- BF-1 update: still open for the same reason as BUG-A1-1.

## BUG-S1-1: README study.run command for studies/mission_plan_checkout.json fails manifest validation
- Node: S1 | Tags: orbital_dynamics, [oracle]
- Symptom: `mix orbital_dynamics.study.run --manifest studies/mission_plan_checkout.json ...` raises `invalid study manifest: {:invalid_manifest, "{:activity_timeline_integrity, \"downlink_pass\", [\"missing_dependency_timeline\"]}"}`, although README.md documents the command and `study_results/mission_plan_checkout.json` is checked in. The oracle records this error in `_jobs.json` as baseline behaviour.
- Suspected cause: manifest validation gained a timeline-integrity rule after the checked-in artifact was produced.
- Files: packages/orbital_dynamics/studies/mission_plan_checkout.json
- Status: open (M1 and M2: oracle still records the same error)
- Status: fixed in BF5a. The study file was wrong, not the integrity check: `downlink_pass` depends on `timeline:target_pass` but `target_pass` declared no `timeline_id`. Added `"timeline_id": "timeline:target_pass"` to `studies/mission_plan_checkout.json` and regenerated `study_results/mission_plan_checkout.json` with the README command. The oracle job `study_mission_plan_checkout` now succeeds; pinned `payload_metrics_artifact_body_bytes` 49676 -> 48359 in `campaign_artifacts.json` and `validation_reference_fixtures.json`.

## BUG-S1-2: three GoldenArtifactTest regenerations differ from checked-in artifacts
- Node: S1 | Tags: orbital_dynamics, test
- Symptom: names recorded in refactor/BASELINE.md (this is BUG-PRE-2); the three tests compare the checked-in campaign, repair V2 and strategy V3 artifacts with freshly generated ones.
- Status: open (same as BUG-PRE-2; duplicated here only to point at the baseline)
- Status: fixed in BF5a (duplicate of BUG-PRE-2, fixed in BF-3; verified: `golden_artifact_test.exs` 12 passed).
- Status: fixed in BF-3 (same as BUG-PRE-2; GoldenArtifactTest green at M3 and M4a)

## BUG-A1-1: checked-in `study_results/leo_constellation_campaign.json` is stale against current event timing
- Node: A1  | Tags: orbital_dynamics, [test]
- Symptom: `GoldenArtifactTest` "checked-in campaign plan matches the deterministic study run path" fails: the checked-in artifact still has `sampled_state_linear_boundary` access/eclipse timing, a fresh run has `bounded_root_on_explicit_state_source` (1658 differing paths, none identifier related). Not caused by A1; A1 only string-replaced identifiers in the file and did not regenerate it, so the repair/strategy/lint artifacts that embed its sha256 were regenerated from the replaced file.
- Suspected cause: the artifact was not regenerated when the shared event-search timing landed.
- Files: packages/orbital_dynamics/study_results/leo_constellation_campaign.json
- Status: fixed in BF-3. Regenerated `study_results/leo_constellation_campaign.json` through the golden test's own path (`Orbital.Studies.Manifest.from_file` + `run_study` + `ResultArtifact.build/write_json!`, run id and generated_at as in the test). Evidence: of 1663 differing paths, all are run metadata (run id times, durations, elixir/otp versions, git_revision, task_supervisor option, payload byte counts) or event timing from the shared event search: access/eclipse `timing_policy` `sampled_state_linear_boundary` -> `bounded_root_on_explicit_state_source`, `boundary_refinement` -> `shared_scalar_bisection`, boundary details restructured (`event_search`, `kind`), window ends shifted by about a second (345.42 s -> 344.28 s), and the derived `timeline_score` / `ends_at_s` rows in the campaign plan. No identifier changes. The checked-in file predates the shared event search (last generated 2026-07-22). Re-pinned: `campaign_request_lint_v1.json` (embedded sha256, regenerated by `campaign.lint`), `leo_constellation_campaign_{repair_v2,strategy_v3}.json` (regenerated by `campaign.run`), `score_term_report_v1.json` (copy of the plan's score_term_report; whole floats kept as integers, as in the old file, so the artifact-equivalence corpus sampling does not shift through `Enum.uniq`), golden_artifact_test pins (ranked timeline score 1417.273183 -> 1408.889008, strategy id, branch scores shifted -8.384175, `estimated_throughput_mb` 345.424242 -> 344.282684), `payload_metrics_artifact_body_bytes` 324361 -> 363180 in the evidence `campaign_artifacts.json` fixture, `validation_reference_fixtures.json`. Declared in oracle_expected.md. Frozen equivalence corpus `orbital_studies/test/fixtures/equivalence/result_artifact.v1.artifacts.json` left as recorded.
- Previous status: open (confirmed at M1 and M2: golden_artifact_test.exs:277 is the only golden failure)
- BF-1 update: not fixed. Cause is clear (checked-in artifact predates the bounded-root event timing) but regenerating `study_results/leo_constellation_campaign.json` changes its sha256, which the repair V2, strategy V3, lint artifacts, the Level 5 workflow doc and dozens of schema/campaign tests pin or embed (1658 differing paths, including timeline timing). That cascade is a node of its own, not a stale-pin fix. Status: open (BF-1 declined; needs a dedicated regenerate-and-repin node).

## BUG-A1-2: CandidateRefresh RunnerTest "post-stage BEAM verification ..." is order-dependent
- Node: A1  | Tags: orbital_dynamics, [test]
- Symptom: `:erlang.trace_pattern({J2Drag, :propagate_captured, 3}, ...) >= 1` fails when the test runs alone or after some seeds (module not loaded yet); passes in most full-file runs.
- Suspected cause: test does not `Code.ensure_loaded(J2Drag)`; not touched by A1 (policy ids are captured at compile time).
- Files: packages/orbital_dynamics/test/orbital_dynamics/candidate_refresh/runner_test.exs:626
- Status: fixed in BF-1. Added `Code.ensure_loaded` before `:erlang.trace_pattern` in both runner tests (`transitive access-geometry reload ...` and `post-stage BEAM verification ...`); both pass when run alone (lines 577 and 630).
- Previous status: open. M1: passes in the full suite, but the sibling test at runner_test.exs:577 ("transitive access-geometry reload ...") fails when run alone (`trace_pattern({Orbital.Events.Events.Products, :access, 2}) >= 1` gives 0, module not loaded). Same class; fix = `Code.ensure_loaded` in both.

## BUG-A1-3: orbital_planning manifest lint test expects the Nx backends
- Node: A1  | Tags: orbital_planning, [test]
- Symptom: `Mix.Tasks.OrbitalDynamics.Manifest.LintTest` "prints a passing JSON manifest lint report" asserts `"j2_exla_cpu"` among supported propagators; orbital_planning no longer includes orbital_propagators_nx (B1). Fails on the integration tip independently of A1.
- Files: packages/orbital_planning/test/mix/tasks/orbital_dynamics.manifest.lint_test.exs:96
- Status: fixed (confirmed at M1): the test now lives in packages/orbital_dynamics/test/mix/tasks/orbital.study.lint_test.exs (E5/R1), where the Nx backends are present, and passes.

## BUG-C1-1: ValidationEvidenceContractsTest "validates reference fixture reports" reports status "fail"
- Node: C1  | Tags: orbital_dynamics, [test]
- Symptom: `schema/validation_evidence_contracts_test.exs:173`, `report["status"] == "pass"` fails (report schema validates; a hand-written fixture observation does not match). Seen when running `mix test test/orbital_dynamics/schema` (1196/1197). Oracle is identical to integration, and C1 touched no fixture or validation code, so believed pre-existing (not re-run on the integration tip).
- Suspected cause: observation literals in the test out of date against current reference fixtures (A1 regenerated validation_reference_fixtures).
- Files: packages/orbital_dynamics/test/orbital_dynamics/schema/validation_evidence_contracts_test.exs
- Status: fixed (M4a: ValidationEvidenceContractsTest passes in the full run; resolved with BUG-E4c-1 in BF-1)
- BF-1 update: `schema/validation_evidence_contracts_test.exs` now passes (3/3) after the BUG-E4c-1 pin fix, so it shared that root cause. Status: fixed in BF-1 (by the E4c-1 pin update).
- BF-2 update: BF-1's pin fix was not the whole story. The remaining failures were the study_checkpoint fixture without observations, the `$`-terminated stable-id pattern and the 155 batch count in the reference fixtures (see BUG-C5g-1). `validation_evidence_contracts_test.exs` passes. Status: fixed in BF-2.

## BUG-E4c-1: ExternalTruthTest (6) and ValidationTest reference-fixture report fail, unrelated to E4c
- Node: E4c  | Tags: orbital_dynamics, [test]
- Symptom: `validation/external_truth_test.exs` (6 tests: manifest byte_count 7694 vs 7555 in bundle verification) and `validation_test.exs:139` "builds deterministic reference fixture reports" fail. The oracle is identical to integration, and E4c does not touch `priv/validation`.
- Suspected cause: the external-truth bundle manifest is stale since A1 rewrote identifiers in priv (8093d7e55); the checked-in fixture report follows from it. Not re-verified on the integration tip itself.
- Files: packages/orbital_dynamics/priv/validation/external_truth/, packages/orbital_dynamics/study_results/validation_reference_fixtures.json
- Status: fixed in BF-1. Evidence: A1's diff of the two `manifest.json` files is pure identifier substitution (`OrbitalDynamics.Propagators.J2Drag` -> `j2_drag`, providers and detectors likewise, 8 lines). Updated the pinned `@manifest_sha256`/`@manifest_byte_count` in `validation/external_truth/orekit_leo_case.ex` (7_694 -> 7_555) and `orekit_j2_drag_envelope.ex` (10_407 -> 10_329), the matching `SHA256SUMS` lines, `README.md`/capability-map doc mentions, and `Orbital.Events.EventTiming` `@orekit_access_bundle_identity.manifest_sha256` (a second copy of the leo pin). `validation_reference_fixtures.json` regenerated: the only differing paths are `reports[45]` (`candidate_refresh_execution`) `policy_fingerprint` and `refresh_id`, which hash the pinned bundle identity. Verified: ExternalTruthTest, ReferenceCheckTest, LeoCheckTest, OrekitJ2DragEnvelopeTest, ValidationTest all pass (`test/orbital_dynamics/validation*`: 227 + 4 tests).
- Previous status: open (confirmed at M1, root cause found). A1 (8093d7e55) rewrote identifiers in `priv/validation/external_truth/*/manifest.json` (shrinking them: 7694 -> 7555 and 10407 -> 10329 bytes) but each bundle's pinned `byte_count`/sha256 of that manifest in `reference-output.json` (and `priv/validation/event_search_orekit/leo-reference.json`) was not updated, so `bundle_integrity_failed manifest.json.byte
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
- Status: fixed in BF-3. Regenerated `study_results/leo_constellation_campaign.json` through the golden test's own path (`Orbital.Studies.Manifest.from_file` + `run_study` + `ResultArtifact.build/write_json!`, run id and generated_at as in the test) (see BUG-A1-1 for the evidence).

## BUG-R1-1: namespace-cycle check was blind to the mission packages' sub-namespaces
- Node: R1  | Tags: orbital_mission_analysis, orbital_mission_reference
- Symptom: after the rename `mix orbital.layers` derives namespaces from `lib/orbital/<pkg>/<namespace>`. Before R1 every mission module sat under `lib/orbital_dynamics/mission_analysis/`, so the whole tree was one namespace and cycles were never checked. Now real cycles show: mission_analysis layer `mission_foundation` (mission_analysis <-> native_data <-> path) and `mission_parts` (attitude <-> resource); mission_reference layer `reference_adapters` (reference_resolution <-> refined_screen <-> resource) and `revision` (attitude <-> plan_revision).
- Suspected cause: pre-existing structure, previously unchecked.
- Files: packages/orbital_mission_analysis/layers.exs, packages/orbital_mission_reference/layers.exs
- Status: open (those four layers carry `namespace_cycles: false`; remove the option when the cycles are broken)
- Status: fixed in BF5b. mission_analysis: `ReportData`/`NativeData` cycle broken by moving the `Pending`/`Completed` wrappers to `NativeData.*` and replacing `CheckResult.report/1` with `CheckResult.projection/1` (`ReportData.encode/1` encodes it); `attitude <-> resource` by splitting `mission_parts` into layers (resource, then attitude policy). mission_reference: `HorizonExtension.apply` moved to `HorizonApplication` (capture stays), plan-revision state helpers layered below the attitude runner; `RefinedScreen` and `IdleBattery` merged into the `ReferenceResolution` namespace. No `namespace_cycles: false` remains in either package.

## BUG-R1-2: pinned Orekit export scripts still name the old modules
- Node: R1  | Tags: orbital_mission_reference
- Symptom: `priv/validation/mission_analysis_orekit/export_inputs.exs` (`alias OrbitalDynamics.MissionAnalysis.ReferenceMission`, `OrbitalDynamics.Artifact.JsonSafety`) and `priv/validation/attitude_path_orekit/export_phases.exs` (`alias OrbitalDynamics.MissionAnalysis.Motion`) would no longer run. They are listed in SHA256SUMS, whose digest is pinned in `BaselineCheck`/`AttitudePathCheck` (`@manifest_sha256`) and echoed as `source_manifest_sha256` in verification reports, so rewriting them changes report content.
- Suspected cause: report content depends on the hash of generator scripts (module names are in those scripts).
- Files: packages/orbital_mission_reference/priv/validation/{mission_analysis_orekit/export_inputs.exs,attitude_path_orekit/export_phases.exs}
- Status: open (left byte-identical so reports and the oracle are unchanged; fix = rewrite the scripts, regenerate SHA256SUMS, update the two pins, declare the `source_manifest_sha256` change)
- Status: fixed in BF5a. Both scripts now alias `Orbital.MissionAnalysis.Motion`, `Orbital.MissionReference.ReferenceMission` and `Orbital.Artifact.JsonSafety`; both were run and reproduce the checked-in `inputs.json`/`case.properties`/`environment.csv` and `phase-input.csv` exactly. SHA256SUMS regenerated; `@manifest_sha256` pins now `19c95a68...` (BaselineCheck) and `bd22a715...` (AttitudePathCheck). Declared in oracle_expected.md.

## BUG-R1-3: ManifestTest "checked-in study manifest JSON Schema matches the exporter" fails
- Node: R1  | Tags: orbital_dynamics, [test]
- Symptom: `test/orbital_dynamics/study/manifest_test.exs:755`: `schemas/study_manifest.v1.schema.json` differs from `Schema.StudyManifest.json_schema()` (e.g. `candidate_refresh.accepted_planning_state.spacecraft_states.items.source` is `oneOf` in the file, `type: object` from the exporter; some descriptions missing). The oracle exporter output is identical to integration apart from the declared lint_task text, so R1 did not change the exporter; believed to predate R1 (E5 reported this file passing, so check at M1 against the integration tip).
- Suspected cause: checked-in schema stale after C-node spec changes, or test-env-only difference.
- Files: packages/orbital_dynamics/schemas/study_manifest.v1.schema.json
- Status: fixed in BF-1. Regenerated with `mix orbital_dynamics.manifest.schema.export --output schemas/study_manifest.v1.schema.json`. The 25 differing paths are the C2 spec-derived accepted-state definitions (`delta_v_km_s` items/min/maxItems, `epoch`/`metadata`/`provenance` properties and `required`), as predicted. ManifestTest 45/45 pass.
- Previous status: open (confirmed at M1 on the integration tip, manifest_test.exs:755). Attributed to C2: the study-manifest exporter embeds the accepted-state contracts, whose schemas C2 changed (declared in oracle_expected), but the checked-in `schemas/study_manifest.v1.schema.json` was not regenerated. Fix = regenerate the file.
- BF-2 update: still passing on the BF-2 tip after the nullable regeneration (`schemas/study_manifest.v1.schema.json` regenerated again).

## BUG-M1-1: Level5WorkflowTest expected evidence-registry id is stale
- Node: A1 (suspected) | Tags: orbital_dynamics, [test]
- Symptom: `test/mix/tasks/orbital_dynamics.level5_workflow_test.exs:57` fails at line 455: registry id `local_search_source_evidence_registry:bd5089...` vs the id pinned in `docs/feature_set/level5_workflow.md` (`af928b...`).
- Suspected cause: the id is a content hash over registry content that includes module names; A1 replaced them with declared identifiers and did not update the pinned id in the doc.
- Files: packages/orbital_dynamics/docs/feature_set/level5_workflow.md
- Status: fixed in BF-1. Evidence: restoring the old `"builder"`/`"trace_builder"` strings (module/function names A1 replaced in `downlink_link_budget.ex` and `resource_state_trace.ex`) reproduced the old registry id `af928b...` exactly, so the registry id change is only A1's identifier substitution (the ids hash those artifacts). Updated `expected_evidence_registry_id` to `bd5089...` in `docs/feature_set/level5_workflow.md` and the downstream V3 `strategy_id` assertion (`ed642b...` -> `1ee170...`, derived from the registry id). Level5WorkflowTest 3/3 pass.
- Previous status: open
- BF-2 update: `artifact_contract_count` in `docs/feature_set/level5_workflow.md` 128 -> 129 (C5a's study_checkpoint contract); Level5WorkflowTest 3/3 pass.

## BUG-M1-2: StrategyRecommendationEligibilityTest legacy digest is stale
- Node: A1 (suspected; A2/C2 possible) | Tags: orbital_dynamics, [test]
- Symptom: `campaign_planner/strategy_recommendation_eligibility_test.exs:253` "default V3 behavior and canonical byte shape are unchanged when opt-in is absent": digest `bcf6c7...` vs hard-coded `@legacy_digest` `430fdc...` (unchanged since the move commit 7eab052fe).
- Suspected cause: the digested V3 artifact now carries declared identifiers (A1). Not bisected.
- Status: fixed in BF-1. Evidence: ran the test's strategy build at the pre-A1 commit e40c52d35 (digest `430fdc...` reproduced) and at the current tree, dumped both artifacts and diffed: the only differences are `planner`/`source_planner`/`source` strings (`OrbitalDynamics.CampaignPlanner.V3` -> `campaign_planner.v3`, `OrbitalDynamics.CadenceImport.from_*` -> `cadence_import.from_*`) and the `strategy_id`/`source_artifact_id`/`manifest_id` hashes derived from them. Pin updated to `bcf6c727...`.
- Previous status: open (the pin must be regenerated after confirming the diff is only identifier substitution)

## BUG-M1-3: StrategyAuthorityContextTest legacy hash is stale
- Node: A1 (suspected; A2/C2 possible) | Tags: orbital_dynamics, [test]
- Symptom: `campaign_planner/strategy_authority_context_test.exs:950` "only absent mode and context retain byte-identical legacy output": term_to_binary sha256 `5314397f...` vs hard-coded `a049ad75...` (unchanged since the move commit).
- Suspected cause: as BUG-M1-2.
- Status: fixed in BF-1. Same evidence method as BUG-M1-2 (pre-A1 digest `a049ad...` reproduced; diff of the two strategy artifacts is only identifier substitution and derived ids). Pin updated to `5314397f...`.
- Previous status: open

## BUG-M1-4: ManeuverReview rejects nil/:null caller values after the shared Encoding switch
- Node: A2 | Tags: orbital_planning, orbital_dynamics, [test]
- Symptom: `maneuver_review_test.exs:602` "retains canonical explicit nulls and nil caller compatibility": `ArgumentError: maneuver review report is not recursively JSON-safe at $.rows[0].source_recommendation.epoch_scale: nil is not a JSON value`.
- Suspected cause: A2 (94a622d64) replaced the private `stringify_keys` (passed `:null` and `nil` through) with `Orbital.Artifact.Encoding.stringify_keys`, which maps `:null` to `nil` (DEC-A2-2); the report embeds the stringified `source_recommendation`, and `JsonSafety` accepts `:null` but not `nil`. This is a real behaviour regression for caller input, not just a stale test.
- Files: packages/orbital_planning/lib/orbital_dynamics/maneuver_review.ex
- Status: fixed in BF-1. Cause as suspected: `JsonSafety.normalize_input!` yields `:null`, which the old private `stringify_keys` kept and `Encoding.stringify_keys` turned into `nil`. Added `Encoding.stringify_keys/2` with `preserve_null: true` (documented, doctested) and used it for the recommendation and uncertainty maps; `source_artifact_id` and the invalid-shape marker use the local `encode_optional_value/1` (old `:null` pass-through). See DEC-BF1-1. ManeuverReviewTest 19/19 pass.
- Previous status: open

## BUG-M1-5: ResourceSummary accepts atom trust_boundary / source_quality
- Node: A2 | Tags: orbital_planning, [test]
- Symptom: `resource_summary_test.exs:620` and `:680`: `from_map!(%{trust_boundary: :operator})` / malformed `source_quality` no longer raise ArgumentError.
- Suspected cause: A2 swapped the private `stringify_keys` (left atom values alone, so the "must be a non-empty string" check fired) for `Encoding.stringify_keys`, which turns atom values into strings, so atoms now validate. Decide whether atoms should be accepted (then update the tests) or rejected (then validate before encoding).
- Files: packages/orbital_planning/lib/orbital_dynamics/resource_summary.ex
- Status: fixed in BF-1. The old test was right (a non-string trust_boundary/source_quality is a caller error). Restored the rejection with `Encoding.stringify_keys(keys_only: true)` in `ResourceSummary.from_map!`, which converts keys but leaves values for the existing type checks. See DEC-BF1-2. ResourceSummaryTest 24/24 pass.
- Previous status: open

## BUG-M1-6: ContactAllocationTest expects the old "must be a binary" message
- Node: C2 | Tags: orbital_dynamics, [test]
- Symptom: `communications/contact_allocation_test.exs:551` expects `"must be a binary"` at `$.source`; the validator now says `"must be a string"` (C2 message wording, 9a8aeb1d5).
- Status: fixed in BF-1. Test expectation changed to "must be a string" per the SPEC_GUIDE message table.
- Previous status: open (test expectation only)

## BUG-M1-7: OrbitDataTest expects {:invalid_field, "epoch.time_scale"} but gets the schema-derived error
- Node: C2 | Tags: orbital_dynamics, [test]
- Symptom: `orbit_data_test.exs:1704`: `OrbitData.export_ccsds_opm/1` for an invalid `epoch.time_scale` now returns `{:invalid_accepted_planning_state, %{... "must be a string" at $.spacecraft_states[0].epoch.time_scale}}` because accepted_planning_state validation (now spec-derived, C2) runs before the field check.
- Suspected cause: C2 pilot conversion changed which check fires first; decide whether the old error tag is part of the contract.
- Status: fixed in BF-1 (test updated, schema-derived error accepted). The spec cannot express an error tag via `message:`, and the schema report names the exact path (`$.spacecraft_states[0].epoch.time_scale`, "must be a string"). Test now expects `{:invalid_accepted_planning_state, ...}` for mistyped scales (nil, integer, atom, list, invalid UTF-8) and keeps `{:invalid_field, "epoch.time_scale"}` for well-typed unsupported scales. See DEC-BF1-3.
- Previous status: open

## BUG-M1-8: CampaignStrategyProducedSurfaceContractsTest "operator-review package source drift" is slow and times out under load
- Node: (pre-existing, perf) | Tags: orbital_dynamics, [test]
- Symptom: `schema/campaign_strategy_produced_surface_contracts_test.exs:655` hit the 60 s ExUnit timeout in the full suite with three suites running concurrently; alone it passes in 31 s.
- BF-3 note: profile and sibling timeouts in BUG-M2-2.
- Status: fixed in BF-1 (timeout, not speed). The test runs seven full strategy validations (~31 s alone, module already `@moduletag :exhaustive`); added `@tag timeout: 180_000` with a comment. The work is real validation, so it was not reduced.
- BF-4: profiled with `:tprof` (available in OTP 29; `:eprof` is not). Speed fixed (DEC-BF4-3): validation of `campaign_strategy_v3.json` 241.8M -> 125.5M reductions, 3.2 s -> 1.8 s warm (see nodes/BF4.md).
- Previous status: open (flaky under contention; give it a larger `@tag timeout` or reduce the loop over shadow strategies)

## BUG-M1-9: CampaignEnvironmentValidationReuseTest reads the pre-rename source path
- Node: R1 | Tags: orbital_dynamics, [test]
- Symptom: File.Error on `packages/orbital_astro/lib/orbital_dynamics/environment/source_bound_provider.ex` (the module moved to `lib/orbital/astro/environment/`).
- Status: fixed in M1 (test path updated; 5 tests pass)

## BUG-C5c-1: contact_intent timeline_integrity_issues rows lack the schema-required `issue_type`
- Node: C5c  | Tags: orbital_planning, [schema]
- Symptom: the old schema required `issue_type` on `timeline_integrity_issues[]` but producers (ContactIntent via Timeline rows) emit other keys and the old validator never checked it; the spec exposed it in ContactIntentTest.
- Suspected cause: schema/producer drift. Spec makes `issue_type` optional to keep behaviour; producer or schema should be reconciled.
- Files: packages/orbital_planning/lib/orbital_dynamics/communications/contact_intent/spec.ex
- Status: fixed in BF-2 (DEC-BF2-2). Rows carry `type` (not `issue_type`); the spec declares `timeline_integrity_issues[].type` (required, timeline vocabulary) and the exported schema follows.

## BUG-D1-1: campaign layer namespace cycle through campaign_evidence
- Node: D1  | Tags: orbital_dynamics
- Symptom: `mix orbital.layers` reports a namespace cycle in layer `campaign` once `campaign_evidence` exists (cadence_import <-> campaign_evidence <-> campaign_planner <-> candidate_refresh <-> operational_readiness <-> operator_review <-> recommendation_risk_context <-> timeline_feedback_report).
- Suspected cause: the stage registries and family declarations call the old stage code (collect adapters, `SourceReportSummary.build`, `ScalarValues`, review-row helpers) and that code calls the registries. Inherent while only two families are migrated; the old campaign namespaces were already acyclic only because the new one did not exist.
- Files: packages/orbital_dynamics/layers.exs (campaign layer carries `namespace_cycles: false`)
- Status: open after D4. D4 removed `recommendation_risk_context` from the cycle; the rest (cadence_import, campaign_evidence, campaign_planner, candidate_refresh, operational_readiness, operator_review, timeline_feedback_report) needs the G2/G3 split. 612 upward edges are listed in `refactor/analysis/campaign_back_edges.txt`; remove the option when G2/G3 land.
- Update (BF5b): fixed for orbital_campaign, orbital_replanning and orbital_review (flag removed). Their cycles were contract validators reading producers while spec checks read contracts; layers are now producers < contracts < spec checks < specs < catalog. In orbital_review the row families and the operator-review/handoff-manifest helpers were merged (`Orbital.Review.Families.Support.*`, `Families.<Family>.OperatorPackage`). Remaining: orbital_campaign_evidence, see BUG-G2-1.
- Status: fixed in BF5c. Nothing remains: the last campaign-layer flag (orbital_campaign_evidence) was removed with BUG-G2-1.


## BUG-C5d-1: orbital_planning ops_planning layer has a namespace cycle after the resource validator move
- Node: C5d | Tags: orbital_planning, [layering]
- Symptom: `communications <-> contracts <-> resource_filter <-> resource_projection <-> resource_summary`. The moved legacy validators (`contracts/`) read producer capabilities (`ResourceFilter.capabilities/0`, `ResourceProjection.capabilities/0`) while the specs call the validators (bridge).
- Workaround: `namespace_cycles: false` on the layer, like mission_analysis/mission_reference. Goes away when the bridges are split into spec fragments and `semantic_checks`.
- Status: open
- Status: fixed in BF5b. `ops_planning` moved to activity, contacts, governance, resources and timeline; the flag is gone from all five. Contract validators now sit in the (previously empty) `contracts` layer, spec check modules in a new `spec_checks` layer above it. Real code cycles: activity (`Facets` split from `FacetTable`; normalize, timeline and lifecycle policies merged under `Orbital.Activity.Timeline`), timeline (`Orbital.Timeline.Transitions`).

## BUG-C5d-2: ResourceSummaryTest expects ArgumentError for atom trust_boundary / source_quality that no longer raises
- Node: (pre-existing at the C5d start, unverified on a clean integration checkout) | Tags: orbital_dynamics, [test]
- Symptom: `resource_summary_test.exs:620` and `:680` (`assert_raise ArgumentError, ~r/trust_boundary must be a non-empty string/`) fail with "nothing was raised". `ResourceSummary` (orbital_planning) is untouched by C5d; the atom value is presumably stringified before the check since an encoding change.
- Status: fixed (same as BUG-M1-5, restored in BF-1; ResourceSummaryTest passes in the M2 full run)

## BUG-INT-1: plan_delta.v1 validation now fails with "must equal planned_activity.v1"
- Node: found by the orchestrator after the C5 merges (suspect C5b planned_activity spec, or C5e plan_delta spec nesting) | Tags: orbital_dynamics, spec, test
- Symptom: CampaignRepairStrategyContractsTest "validates standalone repair and strategy decision contracts" fails. The schema_contract const check looks applied to the wrong nested contract.
- Files: plan_delta / planned_activity specs; test/orbital_dynamics/schema/campaign_repair_strategy_contracts_test.exs
- Status: fixed in C5f (DEC-C5f-3): the converter copied a schema-only `const "planned_activity.v1"` on `cadence_import.schema_contract` into every spec embedding a planned activity; real contact activities carry `proposed_contact.v1` there. Constant removed from all five specs.

## BUG-INT-2: timeline model_limits error message changed
- Node: C5b (suspected) | Tags: orbital_planning, spec, test
- Symptom: TimelineTest "preserves out-of-range unit interval activity context..." expects "must match timeline model limits" but gets "must match timeline report model limits". Decide which wording is right, then align the spec and test.
- Status: fixed in BF-2. The old validator's wording is "must match timeline model limits" (recorded in the equivalence snapshot); `operational_timeline_report_spec.ex` had the converter default "timeline report model limits". Spec message aligned; the other timeline contracts keep "report" (their old validators used it). TimelineTest passes.

## BUG-INT-3: embedded contact_allocation_report now requires station_calendar_report
- Node: C5c / C2 contact_allocation pilot (suspected) | Tags: spec, regression
- Symptom: RepairCandidateRefreshSourceReportsTest raises invalid candidate_refresh.v1: "$.contact_allocation_report.station_calendar_report is required". Probably a field that should be required only standalone (`required: :standalone`) is now required when embedded too.
- Status: fixed in C5c2 (candidate_refresh_spec fragment sub-reports made optional)
## BUG-D2b-1: six tests fail on the integration tip (not caused by D2b)
- Node: (pre-existing at the D2b start; confirmed on a scratch copy of the integration tip, 504512e9a) | Tags: orbital_dynamics, [test]
- Symptom: `freshness_unknown_build_test.exs:9` (`freshness_report.accepted_snapshot_age_s` must be a number: the spec marks it required while the report records `nil` when unknown), `capabilities_test.exs:293` (activity template instantiation: "artifact validation failed safely"), `timeline_test.exs:825` (message "must match timeline report model limits" vs the test's "must match timeline model limits"), `schema/campaign_repair_strategy_contracts_test.exs:9` (`$.planned.cadence_import.schema_contract` must equal "planned_activity.v1"), `campaign_planner/repair_candidate_refresh_source_reports_test.exs:10` and `repair_candidate_refresh_allocation_filter_test.exs` (`$.contact_allocation_report.station_calendar_report` is required). Presumably the C5e/C5f spec migrations; `BUG-PRE-2`'s golden test fails as before.
- Files: the test files above; `contracts/freshness_report_spec/`, `contracts/candidate_refresh_spec/`
- Status: fixed. `freshness_unknown_build_test` (nullable freshness fields, BF-2), `capabilities_test` (BUG-C5f-1), `timeline_test` (BUG-INT-2, BF-2), `campaign_repair_strategy_contracts_test` (BUG-INT-1), the two contact_allocation tests (BUG-INT-3) all pass on the BF-2 tip.

## BUG-INT-4: specs reject null where the old validators accepted it (systemic)
- Node: C5 spec conversions (generator / nullability) | Tags: spec, regression
- Symptom: null is rejected for campaign_plan `assumptions.downlink_rate_mb_s`, candidate_refresh `freshness_report.accepted_snapshot_age_s` (also BUG-D2b-1) and `contact_intents[].approval_status`. The old validators accepted null for these optional or unknown values.
- Fix: audit every spec with a script. For each field, check whether the old validator snapshot accepted null, and add `nullable: true` where it did. Also check the generator (`schema_to_spec.py`).
- Status: fixed in BF-2 (DEC-BF2-1, DEC-BF2-2). Audit: `refactor/scripts/BF2/null_audit_{generate,old}.exs` + `null_audit_compare.py` (old validators from `git archive 5670afaa9^`). 251 fields rejected null where the old validator passed it; 30 were type-checked by the old validator (nullable declared in 25 declarations covering 29 field paths; the 30th, campaign_plan generated_at, was reverted, list in `refactor/scripts/BF2/nullable_fields.tsv`), 221 were not checked at all (left strict). `freshness_report.v1` and the `candidate_refresh` `freshness_report` `{accepted_snapshot_age_s, current_epoch_s, horizon_starts_at_s, horizon_start_offset_s}` are nullable (fixes the BUG-D2b-1 freshness test). `campaign_plan` `assumptions.downlink_rate_mb_s` could not be reproduced (the field is optional and accepts null at all five places it occurs); the plan's `generated_at` was excluded after a schema test pinned it as a string. `contact_intents[].approval_status` was an enum miss, not a null: candidate_refresh admits `not_evaluated` (the old check ran only with a policy decision); the campaign_plan fragment keeps the enum (its old validator enforced it). Root cause: `schema_to_spec.py` took nullability only from the old exported schema; it now takes `--nullable` (the audit list). Coverage limit: only fields present in `study_results/` base artifacts are audited.

## BUG-INT-5: summary producers omit empty id lists that specs now require
- Node: C5c2 (link_capacity_summary), possibly others | Tags: spec, regression
- Symptom: a link_capacity_summary with no selected contacts fails validation, because the producer omits the empty list and the spec marks it required.
- Fix: make the producer emit `[]`, or make the field optional to match the old validator. Audit the other summaries for the same pattern.
- Status: fixed in BF-2 (DEC-BF2-3). The old registry and validator required `contact_ids` / `selected_contact_ids` too (the old validator failed on the same summary): the producer (`link_capacity/summary.ex`) dropped the empty lists; it now emits `[]`. Regression test `test/orbital_dynamics/link_capacity_summary_empty_ids_test.exs`. Other summaries: registry-required lists equal the spec-required lists for every contract but `candidate_activity` (checked), and `empty_list_to_nil` only feeds lists the specs declare optional.
## BUG-C5g-1: orbital_dynamics tests that fail for reasons outside C5g
- Observed while running the C5g test set (`artifact_spec`, `schema`, `schema_export`, cadence import, operator review, operational readiness, timeline feedback, golden, study result tests): 
  - `GoldenArtifactTest` "checked-in campaign plan matches the deterministic study run path" (known: BUG-E5-1 / BUG-PRE-2).
  - `Mix.Tasks.OrbitalDynamics.Schema.LintTest` "checked-in study_results schema validation batch report is fresh": `study_results/study_checkpoint_v1.json` is missing from the checked-in `schema_validation_batch_report_v1.json` (155 vs 156 files).
  - `ValidationEvidenceContractsTest` "validates reference fixture reports" and "validates standalone validation evidence fixtures": checked-in `study_results/validation_reference_fixtures.json` has 210 fixtures, the code has 211 (BUG-C1-1 family).
  - `CampaignRepairStrategyContractsTest` "validates standalone repair and strategy decision contracts": `plan_delta.v1` rejects `$.planned.cadence_import.schema_contract` ("must equal planned_activity.v1"); `CampaignRepairSourceContactIntentHandoffContractsTest` (setup_all): `candidate_refresh.v1` rejects `$.contact_intents[1].approval_status` (enum). Both are C5e specs (`PlanDeltaSpec`, `CandidateRefreshSpec`), not touched by C5g.
- Status: fixed in BF-2 apart from the golden test (BUG-E5-1 / BUG-PRE-2 / BUG-A1-1, out of scope). `schema_validation_batch_report_v1.json` regenerated (156 files); `validation_reference_fixtures.json` regenerated (211 fixtures, contract count 129) with the pin in `validation_test.exs` 210 -> 211; the `study_checkpoint` fixture had no observations in the test support (added `study_checkpoint_fixture_observations`); the `manifest_field_reference` fixture expected the pre-C5g `$`-terminated stable-id pattern (checked-in artifact and code carry `(?![\s\S])`); the `schema_validation_batch_report` fixture counts 155 -> 156; `validation_test` asserted the outer `$.status` message together with a nested one, but the spec skips a contract's semantic checks while nested reports are invalid, so the test now asserts both cases separately; `plan_delta` / `candidate_refresh` items fixed earlier (BUG-INT-1) and in BF-2 (`approval_status`). Level5WorkflowTest: `artifact_contract_count` 128 -> 129 in `docs/feature_set/level5_workflow.md`.
## BUG-D2c-1: provider counteroffer replay names the wrong `source` for a candidate source summary
- Node: D2c | Tags: orbital_dynamics, [oracle]
- Symptom: `candidate_refresh.provider_counteroffer_replay_summary` of a refresh with a candidate source summary has `source` `...request_source_report_summary.timeline_activity_state` instead of `...provider_counteroffer_report`; asserted by `campaign_planner/strategy_provider_counteroffer_source_report_test.exs:151`.
- Suspected cause: copy-paste in the old `ReplaySummary.ProviderCounteroffer`; kept as `branch_source_key` in `Families.ProviderCounteroffer.Provenance`.
- Files: `families/provider_counteroffer/provenance.ex`, the test above
- Status: open
- Status: fixed in BF5a. Dropped `branch_source_key` from the provider counteroffer provenance declaration (and from the family engine, no other user); the candidate-source summary now names `...candidate_refresh_request_source_report_summary.provider_counteroffer_report`. Test expectation in `strategy_provider_counteroffer_source_report_test.exs` updated.

## BUG-D2d-1: integer zero counts count as pressure in the readiness and validation kinds
- Node: D2d | Tags: orbital_dynamics, [oracle]
- Symptom: `RiskKinds` kinds `operational_readiness`, `import_readiness`, `resource_availability`, `validation_refresh` treat a risk whose count field (`import_readiness_row_count`, `schema_validation_row_count`, `resource_availability_pressure_count`, ...) is the integer `0` as carrying the pressure of that specialised gate: the old code compared `numeric_or_nil(0) not in [nil, 0.0]` and `0 !== 0.0`.
- Suspected cause: a local `numeric_or_nil` that kept integers while the comparison list holds floats. Kept as `{:numeric_not_in, [nil, 0.0]}` (the `Match` matcher documents it) so the oracle stays identical; fixing it moves risks between the readiness, import, training, schema and resource kinds, which changes score terms.
- Files: `campaign_evidence/families/risk_kinds.ex`, `orbital_lineage/lib/orbital/lineage/match.ex`
- Status: fixed in BF-2: `{:numeric_not_in, [nil, 0, 0.0]}` in `risk_kinds.ex` (a zero count of either kind is no pressure); `Match` doc updated. See the node report for the oracle result.
## BUG-C5f-1: activity template instantiation validated against a deleted `ActivityTemplateCatalog.Contract` (fixed)
- Node: C5f (found), introduced by C5b | Tags: orbital_planning, [test]
- Symptom: `capabilities_test.exs:293` ("artifact validation failed safely"); also listed in BUG-D2b-1.
- Cause: `resolve_activity_template/1` still called `ArtifactContract.validate(template, __MODULE__.Contract)` after C5b deleted that module; the rescue in `Contract.run/4` hid the `UndefinedFunctionError`.
- Fix: validate through `ActivityTemplateCatalog.TemplateSpec.validate/1` (`packages/orbital_planning/lib/orbital_dynamics/activity_template_catalog.ex`).
- Status: fixed

## BUG-INT-6: CampaignContactIntentsTest fails: assumptions.downlink_rate_mb_s "must be a number"
- Node: spec migration (campaign_plan spec; BF-2 could not reproduce it from study_results) | Tags: spec, regression
- Symptom: test/orbital_dynamics/campaign_planner/campaign_contact_intents_test.exs:9 fails on the integration tip. A plan built with contact intents carries `assumptions.downlink_rate_mb_s` as nil or non-number, and the campaign_plan spec rejects it.
- Fix: reproduce the plan the test builds, then compare the old validator snapshot against the spec for that field (nullable, or a producer fix).
- Status: fixed in BF-4 (see Resolution below). Confirmed at M2: `campaign_contact_intents_test.exs:9` fails with `$.assumptions.downlink_rate_mb_s` "must be a number".
- M3 update: still open at M3 (same test, same error).
- Resolution: fixed in BF-4 (DEC-BF4-1). The error came from the embedded `link_capacity_report` (`assumptions.downlink_rate_mb_s`), not the plan: the test's policy carries `"2.0"` as a string, the planner parses it, `LinkCapacity.report` copied the raw string. Producer fixed to report the numeric effective rate.
- M4a: confirmed fixed, `campaign_contact_intents_test.exs` passes in the full dynamics run.
## BUG-C7-1: certificate observation test expects `$.claim` error path (pre-existing)
- Node: C7  | Tags: orbital_dynamics, [test]
- Symptom: `LocalSearchOptimizationCertificateFixtureTest` "canonical bounded certificate fixture..." fails identically on the integration tip: struct carrier yields `$.claim.__struct__`-style paths, the test wants `$.claim`. Also 3 `OptimizerLocalSearchCertificateTest` failures at the tip.
- Suspected cause: spec-engine error paths changed by C6/C6u.
- Files: packages/orbital_dynamics/test/orbital_dynamics/validation/local_search_optimization_certificate_fixture_test.exs
- Status: fixed in BF-4 (see Resolution below). Confirmed at M2: 4 tests fail (fixture test:23, certificate tests :851, :900, :1088); the error carriers are `$.claim.__struct__`, `$.evaluations[0].score` rows without the typed path, and a missing "issue budget exhausted" envelope message, so more than the error path changed (spec-engine behaviour for struct carriers and the issue budget).
- M4a: confirmed fixed; the four certificate tests and the fixture test pass in the full dynamics run.
- M3 update: still open at M3, the same four tests fail with the same errors. Status stays open.
- Resolution: fixed in BF-4 (DEC-BF4-2). Struct carriers now report `$.claim` `must be a map` (engine fix in `Spec.Validator`); the other expectations were pre-C5a cascade/envelope assumptions and were updated with justification.

## BUG-INT-7: candidate-refresh policy fingerprint hashes module code (EventTiming)
- Node: found by C7 (behaviour predates the refactor) | Tags: design, fingerprint
- Symptom: removing code from `Orbital.Events.EventTiming` changed the candidate-refresh `policy_fingerprint` and `refresh_id`. The fingerprint hashes a module's compiled code or source rather than declared policy data, so any edit to that module changes artifact identity.
- Fix: base the fingerprint on declared policy data and versions only.
- Status: fixed in BF-3. `JsonTerms.fingerprint_normalized/1` now drops `executable_beam_digests` (and `policy_fingerprint`) before hashing, so `policy_fingerprint`/`refresh_id` depend on declared policy data and versions only. The beam digests stay in the policy document and `ExecutionPolicy.verify_executable_modules/1` still detects code drift against them (drift is a separate check, not policy identity). Values changed: fixture `candidate_refresh_execution.v1` fingerprint 6a72e107... -> 7478970e..., refresh_id `candidate_refresh:scenario_a:7c174af0ac41c730` -> `...:10b6864f770aff6b` (evidence `level5_contract_artifacts.json`, regenerated `validation_reference_fixtures.json`); runner test now asserts the fingerprint is stable under hot reload while digests change. Declared in oracle_expected.md.

## BUG-M2-1: checked-in capability catalog is stale after C7 removed four validation facades
- Node: C7 | Tags: orbital_dynamics, [fixture]
- Symptom: `CapabilitiesTest` "public capability catalog artifact is JSON-facing and schema-valid" (capabilities_test.exs:147) fails: `study_results/capability_catalog_v1.json` `validation.models.public_facades` lists 13 names; the live catalog has 9. Missing from live: `validation_reference_fixtures`, `validation_reference_fixture`, `verify_validation_reference_fixture`, `validation_reference_fixture_report`. This is the only diff in the artifact.
- Cause: C7 removed those four names from the orbital_assurance capabilities (its node report says so) but did not regenerate the checked-in catalog (the test was not in its targeted set).
- Fix: regenerate `study_results/capability_catalog_v1.json` from `OrbitalDynamics.capability_catalog_artifact/0` (a one-name-list diff; declare in oracle_expected). Decide separately whether the facades should have left the catalog.
- Status: fixed in BF-3. Regenerated from `OrbitalDynamics.capability_catalog_artifact/0` (one-line `public_facades` list change, 13 -> 9 names). The four facades were deliberately removed by C7 (DEC-C7-3), so the catalog should not list them. The evidence fixture `capability_catalog_artifacts.json` `public_validation_facade_count` 13 -> 9 and `validation_reference_fixtures.json` follow. CapabilitiesTest passes.

## BUG-M2-2: six strategy tests time out at 60 s in the full suite under load (pass alone)
- Node: perf/test hygiene (same family as BUG-M1-8) | Tags: orbital_dynamics, [test]
- Symptom: with three suites and the oracle running, dynamics took 2122 s of ExUnit time (M1: 797 s) and six tests hit the 60 s default timeout: `campaign_artifact_fixture_test.exs:241`, `strategy_operator_review_comms_filter_pressure_test.exs:10`, `strategy_result_artifact_row_wrapper_refresh_test.exs:10`, `strategy_branch_local_operational_feedback_test.exs:805`, `file_backed_facade_test.exs:40`, `schema/campaign_strategy_produced_surface_contracts_test.exs:713`. Rerun together on a quieter machine: all six pass (34.6 s for the seven files including the capability test). Every one runs `Schema.validate_artifact` on a full campaign strategy; the stack traces are in the spec engine (`Map`/`Keyword`/`:maps` folds).
- Cause: not a logic error; strategy validation is expensive (several seconds each, more under load) and the default timeout is tight. Whether strategy validation itself got slower since M1 is unmeasured (the M1 suite had the same contention but only one such timeout).
- Fix: `@tag timeout:` on these tests (as BF-1 did for BUG-M1-8) or a module-level timeout; profile `Schema.validate_artifact` on `campaign_strategy.v3` (a speed-up there would remove the cause).
- Status: fixed in BF-3 (timeout; speed not changed). `@tag timeout: 180_000` on the six tests (names, since line numbers moved: curated strategy artifact fixtures, operator review comms refresh, row wrapper refresh, review package feedback refresh, file-backed strategy request, Cadence import manifest source drift). Profile of `Schema.validate_artifact` on the checked-in `campaign_strategy.v3` artifact (38 MB as an Erlang term): first call 9.6 s (cold: spec/schema caches), later calls 2.2 s each, on a quiet machine. So a single validation is about 2 s warm and the six timeouts are load plus cold start, not a hang. `:eprof` is not available in this OTP build, so no function-level profile; the stack traces point at the generic map/keyword folds in the spec engine, which C6u is changing, so optimisation is left to it. Whether it slowed since M1 remains unmeasured (needs an idle machine).

## BUG-M2-3: error paths of embedded execution_report differ in validation/generated/ground_track_crossings.json
- Node: C5g | Tags: [oracle], spec
- Symptom: the validation report of `ground_track_crossings` (which fails at baseline too, "must sum to scenario_count" and "must equal 2") now reports its error paths as `$.execution_report.node_distribution` / `.scenario_count` instead of `$.node_distribution` / `$.scenario_count` (4 paths: 2 errors, 2 remediations). The new path is the correct location; the old validator reported it relative to the embedded report.
- Cause: `execution_report_spec` (C5g) validates the embedded report with a path prefix.
- Status: benign, not declared at C5g; declared retroactively in oracle_expected (M2). The underlying baseline failure of that artifact is unchanged.
- Status: wontfix (declared). The new error paths are the correct locations and the change is declared in oracle_expected (M2); the underlying baseline failure of that artifact is unchanged.

## BUG-G2-1: orbital_campaign_evidence namespaces cycle (`namespace_cycles: false`)
- Node: G2  | Tags: orbital_campaign_evidence
- Symptom: `mix orbital.layers` reports `campaign_evidence <-> campaign_planner <-> candidate_refresh` as a namespace cycle in the package's single layer (the pressure-branch, source-report and feedback code spans the three namespaces). The package opts out with `namespace_cycles: false` in its `layers.exs`.
- Suspected cause: the three namespaces were one campaign layer; the carve cut by package, not by namespace. R3 renames them (`Orbital.CampaignEvidence.*`); a follow-up should split them into layers (helpers < families < branches) or sub-namespaces.
- Files: packages/orbital_campaign_evidence/layers.exs
- Status: open
- Update (BF5b): flag kept in orbital_campaign_evidence. Cycles (6): (1) `candidate_refresh <-> families <-> operational_readiness_source_reports <-> source_entries`: ~200 file edges, `families/*` call the shared helpers under `candidate_refresh` (`source_report_summary/common*`, `value_encoding`, `source_objectives/*`, `operational_feedback`, `station_availability`, `station_capacity`, `result_artifact_trust_boundary`) while `candidate_refresh/*` dispatches into `families/*`; (2) `branch_event_application <-> branch_operational_feedback <-> derived_degraded_spacecraft_branches`; (3) `contact_intent_pressure_branches <-> contact_intent_review_rows <-> review_row_sources`; (4) `objective_pressure_contexts <-> score_term_identifiers`; (5) `timeline_diff_contact_feedback_events <-> timeline_diff_link_quality`; (6) `timeline_diff_observation_{events,feedback_events,fields,identity}`.
  Plan: for (1) rename the shared helpers into a new lowest namespace (`Orbital.CampaignEvidence.Common.*`, about 20 modules; a rename map under refactor/scripts/BF5b and `mix orbital.rename`, no logic change) so `families` and `candidate_refresh` both depend on it only; the `source_entries -> families/collect` back edge then goes through the dispatch layer. For (2) to (6) merge each group into one directory namespace (group by file-name prefix, e.g. `timeline_diff/observation_*`), which is a pure rename. Expect about 60 module renames and ~600 reference rewrites; do it as one node.
- Status: open (BF5b)
- Status: fixed in BF5c. The shared helpers moved into `Orbital.CampaignEvidence.Common.*` (operational feedback rows, source objectives, source report helpers, station availability/capacity, result artifact trust boundary, token encoding); the dispatching side (`SourceReportSummary`, `OperationalReadiness.SourceReports`, `SourceEntries`, `TimelinePreservation.Input`) moved into `Families`; the five single-file cycles merged into `DegradedSpacecraftBranches`, `ContactIntentRows`, `ObjectivePressure`, `TimelineDiffContact`, `TimelineDiffObservation` (76 renames, `refactor/scripts/BF5c/`). `namespace_cycles: false` is gone; layers are common < producers < contracts.


## BUG-G4a-1: capability catalogue `public_facades` lists name removed `OrbitalDynamics` functions
- Node: G4a  | Tags: orbital_dynamics, [test]
- Symptom: `capabilities_test` "public capability facades resolve to exported top-level functions" failed once the facade was thinned. It now accepts `OrbitalDynamics.FacadeCompat` as well (temporary).
- Suspected cause: lower packages declare `public_facades: [...]` capability metadata (including `optimizer_capabilities` in the top facade) naming functions that only existed on the facade. Artifact content, so changing it is a capability-shape change.
- Files: packages/orbital_dynamics/test/orbital_dynamics/capabilities_test.exs; `public_facades` in the package capability modules
- Status: resolved by G4b4 (DEC-G4b4-1: names kept as operation identifiers; test checks shape; FacadeCompat clause removed)
- Status: fixed in G4b4.

## BUG-G4b1-1: tests assert removed facade functions via function_exported?(OrbitalDynamics, ...) (G4a missed non-call references)
- Node: G4b1  | Tags: orbital_dynamics, [test]
- Symptom: fail on current integration: `resource_state_trace_test` (:resource_state_trace/2), `communications/downlink_link_budget_test` (:downlink_link_budget/2), `timeline_test` "advertised activity-state facade" (:timeline_activity_state/3) assert `function_exported?(OrbitalDynamics, ...)`; `mix/tasks/orbital_dynamics.level5_workflow_test` expects remediation text "orbital_dynamics.campaign.lint" but G4a changed it to "mix orbital.replanning.lint".
- Suspected cause: G4a rewrote only call syntax; these tests reference facade names as atoms / expect old task text. Belong to G4b2 (resources, link, timeline) and G4b3 (replanning).
- Files: packages/orbital_dynamics/test/orbital_dynamics/{resource_state_trace,timeline}_test.exs, communications/downlink_link_budget_test.exs, test/mix/tasks/orbital_dynamics.level5_workflow_test.exs
- Status: fixed (resource_state_trace, downlink_link_budget and timeline tests retargeted in G4b2/G4b3; Level5 remediation text fixed in G4b3; all green at M4a. Level5WorkflowTest has a new, separate failure, BUG-M4-3)

## BUG-R3-1: candidate-refresh ids depend on the BEAM md5 of the executable modules
- Node: R3  | Tags: orbital_campaign, orbital_astro, [oracle], [test]
- Symptom: editing only two error strings in `Orbital.Astro.Scenario` changed `model_assumptions.executable_beam_digests.scenario`, hence the `refresh_id` hash, failing `validation_test` "builds deterministic reference fixture reports" (fixture.artifact.candidate_refresh_execution.v1). Reverted the edit.
- Suspected cause: `ExecutionPolicy.Executables` digests compiled modules; any source edit of those modules (including renames) changes ids baked into fixtures.
- Files: packages/orbital_campaign/lib/orbital/campaign/candidate_refresh/execution_policy/executables.ex
- Status: open (design smell; no artifact change in R3)
- Status: fixed in BF5a. `BuildRefreshId` now hashes the captured execution policy without `executable_beam_digests` (the policy keeps its declared `module_allowlist` and `policy_fingerprint`, which already excluded digests, BUG-INT-7). Digests stay in the policy only for drift verification (`verify_executable_modules/1`, tests unchanged). New test in runner_test. Fixture refresh_id `candidate_refresh:scenario_a:10b6864f770aff6b` -> `...:f97ebaef78190182` in `level5_contract_artifacts.json` and `validation_reference_fixtures.json`.

## BUG-R3-2: top-package prose and strings still name OrbitalDynamics modules
- Node: R3  | Tags: orbital_assurance, orbital_astro, orbital_evidence
- Symptom: 4 artifact-visible strings (see DEC-R3-3) plus 2 Scenario error messages still say `OrbitalDynamics.*`; they need a content-change node that regenerates fixtures.
- Status: open
- Status: fixed in BF5a. `grep -rn "OrbitalDynamics\." packages/*/lib | grep -v "^packages/orbital_dynamics/"` is empty. Scenario errors now name `Orbital.Foundation.CentralBody` / `Orbital.Foundation.Maneuver.ImpulsiveBurn`; artifact strings use declared ids or prose (see oracle_expected BF5a). Left as recorded: frozen equivalence corpus `orbital_assurance/test/fixtures/equivalence/model_acceptance_report.v1.artifacts.json`, and hand-written evidence prose in `orbital_evidence/priv/reference_fixtures/*.json` ("generated by OrbitalDynamics...", not generated by lib code).

## BUG-M4-1: lighting_summary_consumer_totality_test reads the pre-R3 source paths
- Node: M4a (caused by R3 path moves) | Tags: orbital_campaign, test
- Symptom: `Orbital.Campaign.CandidateRefresh.LightingSummaryConsumerTotalityTest` "consumer lighting summary wrappers do not suppress unexpected helper shapes" (`packages/orbital_campaign/test/orbital/campaign/candidate_refresh/lighting_summary_consumer_totality_test.exs:333`) raises `File.Error`: could not read `lib/orbital_dynamics/candidate_refresh/observation_candidate.ex`.
- Suspected cause: the test reads two source files by package-relative path; R3 moved them. Same class as BUG-M1-9. Fix: use `lib/orbital/campaign/candidate_refresh/observation_candidate.ex` and `lib/orbital/campaign/planner/activity_candidate.ex` (both exist).
- Files: the test above
- Status: open
- Status: fixed in BF5c. The test resolves the two sources through `module_info(:compile)[:source]`, so file moves no longer break it.


## BUG-M4-2: StudyTest "rejects invalid scenario maneuvers" expects the renamed module in an error message the lib still spells the old way
- Node: M4a (caused by R3 keeping `Scenario` error text, BUG-R3-2) | Tags: orbital_studies, orbital_astro, test
- Symptom: `Orbital.Studies.StudyTest` (`packages/orbital_studies/test/orbital/studies/study_test.exs:91`) expects "maneuvers must be a list of Orbital.Foundation.Maneuver.ImpulsiveBurn structs"; `packages/orbital_astro/lib/orbital/astro/scenario.ex:67` still raises "... OrbitalDynamics.Maneuver.ImpulsiveBurn structs".
- Suspected cause: R3's namespace rename rewrote the test literal but the lib string was deliberately kept (ca3ae6132: the Scenario module's BEAM digest is part of candidate-refresh ids). Fix belongs with BUG-R3-2 (change the string, regenerate the refresh-id fixtures), or, if that is deferred, restore the old literal in the test.
- Files: orbital_studies test above, orbital_astro `scenario.ex:57,67`
- Status: open
- Status: fixed in BF5c. `StudyTest` is green (BF5a changed the Scenario message); no change needed.


## BUG-M4-3: Level5WorkflowTest pins the pre-R3 builder name
- Node: M4a (caused by R3 renames) | Tags: orbital_dynamics, test
- Symptom: `Mix.Tasks.OrbitalDynamics.Level5WorkflowTest` "checked JSON index links and executes the bounded V1 V2 V3 workflow" (`packages/orbital_dynamics/test/mix/tasks/orbital_dynamics.level5_workflow_test.exs:57`, assertion at line 434) expects `hard_eligibility["builder"] == "OrbitalDynamics.CampaignPlanner.LocalSearchSupport.hard_feasibility/1"`; the producer now reports `Orbital.Campaign.Planner.LocalSearchSupport.hard_feasibility/1`.
- Suspected cause: R3 renamed the module (and its string) but the dynamics-side test literal was not in the R3 rename map or targeted run. Fix: update the literal in the test (the value is a module-name string in the materialization output; the oracle corpus does not contain it).
- Files: the test above
- Status: open
- Status: fixed in BF5c. Literal updated to `Orbital.Campaign.Planner.LocalSearchSupport.hard_feasibility/1`. The string is the hand-written `builder` descriptor of the indexed request in `docs/feature_set/level5_workflow.md` (it names a test-support function), not generated artifact content, so it stays a plain descriptor.


## BUG-M4-4: campaign_equivalence_test "campaign_strategy.v4: validator agrees with the recorded old validator" exceeds its 30 minute timeout
- Node: M4a (known since C5f/C6u2/G4b4) | Tags: orbital_dynamics, test, performance
- Symptom: the test times out after 1_800_000 ms in the full dynamics suite; `campaign_repair.v3` (same kind, `@tag slow`) completes. It is the only reason the dynamics suite takes 2578 s at all with 2964 tests.
- Suspected cause: the test validates every recorded strategy artifact against the recorded old validator snapshots on one process; the cost is the spec validator on very large `campaign_strategy.v4` artifacts (BUG-M2-2 profile). BF-4 sped the validator up, not enough for this corpus.
- Files: packages/orbital_dynamics/test/orbital_dynamics/artifact_spec/campaign_equivalence_test.exs
- Status: open (known slow; run it separately or `--exclude slow:true`)
- Status: fixed in BF5c. `test_helper.exs` excludes `slow: true` by default; `mix test --include slow` runs them (README). Profile: the corpus validates a 35 MB strategy artifact about 800 times at ~1.6 s each (linear in artifact size, no quadratic found), so ~22+ minutes is inherent to the corpus.


## BUG-BF5b-1: lighting_summary_consumer_totality_test reads a pre-rename source path
- Node: BF5b  | Tags: orbital_campaign, [test]
- Symptom: `packages/orbital_campaign/test/orbital/campaign/candidate_refresh/lighting_summary_consumer_totality_test.exs:333` fails with `File.read!("lib/orbital_dynamics/candidate_refresh/observation_candidate.ex")` (file not found). Not caused by BF5b (path predates it).
- Suspected cause: test lists source files by old `lib/orbital_dynamics/...` paths.
- Files: the test above
- Status: open
- Status: fixed in BF5c. Same fix as BUG-M4-1.

## BUG-M5-1: Level5WorkflowTest failed because the rewritten top-package README dropped the level5_workflow.md link
- Node: M5  | Tags: orbital_dynamics, test
- Symptom: `Mix.Tasks.OrbitalDynamics.Level5WorkflowTest` "checked JSON index links ..." assertion `File.read!(source) =~ "](docs/feature_set/level5_workflow.md)"` fails; README is a documentation_links source in the workflow index.
- Suspected cause: P5c rewrote `packages/orbital_dynamics/README.md` and missed that the workflow index lists it.
- Files: packages/orbital_dynamics/README.md
- Status: open
- Status: fixed in M5 (orchestrator): README "Documentation" section restores the link; test passes (3).

## BUG-P5h-1: DistributedStudyRunnerTest cannot connect a peer node on this machine (environmental)
- Node: M5b  | Tags: orbital_dynamics, test, environment
- Symptom: the 3 tests fail in `prepare_peer/2` with `true = Node.connect(peer_node)` (MatchError false).
- Cause: environmental, not code. A minimal probe outside the project (`elixir --sname probe_a` plus `:peer.start_link` and `Node.connect`) also returns false. The short hostname now resolves through the Tailscale search domain to 100.87.31.37, and distribution does not connect over it. The test passed at M5 (2026-12-06).
- Files: packages/orbital_dynamics/test/orbital_dynamics/distributed_study_runner_test.exs
- Status: open (environmental). The test should skip instead of crash when `Node.connect` fails: `prepare_peer` rescues `ErlangError` but the MatchError has no `:original`. See BF in M5b.
- Status: fixed in M5b (orchestrator). A failed `Node.connect` now takes the test's existing skip path; distribution on this host is still unavailable (environmental).
