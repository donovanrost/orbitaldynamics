# BF5c campaign_evidence cycles and test fallout
Status: DONE
## What changed
- BUG-G2-1: `namespace_cycles: false` removed from `orbital_campaign_evidence`. Six cycles broken with 76 renames (`refactor/scripts/BF5c/campaign_evidence*.exs`, `apply_rename.sh`):
  - shared helpers -> `Orbital.CampaignEvidence.Common.*` (`OperationalFeedback` rows, `SourceObjectives`, `SourceReport` helpers + `Counts`, `StationAvailability`, `StationCapacity`, `ResultArtifactTrustBoundary`, `TokenEncoding`); the feedback source readers that call families are `CandidateRefresh.FeedbackSources.*`;
  - dispatch side moved beside the families: `Families.SourceReportSummary`, `Families.OperationalReadiness.SourceReports`, `Families.SourceEntries`, `Families.TimelinePreservation.Input`;
  - single-file cycles merged: `DegradedSpacecraftBranches`, `ContactIntentRows`, `ObjectivePressure`, `TimelineDiffContact`, `TimelineDiffObservation`.
  - `layers.exs`: `common` < `producers` < `contracts`. BUG-D1-1 has nothing left.
- `CandidateRefresh.ValueEncoding` replaced by `Orbital.Artifact.Encoding`; `normalized_token` and `encode_value_preserving_lists` remain as `Common.TokenEncoding` (DEC-BF5c-1). Scripts `replace_value_encoding.py`, `drop_unused_value_encoding_alias.py`.
- BUG-M4-1 / BUG-BF5b-1: lighting totality test resolves sources via `module_info(:compile)[:source]`.
- BUG-M4-2: StudyTest already green.
- BUG-M4-3: Level5WorkflowTest literal updated. The `builder` string is a hand-written descriptor in `docs/feature_set/level5_workflow.md` naming a test-support function, not generated artifact content, so no identifier conversion.
- BUG-M4-4: `slow` excluded by default in orbital_dynamics `test_helper.exs`, README documents `mix test --include slow`. Profile: 35 MB strategy artifact, ~1.6 s per validation x ~800 mutations; linear, no quadratic found.
- `orbital_evidence/priv/reference_fixtures/*.json` evidence prose updated to current module names (`fixture_prose.py`); not hashed content.
## Gate
`tools/gate orbital_artifact` (after deleting stale builds): `tools/gate orbital_artifact`: GATE PASS, 113 steps in 372 s (after deleting stale builds).
## Targeted tests
orbital_campaign_evidence 160 passed; orbital_campaign 762 passed; orbital_studies 34 passed; orbital_evidence 43 passed; dynamics Level5WorkflowTest 3 passed; CampaignEquivalenceTest 34 passed, 2 excluded (slow).
## Oracle
`tools/oracle check`: identical to integration (399 files), 32 jobs, 0 errored. No oracle_expected.md entry.
## Out-of-scope edits
Call-site rewrites by the rename tool in orbital_campaign and orbital_replanning.
## Bugs logged
None new. Fixed: BUG-G2-1, BUG-D1-1, BUG-M4-1..4, BUG-BF5b-1.
## Decisions logged
DEC-BF5c-1, DEC-BF5c-2.
## Follow-ups / notes for downstream nodes
- Four helper files stay at the top of `campaign_evidence` but are listed in the `common` layer (`availability_reasons`, `collection_latency_objective_type`, `review_services`, `target_observation_objective_type`); move them under `Common` when convenient.
- `OrbitalDynamics` appears in README prose of `orbital_evidence/priv/validation/external_truth/...` (left as is).
