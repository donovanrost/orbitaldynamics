# D2e One operational-feedback normalization
Status: PARTIAL
## What changed
- New `OrbitalDynamics.CampaignEvidence.Feedback.{Normalization, Validation}` (`campaign_evidence/feedback/`, 716 lines). `Normalization` declares the 17 feedback sections as `{section, kind}` data, the margin/availability alias tables and the availability tokens (once); `Validation` reports the entries `normalize/1` drops (feedback sections and realized-activity rows: identity, unit-interval and weight fields declared as path lists). Uses `Orbital.Artifact.Encoding` only.
- Deleted: CP `OperationalFeedbackNormalization` (594), CP `RealizedFeedbackInputValidation` (286), CR `OperationalFeedback.Normalization` (736), the section validators of CP `OperationalFeedbackInputValidation` and the realized-row validators and path lists of CR `RealizedActivityRows` (451 -> 193), dead facade functions of CR `OperationalFeedback`.
- Removed from the planner: the `normalize_operational_feedback` callback (10 files), eight `*normalization_callbacks` keyword lists, eight copies of the availability token lists, private `encode_value`/`stringify_keys`/`numeric_or_nil` copies in `RealizedResourceFeedback`.
- Lines (`packages/`, git numstat): +889 / -2637, net -1748 (new modules included). Scripts: `refactor/scripts/D2e/*.py`.
## Gate
`tools/gate orbital_artifact`: PASS (69 steps).
## Targeted tests
- Feedback-named files (69): 373 pass.
- All 275 `packages/orbital_dynamics` test files mentioning operational_feedback / realized_ / *_feedback: 3141 of 3142 pass. The failure is `golden_artifact_test.exs:277` (checked-in campaign plan vs study run): every diff is access-window event timing (`shared_scalar_bisection`, window end 344.28 vs 345.42 s and its consumers); no feedback field differs. It is independent of this node (stale checked-in plan on the integration tip, not touched here).
- Before count: a full baseline run was not completed (machine saturated by parallel nodes; killed after 2460 tests, no failure seen). No test file was added, removed or edited, so the set is the same 3142 tests.
## Oracle
`tools/oracle check`: identical to integration (395 files); `study_mission_plan_checkout` errors as before.
## Out-of-scope edits
None beyond call sites of the feedback modules (aliases in ~30 planner files).
## Bugs logged
None. (Observed, not logged: golden_artifact_test.exs:277 above; belongs to whichever node last changed event timing.)
## Decisions logged
DEC-D2e-1, DEC-D2e-2.
## Follow-ups / notes for downstream nodes
- NOT done (hence PARTIAL): the remaining `*feedback*` / `realized_*` planner modules (trust boundaries 565, provenance 492, sources 469, aggregation 261, branches, events) and CR provenance/source rows/trust boundaries (~3K) still carry their own parallel code and callbacks lists; they now call the shared normalization. Next candidates: `RealizedFeedbackTrustBoundaries` vs CR `SourceTrustBoundaries`, `OperationalFeedbackProvenance` vs CR `Provenance`/`SourceProvenance`, CR `OperationalFeedback` facade (dozens of delegations).
- `CampaignPlanner.FeedbackNumericValues` (unit-interval/nonnegative status with callbacks) duplicates `Validation.unit_interval_status/1`; its users include timeline_diff files (D3b scope), so left.
- Validation wording differs per profile (DEC-D2e-2); choose one wording in a declared change.
- Normalized numbers are floats on both sides now (planner kept integers); no oracle or test difference.
