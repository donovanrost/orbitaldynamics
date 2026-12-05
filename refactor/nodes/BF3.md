# BF-3 Bug-fix batch after milestone M2 (non-spec-engine items)
Status: DONE
## What changed
- BUG-M2-1: `capability_catalog_v1.json` regenerated (13 -> 9 public facades; C7 removed four deliberately).
- BUG-PRE-2 / A1-1 / E5-1: `leo_constellation_campaign.json` regenerated through the golden test's path. Diff reviewed: run metadata plus event timing from the shared event search only. Re-pinned: lint artifact (sha256), repair V2, strategy V3, `score_term_report_v1.json`, evidence fixtures (`campaign_artifacts` body bytes, `objective_scoring_artifacts` totals), `validation_reference_fixtures.json`.
- BUG-M2-2 / M1-8: `@tag timeout: 180_000` on the six strategy tests. Profile: `Schema.validate_artifact` on `campaign_strategy.v3` is 9.6 s cold, 2.2 s warm (38 MB term).
- BUG-INT-7: `JsonTerms.fingerprint_normalized/1` excludes `executable_beam_digests`; drift is still caught by `verify_executable_modules/1`. Runner test updated to assert a stable fingerprint with changed digests. Fixture pins `candidate_refresh_execution.v1` updated.
## More pins found by the targeted runs
`golden_artifact_test` pins (scores -8.384175, strategy id, throughput), `docs/feature_set/level5_workflow.md` (mission/raw/expected scores that feed the request, and the evidence registry and other derived ids), `repair_candidate_refresh_source_reports_test` (`timeline_score` rows), evidence fixtures `objective_scoring_artifacts.json` (totals). Standalone copies `objective_tradeoff_report_v1.json`, `strategy_recommendation_v1.json`, `branch_comparison_report_v1.json` still carry the old 1417.27 scores (their consumers are self-consistent); regenerating them is a follow-up.
## Gate / oracle / tests
`tools/gate orbital_artifact`: PASS (73 steps). `tools/oracle check`: only the three declared files differ (lint, repair V2, strategy V3). Targeted dynamics tests (golden, capabilities, validation, candidate_refresh, campaign equivalence, level5 workflow, six timeout tests): all pass except BUG-C7-1's LocalSearchOptimizationCertificateFixtureTest (out of scope).
## Declared
oracle_expected.md "BF-3". Evidence per bug in BUGS.md.
## Out of scope / follow-ups
BUG-C7-1, BUG-INT-6 (C6u); `orbital_studies` frozen equivalence corpus keeps the old campaign artifact on purpose. Spec-engine speed (`validate_artifact` folds) left to C6u.
