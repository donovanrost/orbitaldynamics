# G1: campaign split design

Design only. No code moved. Supersedes `campaign_move_map_draft.exs` and `campaign_back_edges.txt` (D4), which predate F8 and R2.

Inputs and outputs:

| file | what |
|---|---|
| `refactor/analysis/campaign_move_map.exs` | the move map: every lib file (1,355) and test file (984) to a target, per-module old to new names, the 9 remaining cuts |
| `refactor/analysis/G1_split_check_{recommended,inverted,planned}.txt` | `campaign_split_check` output (all upward edges, file:line) for the three orders |
| `refactor/analysis/G1_split_tables.txt` | files that sit below their semantic home, contract placement, sizes, inter-target edge counts |
| `refactor/analysis/G1_split_stats.txt` | lines and files per target (lib and tests), `Orbital.*` namespaces used per target |
| `refactor/scripts/G1/` | `graph_dump.exs` (file reference graph), `split_model.py` (assignment), `campaign_split_check` (D4's checker, see below), `report_data.py`, `stats.py` |

Regenerate: `G1_CACHE=<dir> python3 -I refactor/scripts/G1/split_model.py --write` (add `--order planned|inverted|recommended`, `--map-out PATH`), then `cd packages/orbital_dynamics && ../../refactor/scripts/G1/campaign_split_check --map ../../refactor/analysis/campaign_move_map.exs --all`.

## Result in one paragraph

Inverting the order (evidence below campaign) works, and a better order exists: **evidence <- review <- campaign <- replanning, with cadence on review and dynamics on top.** The non-contract code of review (`OperatorReview`, `OperationalReadiness`, `HandoffManifest`, `TimelineFeedbackReport`) references only evidence and itself: it reads plan artifacts as data and never calls the planners. The planners call it (they attach `operator_review_package`, `scheduler_handoff_manifest`, the readiness and quality-gate reports to their artifacts). So review belongs below campaign, and the planner -> review calls stop being back-edges. After moving 83 helper files down, what is left is **9 file pairs (21 line edges) in 3 untangling groups**, against 31 pairs / 116 line edges for the D4 order and 17 / 38 for the plain inversion. None of the 3 groups needs more than a small, local change.

## 1. Orders compared

Semantic homes first (every file placed where its name and role say it belongs), then the model moves a *callee* down to its lowest caller when that costs at most 70 files and the callee is not an anchor (review/cadence/dynamics code, the orchestration entry points, the `CandidateRefresh` facade). Everything left is a cut. Contract files (leaf validators) are raised to the highest target they call instead of being cut.

| order | upward file pairs at semantic homes, no moves | files moved down (threshold 70) | cuts left | line edges (checker) | target-level cycle |
|---|---|---|---|---|---|
| planned (D4): campaign, evidence, replanning, review, cadence | 124 (57 callees) | 80 | **31** (19 callees) | 116 | yes |
| inverted: evidence, campaign, replanning, review, cadence | 284 (76 callees) | 83 | **17** (9 callees) | 38 | yes |
| **recommended**: evidence, review, cadence, campaign, replanning | 276 (74 callees) | 83 | **9** (7 callees) | 21 | yes (the 9 cuts) |

Reading the table:

- "No moves" is the D4 view. The inverted orders look worse there (284 vs 124) because the evidence-side pressure-branch and source-report code calls about 70 V1 objective helpers (`CollectionLatencyGaps`, `ObjectiveSatisfactionTargets`, `DownlinkObjectiveRequirements`, `ValueEncoding`, ...). Those are leaf helpers; the model sinks them into evidence (67 files) at no cost. In the planned order the same trick has to sink the *registry* (`Families.Provenance` alone has a 373-file closure, `Families.Collect` 271), so the model needs 280 moved files to bring the planned order down to 14 cuts, and that empties evidence (249 files left). Those 14 are the inverted order's 17 minus the 3 `CandidateRefresh` facade calls (U2).
- The recommended order is the inverted order minus 8 file pairs (17 line edges): the attach step (`build_artifact.ex` 3, `repair_artifact.ex` 2, `strategy_orchestration.ex` 2, `repair_orchestration.ex` -> `TimelineFeedbackReport` 1), which are plain downward calls once review is below the planners.
- The G1 copy of the checker (`refactor/scripts/G1/campaign_split_check`) resolves `alias __MODULE__.Foo`. D4's copy did not and silently dropped 112 file edges (for example every `OperationalFeedback` -> `OperationalFeedback.*Rows` edge, which hid that `RealizedActivityRows` calls `TimelineFeedbackReport`). D4's 612 is not comparable with these numbers.
- All three runs report a target-level cycle only because the remaining cuts are still in the graph. After the three untangling groups the recommended order has no upward edge.

### Why review sits below campaign

Edges between targets, non-contract files only, recommended order (`G1_split_tables.txt`): review -> evidence 45; campaign -> evidence 501, campaign -> review 7; replanning -> campaign 106, evidence 680, review 10; cadence -> review 2. There is **no** edge from review to campaign or replanning. Contracts add review -> campaign/replanning edges only for validators that embed plan artifacts; they are placed by raising (section 2). Consequences:

- The carve order changes: evidence first, then review and cadence, then campaign and replanning (section 6).
- `packages.exs` rows change (section 7). `orbital_review` stops depending on `orbital_replanning`.

## 2. Assignment (details are in the move map)

| target | what lands there |
|---|---|
| `orbital_campaign_evidence` | `campaign_evidence/` except the per-family review/handoff row specs; the `CampaignPlanner.*` pressure-branch, source-report, feedback, timeline-diff and replay-risk code (246 files); `CandidateRefresh.OperationalFeedback`, `SourceReportSummary`, `AcceptedStateEvidence` and the helpers they share (`ValueEncoding`, `ModelLimits`, `SourceObjectives.*`, `StationAvailability`, `StationCapacity`, `TimelinePreservationInput`, ...); the two objective-type modules |
| `orbital_review` | `OperatorReview` (48 files, `ManeuverReview` is one of them), `OperationalReadiness` incl. `HandoffGate` (28), `HandoffManifest` (42), `TimelineFeedbackReport` (1), and 53 family row-spec files: `Families.<Family>.{ReviewRows,HandoffRows,...}` plus `Families.{ReviewRows,HandoffRows,PolicyFields}`. Nothing in evidence calls those; only `OperatorReview`, `HandoffManifest` and two contracts do. |
| `orbital_cadence` | `Cadence`, `Cadence.{Adapter,ConsumerConformance,ConsumerConformance.Lifecycle,OuterAdmission}` (5 files). Its only dependency is `HandoffManifest.SourceIdentifierPolicy`. Nothing in `HandoffManifest` names Cadence (no edge review -> cadence), so `provider: "cadence"` as data holds. |
| `orbital_campaign` | V1 `CampaignPlanner` (`BuildOrchestration`, `BuildArtifact`, `HardFeasibility`, `LocalSearchSelection`, the facade's V1 half), the `CandidateRefresh` builders and facade (55 files), `Constraint(s)`, `AccessEventResultAdmission`, candidate rejection, `CandidateRefresh.ManifestSection` |
| `orbital_replanning` | V2 repair and V3 strategy code: `Repair*`, `Strategy*`, `Branch*` core (53 files) |
| stays `orbital_dynamics` | `OrbitalDynamics` facade, `Schema` and `Schema.*`, `Validation`, `SpecCatalog`, `CapabilityCatalogSpec`, `StudyResultArtifact.DynamicsExtension`, the 13 mix tasks, and 8 aggregating contract validators. `Benchmark.*`, `OperationalScale` and the four benchmark mix tasks are `dynamics` in the map and go to `orbital_bench` in G4a (a dev-only package, not part of the chain; the few edges from `SpecCatalog`, the facade and mix tasks to them are G4a's concern). |

Contracts (`OrbitalDynamics.Contracts.*`, 418 files, 79K lines) follow the artifact they validate (name rules in `split_model.py:contract_pref`), then rise to the highest package they call: campaign 165, replanning 187, review 53, evidence 5, dynamics 8. 28 files rose above their owner (list in `G1_split_tables.txt`): 21 review validators (`operational_*_spec`, `operator_review_package_spec`, `scheduler_handoff_*`, `timeline_feedback_report_*`) call campaign or replanning contracts and land in those packages (12 and 9); 5 aggregators rise to dynamics (`campaign_artifact_validation` and the four top-level campaign plan/repair/strategy/refresh specs); 2 evidence validators rise to campaign. If one place is preferred, the alternative is to leave all 418 in `orbital_dynamics` until the contract specs finish moving: they are leaves, only the catalogue and other contracts call them.

Naming (`newname()` in `split_model.py`; the map lists every module): strip `OrbitalDynamics.`, prefix `Orbital.<Pkg>.`; `CampaignEvidence.X` -> `Orbital.CampaignEvidence.X`; `CampaignPlanner.X` -> `Orbital.Campaign.Planner.X` in campaign and `Orbital.<Pkg>.X` elsewhere (repair and strategy modules become `Orbital.Replanning.RepairOrchestration` etc.); `Cadence.X` -> `Orbital.Cadence.X`; `Contracts.X` -> `Orbital.<Pkg>.Contracts.X`. No new-name collisions (`report_data.py` checks).

### Files that sit below their semantic home (moved down because lower code calls them)

83 non-contract files; `G1_split_tables.txt` lists every one.

- 67 V1 "campaign" helpers into evidence: objective identifiers and targets (`Objective*`, `TargetObjective*`), `CollectionLatency*`, `DownlinkActivity*`, success-value modules (`CommandSuccessValue`, `ObservationSuccessValue`, ...), `ScalarValues`, `Types`, `ModelLimits`, `MissionStateNormalization`, `CandidateRefresh.{ValueEncoding,ModelLimits,SourceObjectives.*,StationAvailability,StationCapacity,SourceWindowLineage,ResultArtifactTrustBoundary,CandidateDiffReport,TimelinePreservationInput}`, the two objective-type modules.
- 12 branch helpers shared by V2/V3 and the evidence-side branch code into evidence: `BranchEventApplication`, `BranchEventNormalizer`, `BranchRefreshGroundNetwork`, `BranchRefreshSourceInputs`, `BranchRefreshTargets`, `RepairActivityIdentity`, `RepairRealizedState`, `StrategyBranchEventAliases`, `StrategyBranchNormalization`, `StrategyCandidateSource`, `StrategyPolicyNormalization`, `StrategyPriorPlanCandidates`.
- 4 into campaign: `BranchApprovalRequirements`, `RepairAccumulator`, `RepairCandidateDiff`, `StrategyMetrics`.

Evidence therefore becomes the base of the whole campaign layer: 586 files, 94K lines against PLAN's 30-45K. See risks.

## 3. Untanglings still required (the 9 cuts)

All are in `G1_split_check_recommended.txt` with file:line. Three groups.

### U1. Split the `CampaignPlanner` facade (campaign -> replanning; 1 file, 9 line edges; plus one cycle)

- `campaign_planner.ex:20,129,130,135,171,172` call `RepairOrchestration`, `RepairRequestNormalization`, `StrategyOrchestration`, `StrategyRequestNormalization`.
- `campaign_planner/strategy_orchestration.ex:43` calls `CampaignPlanner.repair/1` back (`&CampaignPlanner.repair/1`), so the facade and `StrategyOrchestration` are one file-level cycle across two targets.
- Fix: move `repair/1,2`, `repair!/1`, `repair_from_file!/2`, `strategy/1`, `strategy!/1`, `strategy_from_file!/2` (lines 120-180) to a new `OrbitalDynamics.CampaignPlanner.Replanning` (becomes `Orbital.Replanning`). The V1 half (`build/2`, `build_with_local_search/2`, the four `*_model_limits`) stays as `Orbital.Campaign.Planner`. `StrategyOrchestration` calls `Replanning.repair/1`. The 4 callers in `orbital_dynamics.ex:556-577` and about 29 call sites in tests (24 under `test/orbital_dynamics/campaign_planner`, 3 in `schema`, 2 in `support`) move to `Replanning`. G4a then deletes the top-level facade functions as planned.

### U2. Call the delegate, not the `CandidateRefresh` facade (evidence -> campaign; 3 files, 8 line edges)

Three files that moved down into evidence call `CandidateRefresh` facade functions (the facade stays in campaign) that only delegate to evidence-side modules:

| file:line | call | call instead |
|---|---|---|
| `campaign_planner/candidate_refresh_normalization.ex:6,59` | `CandidateRefresh.model_limits/0` | `CandidateRefresh.ModelLimits.strings/0` (`candidate_refresh.ex:535`) |
| `campaign_planner/repair_refresh_pressure.ex:4,12` | `CandidateRefresh.candidate_diff_replay_summary/1` | `Provenance.replay(:candidate_diff, ...)` (`candidate_refresh.ex:63`) |
| `campaign_planner/strategy_candidate_source.ex:6,53,104,159` | `CandidateRefresh.source_report_summary/1` | `CandidateRefresh.SourceReportSummary.build/1` (`candidate_refresh.ex:52`) |

No behaviour change.

### U3. Evidence needs two review services (evidence -> review; 2 files, 4 line edges)

- `campaign_evidence/families/operational_readiness/collect.ex:10,78`: rebuilds an `OperationalReadiness.report/1` from preserved review rows when no embedded report exists.
- `candidate_refresh/operational_feedback/realized_activity_rows.ex:7,54`: `TimelineFeedbackReport.reconcile/2` (reconciliation plus the review package and handoff manifest built from it) for the realized-activity report.
- Fix: a behaviour `Orbital.CampaignEvidence.ReviewServices` (callbacks `operational_readiness_report/1`, `timeline_feedback_report/3`) with the implementation registered by `orbital_review` through an application-env key that evidence scans in every loaded application. That is the registration pattern already used by `:artifact_catalogs` (`Orbital.Artifact.Catalog`) and `study_manifest_sections`. Output is unchanged when review is loaded. Alternative: move the two builders up into review; the family `Collect` declaration then cannot be listed statically in `Families.Collect`'s `@families`, which is the same registry problem. Prefer the behaviour.

### Not edges, but the carve must do them

- Registrations: `mix.exs` `study_manifest_sections: [CandidateRefresh.ManifestSection]` moves to `orbital_campaign` (the module and its directory are campaign). `OrbitalDynamics.Contracts.CentralCatalog` lists contract modules; each package gets an `ArtifactCatalog` (as F7 did) and `CentralCatalog` drops what moved. `StudyResultArtifact.DynamicsExtension` stays.
- Files whose path does not match their module follow the rename tool (family review rows sit under `campaign_evidence/families/<family>/` but become `Orbital.Review.Families.<Family>.ReviewRows`).
- `campaign_planner/types.ex` defines 13 structs for V1, V2 and V3 in one file and lands in evidence. Splitting it by owner (`ReplanRequest`, `ReplanResult`, `PlanBranch`, `StrategyRecommendation`, `StrategicScoringPolicy`, `RepairPolicy`, `WhatIfScenario`, `MissionState` are V2/V3) is optional; evidence code uses most of them.

## 4. Other findings

- `CandidateRefresh.ValueEncoding` (33 functions, 207 references) is a private copy of `Orbital.Artifact.Encoding` and violates AGENT_GUIDE ("no private copies"). It is not a drop-in: `numeric_value/1` returns floats where `Encoding.numeric_value/1` returns the number as is. It moves to evidence as it is. Replacing it is a follow-up with an oracle run (it would remove 150 file edges).
- `campaign_evidence/families/<family>/collect.ex` carry `review:` data (row types, actions, `rows_key`). That stays data in evidence; only the row specs (`review_rows.ex`, `handoff_rows.ex`) move to review.
- `HandoffManifest.Capability` still lists the supported source contracts; the Cadence list is in `Cadence.capability/0` (F8). Nothing to change.

## 5. Tests

`tests` in the map gives each of the 984 files `{target, target_if_facade_retargeted}`. A test's target is the highest target among the lib modules it references, directly or through `test/support`.

| | files |
|---|---|
| hard target campaign / evidence / replanning / review | 56 / 70 / 5 / 3 |
| hard target dynamics (calls the `OrbitalDynamics` facade, `Schema` or `Validation`) | 806 |
| references no lib module of this package (`lower`) | 44 |

If the facade calls were retargeted (G4b): campaign 473, review 142, evidence 70, replanning 14, cadence 1, dynamics-only 13, lower 271. So G2/G3 can move 134 tests with their packages (`test_renames` in the map gives their new module names); the rest wait for G4b. Of the 142 review tests, 139 are blocked on the facade only.

## 6. Proposed DAG changes (orchestrator's call; DAG.md not edited)

Review is below campaign, so review must exist before campaign and replanning can be carved:

```
G2   Carve campaign_evidence        L  deps: G1   (U2, the U3 behaviour, the 83 moved files, evidence contracts)
G3   Carve review and cadence       M  deps: G2   (as written, plus review contracts and the 53 family row specs; implements the U3 behaviour)
G3b  Carve campaign and replanning  L  deps: G3   (U1, campaign and replanning contracts, ManifestSection)
G4a  deps: G3b
```

If a single G2 is preferred, run its three carves in the order evidence, review/cadence, campaign/replanning inside the node. The alternative that keeps the D4 DAG unchanged is the plain inversion (evidence <- campaign <- replanning <- review <- cadence): 17 cuts instead of 9. The 8 extra pairs are the attach step (`build_artifact.ex:7-9,81-97`, `repair_artifact.ex:16,17,481,488`, `strategy_orchestration.ex:20,120,127`, `repair_orchestration.ex:27,297`) and would need a second registered behaviour (`attach_review_sections/2`). It works but is more machinery for the same result.

## 7. Package dependency rows

For `packages.exs` (not edited here). Each row was checked against the namespaces the files use: every `Orbital.*` root referenced by the target's lib code is inside the transitive closure.

```diff
-  {:orbital_campaign,
-   deps: [
-     :orbital_contacts,
-     :orbital_lineage,
-     :orbital_optimization,
-     :orbital_studies,
-     :orbital_timeline
-   ]},
-  {:orbital_campaign_evidence, deps: [:orbital_campaign]},
+  {:orbital_campaign,
+   deps: [
+     :orbital_campaign_evidence,
+     :orbital_optimization,
+     :orbital_review,
+     :orbital_studies
+   ]},
+  {:orbital_campaign_evidence,
+   deps: [:orbital_contacts, :orbital_lineage, :orbital_orbit_data, :orbital_timeline]},
-  {:orbital_replanning, deps: [:orbital_campaign_evidence]},
-  {:orbital_review, deps: [:orbital_replanning]},
+  {:orbital_replanning, deps: [:orbital_campaign]},
+  {:orbital_review, deps: [:orbital_campaign_evidence, :orbital_optimization]},
   {:orbital_cadence, deps: [:orbital_review]},
```

`orbital_cadence` is unchanged. Direct `Orbital.*` use per target (lib): evidence: lineage, artifact, orbit_data, timeline, contacts, assurance, activity, governance, resources; review: artifact, timeline, lineage, contacts, resources, activity, governance, optimization; campaign: artifact, activity, events, studies, resources, timeline, astro, contacts, foundation, optimization, governance, orbit_data, link, assurance; replanning: artifact, contacts, studies, resources, activity, governance, timeline, optimization. The hard-assigned campaign tests also use `orbital_evidence`, `orbital_foundation` and `orbital_studies` (dev/test deps to add in `mix.exs`).

PLAN.md edits are applied (target-package table, allowed-dependencies table, a decision line); see `git diff refactor/PLAN.md`.

## 8. Sizes

Lib code today (`OrbitalDynamics.*`), recommended order; tests are the hard-assigned ones:

| target | lib files | lib lines | of which contracts | tests (files / lines) |
|---|---|---|---|---|
| orbital_campaign_evidence | 586 | 93.6K | 5 files, 0.35K | 70 / 2.5K |
| orbital_review | 225 | 45.8K | 53 files, 15.7K | 3 / 0.2K |
| orbital_cadence | 5 | 1.9K | 0 | 0 |
| orbital_campaign | 253 | 45.9K | 165 files, 24.0K | 56 / 18.8K |
| orbital_replanning | 240 | 46.9K | 187 files, 37.3K | 5 / 0.3K |
| orbital_dynamics (stays) | 46 | 12.7K | 8 files, 2.2K | 806 / 442K (until G4b) |
| total | 1,355 | 246.7K | | |

Code without contracts: evidence 93.3K, review 30.1K, cadence 1.9K, campaign 21.8K, replanning 9.6K, dynamics 10.5K (includes benchmark 2.0K and the mix tasks 2.7K that G4a moves).

## 9. Risks

1. **Evidence is about 2x PLAN's estimate** (94K code lines vs 30-45K) and campaign is thin (22K code). The cause is real: the evidence-side pressure/source-report/feedback code (41K lines) calls V1 objective helpers, and the family declarations are 35K. If a 94K package is unwelcome, the next seam is the `CampaignPlanner.*` pressure branches (65 files) plus their helpers, which V2/V3 and the evidence families call; it would be its own package between evidence and campaign. Not recommended before G2 shows what the code looks like.
2. **Contracts are in flux** (a contracts node runs concurrently). The 418-file placement uses name rules and may shift; re-run `split_model.py --write` after it merges. The code placement does not depend on it.
3. **Static analysis limits.** The graph resolves aliases, `__MODULE__`, `alias A.{B, C}`, `use`/`import`/`require` and fully qualified names. It does not see runtime module lookup (`Module.concat`, `apply/3` with computed modules, module names in config). The `:artifact_catalogs` and `study_manifest_sections` registrations are the known cases (section 3). The per-package gate (`mix compile --force --warnings-as-errors`) is the backstop.
4. **The sink threshold (70) is a heuristic.** Between 25 and 400 the recommended result barely changes (78-83 moved, 9-11 cuts), so it is not fragile.
5. **Test assignment** follows references; 806 facade-bound tests move only at G4b.
6. **`layers.exs` `namespace_cycles: false`** (BUG-D1-1) can only go once review, campaign and evidence are separate packages; G3b removes it.
