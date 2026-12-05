# C5a Spec migration: core/astro/assurance/studies-owned artifacts
Status: PARTIAL (study_manifest.v1 not converted, DEC-C5a-6; two artifacts bridged)

## What changed
- 22 of the 23 batch artifacts are spec-derived and registered in their producer package's `ArtifactCatalog` (new for orbital_assurance, orbital_astro, orbital_studies; each registered under `:artifact_catalogs` in its `mix.exs`, `import_deps: [:orbital_artifact]` added to their formatters). `study_checkpoint.v1` has a new spec (DEC-C5a-5). The old registry entries, validators, router/dispatch/JSON-schema modules and the `JsonDocument` wrapper branches of these artifacts are deleted; 4 registry modules and 24 contract/schema modules are gone.
- `Orbital.Artifact.Spec`: `schema_keywords:` may be `{module, function, args}`, evaluated when the schema is built (DEC-C5a-1; test added); `vector(n)` no longer raises on an improper list (test added).
- `Schema.EmbeddedContractJsonSchema` returns the spec's schema for spec-backed contracts (DEC-C5a-7).
- Tooling: `refactor/scripts/C5a/` (artifact table, `record.sh` / `record_all.sh` / `record.exs` snapshot recorder with `EXTRA_LEGACY` for already-edited callees, `gen.sh`, `make_equivalence_test.py`, `remove_registry.py`, `dead_modules.py`, `schema_diff.py`, `bases/*.exs` base-artifact builders).

## Artifact table
Spec paths are relative to the producer package `lib/`. Equivalence = recorded old validator (git `861a71cbb`) vs spec over the C2 corpus; every row: 0 unexpected differences, every real base artifact keeps the old verdict.

| artifact | spec module (path) | bridged? | old modules deleted | left for C6 |
|---|---|---|---|---|
| local_search_optimization_certificate.v1 | `Orbital.Optimization.LocalSearchCertificate.Spec` (+ `spec/` fragments), orbital_optimization | yes: `ContractChecks` (replay checks) | `LocalSearchCertificate.Contract`, `Schema.LocalSearchOptimizationCertificateJsonSchema` | `Schema.Report` special case for the certificate |
| pareto_frontier_report.v1 | `Orbital.Optimization.ParetoFrontierReportSpec` | no | `ParetoFrontierContracts`, `OptimizerReportJsonSchema`, `OptimizerReportPropertyDispatch`, registry entry | `DecisionSupportValidation.validate_pareto_frontier_report/3` (now `Catalog.validate_embedded`, called by campaign) |
| ranking_comparison_report.v1 | `Orbital.Optimization.RankingComparisonReportSpec` | no | `OptimizerObjectiveContracts`, registry entry, provider entries | `DecisionSupportValidation.validate_{optional_,}ranking_comparison_report` (campaign) |
| validation_record.v1 | `Orbital.Assurance.ModelValidation.RecordSpec` (+ `RecordConditions`) | no | `ValidationAcceptanceRegistryContracts` (whole), record validator | `ValidationRecordContracts.validate_embedded/3` stub (candidate_refresh); `ValidationJsonSchema.record/2` (candidate_refresh schema) |
| validation_tolerance_policy.v1 | `Orbital.Assurance.ModelValidation.TolerancePolicySpec` | no | `ValidationPolicyRegistryContracts` (whole), `ValidationPolicyValidation` | `ValidationPolicyContracts.level_names/0` |
| model_acceptance_report.v1 | `Orbital.Assurance.Validation.ModelAcceptanceReportSpec` | no | `ValidationAcceptanceReportContracts` body, `ModelAcceptanceReportJsonSchema`, `ValidationAssessmentPropertyDispatch` | `safety_case_count_fields/0` stub (candidate_refresh) |
| validation_safety_case_summary.v1 | `Orbital.Assurance.Validation.SafetyCaseSummarySpec` | no | `ValidationSafetyCaseSummaryJsonSchema` | same stub |
| backend_acceptance_policy.v1 | `Orbital.Astro.Propagators.BackendAcceptancePolicySpec` | no | validator, router clauses | `ValidationSchemaProviders` |
| environment_model_capability.v1 | `Orbital.Astro.Environment.ModelCapabilitySpec` (+ `KnownLimitConditions`) | no (defers to `Environment.validate_capability/1`) | validator, registry entry | `ModelCapabilityRegistryContracts` / `ModelCapabilityContracts` keep `subsystem_model_capability` (C5d) |
| environment_provider_capability.v1 | `Orbital.Astro.Environment.ProviderCapabilitySpec` | no | same | same |
| capability_catalog.v1 | `OrbitalDynamics.Validation.CapabilityCatalogSpec` (top) | no | `CapabilityCatalogContracts`, `CapabilityCatalogValidation` | `ReferencePolicyPropertyRouter`, `CapabilityCatalogJsonSchema` clauses |
| manifest_field_reference.v1 | `OrbitalDynamics.Schema.StudyManifest.FieldReferenceSpec` (top) | yes: `ManifestFieldReferenceContracts` (row integrity, supported vocabularies) | registry entry | the bridged module |
| study_benchmark.v1 | `OrbitalDynamics.Benchmark.Study.ReportSpec` (top) | no | `StudyBenchmarkContracts`, `StudyResultValidation`, `StudyResultRegistryContracts` (whole) | `Contracts.Inference` shape rules |
| schema_validation_report.v1 | `OrbitalDynamics.Schema.ValidationReportSpec` (top) | no | `ValidationReportContracts`, `SchemaValidationPropertyDispatch` | `SchemaOperationsValidation` embedded helpers (campaign) |
| schema_validation_batch_report.v1 | `OrbitalDynamics.Schema.ValidationBatchReportSpec` (top) | no | same | same |
| schema_migration_report.v1 | `OrbitalDynamics.Validation.SchemaMigrationReportSpec` (top; `SchemaMigrationReport.model_limits/0` is now public) | no | `SchemaMigrationContracts`, `SchemaMigrationReportJsonSchema` | none |
| validation_reference_fixture_report.v1 | `OrbitalDynamics.Validation.ReferenceFixtureReportSpec` (top) | no | `ValidationReferenceContracts`, `ValidationRegistryContracts` (whole), `ValidationEvidencePropertyDispatch` | `ValidationJsonSchema` pieces used by lint/campaign |
| validation_reference_report.v1 | `OrbitalDynamics.Validation.ReferenceReportSpec` (top) | no | same | same |
| validation_check.v1 | `OrbitalDynamics.Validation.ReferenceCheckSpec` (top) | no | same | same |
| result_artifact.v1 | `Orbital.Studies.ResultArtifact.Spec` | no | `ResultArtifactContracts`, `ResultArtifactValidation` | `ResultArtifactPropertyRouter`, `ResultArtifactJsonSchema` (still referenced by candidate_refresh/campaign schema code) |
| monte_carlo_reproducibility_report.v1 | `Orbital.Studies.ResultArtifact.MonteCarloReproducibilityReportSpec` | no | `MonteCarloReproducibilityContracts`, `MonteCarloReproducibilityReportJsonSchema`, dispatch + router clauses | none |
| study_manifest_lint.v1 | `Orbital.Studies.Manifest.LintReportSpec` | no | validator in `LintContracts` (campaign_request_lint stays), registry entry | `LintReportPropertyDispatch` study branch |
| study_manifest.v1 | not converted (DEC-C5a-6) | n/a | none | `Schema.StudyManifest.*`, manifest sections |
| study_checkpoint.v1 (new) | `Orbital.Studies.CheckpointSpec` | no | n/a | n/a |

## Gate
See the final commit / report: `tools/gate orbital_artifact` (all packages).

## Targeted tests
- Moved/new in producer packages (all use `Orbital.Artifact.TestHelpers`): `orbital_optimization/test/orbital/optimization/{report_contract_equivalence,local_search_certificate_contract}_test.exs`, `orbital_assurance/.../contract_equivalence_test.exs`, `orbital_astro/.../contract_equivalence_test.exs`, `orbital_studies/.../contract_equivalence_test.exs`, `orbital_artifact/.../spec/lazy_keywords_test.exs`. Fixtures (old-validator outcomes and base artifacts) in each package's `test/fixtures/equivalence`.
- Stay in orbital_dynamics (need top-package code: `Schema`, `Validation`, `capability_catalog_artifact`): `artifact_spec/c5a_equivalence_test.exs`, `artifact_spec/capability_catalog_contract_test.exs`, and the existing contract tests (`schema/validation_policy_contracts_test`, `validation_evidence_contracts_test`, `result_artifact_contracts_test`, `execution_reproducibility_contracts_test`, `optimizer_local_search_*`), adapted where the derived shape checks changed the reported paths/messages (DEC-C5a-4, DEC-C5a-8; `must be an integer` / `must be a proper list` wording).
- Full lists and results: see the final report.

## Oracle
`tools/oracle check`: only the schema files and two validation reports listed in `oracle_expected.md` (C5a entry) differ; `study_mission_plan_checkout` errors as before. Two non-schema diffs: `validation/checked_in/capability_catalog_v1.json` (the checked-in catalogue lists the registered contracts; regenerated) and `validation/generated/ground_track_crossings.json` (errors inside the nested execution report are now reported at `$.execution_report.<field>`, the correct path; before they were reported at `$.<field>`).

## Out-of-scope edits
- `Schema.EmbeddedContractJsonSchema`, `Schema.JsonDocument` (wrapper branches removed), `schema.ex` (attrs removed), `central_catalog.ex`, `decision_support_validation.ex` (wrappers over `Catalog.validate_embedded/4`), `schema_operations_validation.ex` / `validation_artifact_validation.ex` (rewritten to the catalogue), reference-fixture count constants (+1 contract), `StudyCheckpointTest` (asserts the checkpoint contract), `Orbital.Artifact.Spec` (lazy keywords, vector fix).

## Bugs logged
None new. Pre-existing BUG-C1-1 still open.

## Decisions logged
DEC-C5a-1 .. DEC-C5a-9.

## Follow-ups / notes for downstream nodes
- C6: delete the stubs listed in DEC-C5a-9 once campaign/candidate_refresh no longer call them; `ManifestFieldReferenceContracts` and `LocalSearchCertificate.ContractChecks` are the two bridges to split; `FieldTypeHints` entries only these artifacts used (e.g. `benchmark_reference_cases`, `implementation`, `covered_regime`, `top_level_required`) can go once no unconverted artifact uses the field name.
- `study_manifest.v1`: needs the manifest-section extension to carry its own schema (F-nodes), then a spec can compose it.
- The old per-contract tests that assert exact old messages for malformed leaves (`result_artifact_contracts_test`, `optimizer_local_search_certificate_test`) document the cascade difference; do not re-add the cascade.

## Integration

Merged `decomp/integration` (through D2a, including C5b, C5d, C5e, D2e, D3b) into this branch.

- `central_catalog.ex`: union of the C5e spec list with C5a's removals; dropped the planned-activity, validation, validation-acceptance/policy and model-capability registries.
- `model_capability_{contracts,registry_contracts,validation}.ex`: deleted. C5a converted the environment capabilities and C5d converted `subsystem_model_capability`, so each artifact is now validated only by its spec.
- `schema.ex`, `schema/json_document.ex`: removed the subsystem and environment capability known-limit conditions, the validation-record registry conditions, and the now-unused `stable_id_const_json_schema`.
- `schema/json_schema_property_router.ex`: dropped the clauses for `result_artifact`, `resource_summary`, `resource_state_trace`, the capability group, `manifest_field_reference` and the C5e candidate-refresh group.
- `schemas/*.json`: regenerated with `schema.export --all` after taking the C5a side.

Checks: `tools/gate orbital_artifact` passes (69 steps). The orbital_dynamics `artifact_spec` tests (104) and the orbital_planning tests (78) pass. `tools/oracle check` differs only on schema files and `study_checkpoint_v1.json` / `ground_track_crossings.json` already declared for C5a. `study_mission_plan_checkout` errors as before. `refactor/scripts/C4/contract_closure.py` crashes on integration as well: its `layers.exs` regex no longer matches the layout D1 introduced.
