# orbital_replanning_evidence

Namespace `Orbital.ReplanningEvidence`.

The evidence code only replanning reads: the repair and strategy source reports, the pressure branches and events they feed (timeline-diff, resource, objective, degraded-spacecraft and other feedback events), the realized-feedback readers, `PlanBranch`, and the per-family `Branches`, `Risk` and `Collect` fragments that sit beside the shared stages in `orbital_campaign_evidence`. It was the 249-file replanning-only body of `orbital_campaign_evidence` (DEC-ORCH-4; analysis in `refactor/analysis/P5d_split_report.md`).

## Main modules

- `Orbital.ReplanningEvidence.RepairSourceReports`: the repair source-report entry point
- `Orbital.ReplanningEvidence.StrategyCandidateSource`, `StrategyPolicyNormalization`: strategy inputs
- `Orbital.ReplanningEvidence.PlanBranch`: branch assembly
- `Orbital.ReplanningEvidence.Families.*`: replanning-side `Branches` / `Risk` / `Collect` fragments of the families declared in `orbital_campaign_evidence`

## Workspace dependencies

`orbital_campaign_evidence`, `orbital_contacts`, `orbital_lineage`. Governance (`Orbital.Governance.Policy`, `ManeuverReview`) and resources (`ResourceSummary`) are reached through the campaign-evidence and contacts dependency chains (one use each, no lower wrapper exists).

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`. Its only consumer is `orbital_replanning`.

## Extension points

None: no catalogue or application-environment registrations.

## Tests

```sh
tools/gate orbital_replanning_evidence
cd packages/orbital_replanning_evidence && mix test.fast
```
