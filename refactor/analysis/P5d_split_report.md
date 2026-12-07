# P5d: orbital_campaign_evidence split analysis

Read-only analysis. No code moved. Method follows G1 (file-level reference graph from `refactor/scripts/G1/graph_dump.exs`, assignment by script, checker, move map). State analysed: `decomp/integration` 5281fab2a (after BF5c).

| file | what |
|---|---|
| `refactor/analysis/P5d_module_map.exs` | `Old.Module => {:package, New.Module}` for all 598 modules |
| `refactor/analysis/P5d_check.txt` | output of the validation (cycles, collisions, upward edges, namespace roots vs dependency closure) |
| `refactor/analysis/P5d_stats.txt`, `P5d_file_assignment.json` | files / lines / modules per target; file -> package |
| `refactor/analysis/P5d_inventory.txt` | lines per namespace directory, split by target |
| `refactor/analysis/P5d_external_callers.txt`, `P5d_external_edges.tsv` | every reference from another package into an evidence file (module, file:line), lib and test |
| `refactor/analysis/P5d_lift_replanning.txt` | the 249 replanning-only files |
| `refactor/analysis/P5d_dup_estimate.txt` | duplication estimate |
| `refactor/scripts/P5d/` | `build_map.py`, `check_map.py`, `lift_analysis.py`, `dup_estimate.py`, `README.txt` (regeneration) |

## Recommendation

**Do not cut orbital_campaign_evidence into sub-packages by namespace. Move the code to the package that is its only consumer instead.** The 94K lines are three bodies of code with three different consumers, and G2 put all of them below campaign only because that was the cheapest way to leave no upward edge at the time:

| body | files | lines | who reaches it (calls, propagated down the file graph) |
|---|---|---|---|
| shared core (families grid, `Common`, `Feedback`, accepted-state evidence, `Families.Provenance`/`Collect`) | 273 | 45.8K | campaign and replanning |
| **replanning-only** (repair/strategy source reports, pressure branches and events, timeline-diff feedback events, realized-feedback code, `PlanBranch`, ...) | **249** | **41.5K** | replanning only |
| campaign-only (`CandidateDiffReport`, `FeedbackSources.*`, source-window lineage, four contract validators, four `SourceReportSummary` dispatch modules) | 24 | 3.0K | campaign only |
| review kernel (36 per-family `RiskContext` declarations, `Families.RiskContext`, `SourceIdentity`, `SummaryLineage`, `AvailabilityReasons`, `TimelinePreservation.Rows`, `ReviewServices`) | 40 | 2.3K | review (and replanning) |
| review-only (`Families.ContactAllocation.SummaryReviewRows`) | 1 | 1.0K | review only |

(Reach is transitive: a helper called only by replanning-only files is replanning-only. 0 files are unreached.) The 68 of the 70 evidence tests are `repair_*_source_test.exs`; they exercise exactly the replanning-only body.

Proposed end state (no new package, no new dependency edge):

| package | contents | lib files | lib lines | modules | deps (unchanged) | consumers |
|---|---|---|---|---|---|---|
| `orbital_campaign_evidence` | shared core + review kernel | 313 | 48.1K | 324 | contacts, lineage, orbit_data, timeline | review, campaign, replanning |
| `orbital_review` | + `Families.ContactAllocation.SummaryReviewRows` | +1 | +1.0K | +1 | evidence, optimization | campaign, cadence, dynamics |
| `orbital_campaign` | + `Orbital.Campaign.Evidence.*` (24 files) | +24 | +3.0K | +24 | evidence, optimization, review, studies | replanning, dynamics |
| `orbital_replanning` | + `Orbital.Replanning.Evidence.*` (249 files) as a new bottom layer | +249 | +41.5K | +249 | campaign | dynamics |

Evidence drops from 93.6K to 48.1K (PLAN estimated 30-45K); the shared core has two consumers, so it has a reason to be its own package. Replanning grows from about 9.6K to about 51K code lines (plus its 37K of contracts); see "Alternatives" for why that is acceptable and what the fallback is.

Moved tests: 68 evidence tests to replanning, 2 campaign tests (`campaign/planner/repair_candidate_refresh_model_limits_source_test.exs`, `strategy_source_report_registry_test.exs`, they call replanning-only modules) to replanning; `risk_stage_test.exs` stays. dynamics tests (4 reference lines into moved modules) retarget by rename.

## 1. Inventory

Lib: 587 files, 93,607 lines, 598 modules. Already package-aligned (`Orbital.CampaignEvidence.*`, BF5c applied the renames). Full table in `P5d_inventory.txt`.

| namespace dir | files | lines | note |
|---|---|---|---|
| flat files `campaign_evidence/*.ex` plus their helper dirs (`*_source_reports`, `degraded_spacecraft_branches`, `timeline_*`, ...) | 203 + 38 | 32.8K + 8.2K = 41.0K | pressure branches, feedback events, repair/strategy support; 36.9K of the 41.0K is replanning-only |
| `families/` | 262 | 35.4K | 64 families, stages `provenance` 41 files / 6.7K, `report` 24 / 6.6K, `summary` 37 / 5.0K, `collect` 46 / 3.2K, `risk_context` 34 / 1.7K, `risk` 27 / 1.7K, `branches` 7 / 2.2K |
| `candidate_refresh/` | 27 | 9.2K | `accepted_state_evidence` 6.1K (shared), `feedback_sources` 1.4K and `candidate_diff_report` 0.9K (campaign-only) |
| `common/` + `feedback/` | 45 | 7.7K | shared |
| `contracts/` | 5 | 0.35K | 4 campaign-only |

Largest single areas: `families/contact_allocation` 6.7K (26 files), `accepted_state_evidence` 6.1K, `common/operational_feedback` 3.2K, `common/source_objectives` 2.3K, `event_risk_indicator.ex` 1.0K.

## 2. Dependency structure

- File graph: 587 files, 1,508 unique file-to-file edges (6,383 reference lines). There are file-level strongly connected components (12 of 2-45 files, the largest 45 files); none is cut by the proposed assignment (0 upward edges), so each moves as a unit. BF5c removed the namespace-level cycles. The package compiles standalone.
- External callers (`P5d_external_callers.txt`): 155 distinct evidence modules are referenced from other packages' lib code: campaign 75, replanning 88, review 7 (review reaches 41 files transitively). Campaign lib makes 556 references, replanning lib 802, review lib 62; dynamics lib none, dynamics tests 23.
- Heaviest shared entry points: `ScalarValues` (116), `ActivityIdentity` (98), `ActivityTiming` (60), `Families.RiskKinds` (49), `RowFields` (47), `DownlinkActivityNormalization` (40), `Families.Provenance` (39), `DownlinkObjectiveRequirements` (36). All are shared core.
- Replanning-only entry points: `RepairSourceReports` (104), `PlanBranch` (34), `StrategyPolicyNormalization` (19), `Feedback.Normalization` (16), `ResourceProjectionRisk` (15), `RepairActivityIdentity`, `RepairRealizedState`, the `Repair*Pressure` modules.
- Why G1/G2 put it all below: at G1 the pressure/source-report code was a plain "evidence-side" bucket and the semantic home of V2/V3 helpers was unclear. The consumer graph shows that the evidence-side pressure code is only called by `RepairSourceReports`/`StrategyCandidateSource`-style replanning entry points, not by the families or by campaign. The seam is therefore at "who calls it", not at "which family".

## 3. Candidate splits and why they were rejected

1. **Per-family sub-packages** (DEC-ORCH-2 suggested it). The families are not independent: 162 file edges point from `families/` into `common`/`feedback` and every family is reached by both campaign and replanning through `Families.Collect`/`Provenance`. A family package would have the same two consumers as the core, so it would add edges and no isolation. Rejected.
2. **Core into families / common+feedback / candidate_refresh / top**: cross edges `families -> common` 162, `families -> top` 5, `top -> families` 3 (a cycle), `common -> top` 4 (`P5d_check.txt`). The top-level residue (41 files, 4.1K, the review kernel and `ReviewServices`) is the only cycle partner. A split would need those moved first and still has two identical consumers. Rejected: no reason beyond size (PLAN principle 1).
3. **Evidence above review** (move the 40-file review kernel into review, delete the `ReviewServices` seam, evidence depends on review): possible, since review reaches only those files. It reverses G2/G3 and puts the family declarations (`RiskContext` per family) in review. Not recommended; noted as a later option if the seam becomes a nuisance. The seam stays as is (two call sites, both in the shared core).
4. **New package `orbital_replanning_evidence`** for the 249 files instead of merging them into replanning: acyclic (`evidence <- campaign <- replanning_evidence <- replanning` or beside campaign), and the check script would pass with the namespace swapped. Reason to exist: none beyond size; its only consumer is replanning. Fallback if replanning's size is a problem after P5e (it already lays out as a separate `evidence` layer, so the later cut is a path move).

## 4. Alternative: shrink instead of split

The family x stage grid is already declarative: `Families.<Family>.{Provenance, RiskContext, Risk, Summary, Collect}` are data maps over the `Orbital.Lineage` engine (checked in `model_acceptance/provenance.ex`, `risk_context.ex`). Duplication measure (`P5d_dup_estimate.txt`): 26% of non-trivial lines occur verbatim in 3 or more files, but this is boilerplate (`def declaration do`, `alias`, spec lines, field lists), not shared logic. Estimates of what declarations could still remove:

- `risk_context` (34 files, 1.7K) and `risk` (27 files, 1.7K) as one table of tuples: about 2K lines.
- `collect` (46 files, 3.2K): most are 30-110 lines of keyword data, about 1K.
- The replanning-only pressure events and branch builders (`*_pressure_events`, `*_feedback_events`, `*_pressure_branches`, about 41K total, 30% boilerplate lines): a per-family declaration engine could take perhaps 8-10K, but this needs semantic work and oracle runs.

Total realistic: 8-12K lines (about 10%). That does not change which package owns the code. Conclusion: shrinking is complementary and belongs after the move (the moved code then lives next to its single engine), not instead of it.

## 5. Validation

`refactor/scripts/P5d/check_map.py` (output in `P5d_check.txt`):

- all 598 modules mapped, 0 duplicate new names, 0 collisions with existing modules in other packages;
- 0 internal file edges point upward in the order evidence < review < campaign < replanning (this includes the review-only file);
- 0 external lib edges point upward (no campaign or review lib file references a replanning-only or campaign-only file moved above it);
- package graph in `packages.exs` has no cycle; **no `packages.exs` change is needed** (the proposal adds no edge). Namespace roots used by each group (`Orbital.Lineage`, `Artifact`, `Timeline`, `Contacts`, `Governance`, `Assurance`, `OrbitData`, `Resources`, `Activity`) all lie in the transitive closure of the target package's deps;
- the only test-side upward edges are the two campaign tests named above.

New names: `Orbital.CampaignEvidence.X` becomes `Orbital.Replanning.Evidence.X` (replanning-only), `Orbital.Campaign.Evidence.X` (campaign-only, contracts to `Orbital.Campaign.Contracts.X`), `Orbital.Review.Families.ContactAllocation.SummaryReviewRows` (review-only). A plain prefix swap, so the rename tool does it in one pass. Final name polish (for example `Replanning.Evidence.RepairSourceReports` to a shorter name) is optional follow-up.

## 6. Risks

1. **Static analysis blind spots.** Runtime registries (`Module.concat`, app-env keys, `:artifact_catalogs`) are not seen. Evidence owns no spec modules (DEC-G2-2) and no mix.exs registrations other than the `:campaign_evidence_review_services` consumer, so exposure is small; `mix compile --force --warnings-as-errors` per package is the backstop, plus the oracle.
2. **Replanning becomes the largest code package** (about 51K code, 88K with contracts). Mitigated by a dedicated bottom `evidence` layer in `layers.exs` (rules keep it from reading the engines above it) and by the fallback in section 3.4.
3. **`Families.*` directories split across packages** (31 of the 64 families have a replanning-only `Branches`/`Risk`/`Collect` fragment beside shared stages). Namespaces stay distinct (`Orbital.Replanning.Evidence.Families.LinkCapacity.Branches` vs `Orbital.CampaignEvidence.Families.LinkCapacity.Provenance`), but readers see one family in two packages. Acceptable; the alternative is the same size in the core with a second consumer.
4. **Call-site churn.** About 360 replanning-lib, 150 test and 9 campaign-test references to the moved modules, rewritten by the rename tool. Report shape does not change (no module names in artifact content since A1).
5. **Contracts.** Four campaign-only contract helper files move; if contract placement changes concurrently (P5a), re-run `build_map.py`.
6. **The reach assignment is conservative about tests and dynamics.** Dynamics lib has no references; dynamics tests (19+3+1 lines) retarget by rename.

## 7. Effort and step plan for P5e

Effort: L, mechanical, about G2 minus the untangling (no behaviour change, no new seam). Estimated 1 node, one gate on `orbital_artifact`-level and one oracle run.

1. Replay `build_map.py` against the then-current integration (P5a/P5b/P5c change nearby files) and re-run `check_map.py`; stop if any check is non-zero.
2. `git mv` by script (`refactor/scripts/P5e/move.py` from `P5d_file_assignment.json`): 1 file to review, 24 to campaign (`lib/orbital/campaign/evidence/...`, contracts under `orbital/campaign/contracts`), 249 to replanning (`lib/orbital/replanning/evidence/...`); keep each file's relative path under the new root.
3. Move the 68 evidence tests and the 2 campaign tests to `packages/orbital_replanning/test/orbital/replanning/evidence/`; check that the tests use no support module that is missing there (the evidence package has no `test/support`).
4. Apply the rename pairs from `P5d_module_map.exs` with the BF5c tooling (`refactor/scripts/BF5c/apply_rename.sh`), including dynamics and campaign tests. Add the pairs to `refactor/renames/` as already applied.
5. `layers.exs`: replanning gets a bottom `evidence` layer (`orbital/replanning/evidence`) below `producers`; campaign gets its evidence files in `producers` (namespace `Orbital.Campaign.Evidence`); evidence `layers.exs` loses nothing; update the evidence README (it now describes the shared core).
6. No `packages.exs` edit. Update `mix.exs` test deps if a moved test needs `orbital_workspace_tools` or fixtures.
7. Gate `tools/gate orbital_campaign_evidence` (covers review, campaign, replanning, dynamics), targeted tests: moved tests plus campaign and replanning planner suites, `tools/oracle check` (expect identical).
8. After merging: follow-up node to shrink the grid by declarations (section 4), and a README note for P5c/M5.

## Decisions for the orchestrator

- Accept: move replanning-only code to replanning as a layer, campaign-only to campaign, one file to review; no new package. Alternatively a new `orbital_replanning_evidence` (section 3.4), which needs one `packages.exs` row and `mix orbital.new_package`; the map is the same with `orbital_replanning` replaced.
- Reject: no change; evidence stays at 94K with the 249 files used by one consumer.
