# orbital_campaign_evidence

Namespace `Orbital.CampaignEvidence`.

The shared core of the campaign evidence stages: the family declarations (provenance, summary, risk context, collect) that feed the generic `orbital_lineage` engine, the `Common` and `Feedback` helpers, accepted-state evidence, the review kernel read by `orbital_review`, and the review-service seam through which `orbital_review` supplies review behaviour. Most of its modules declare one report family each as data over the engine.

It is consumed by `orbital_review`, `orbital_campaign` and (through `orbital_replanning_evidence`) `orbital_replanning`. Code only one of them uses lives with it: the replanning-only body in `orbital_replanning_evidence` (`Orbital.ReplanningEvidence.*`), the campaign-only files in `orbital_campaign` (`Orbital.Campaign.Evidence.*`) and `SummaryReviewRows` in `orbital_review`.

## Main modules

- `Orbital.CampaignEvidence.*`: family modules (activity identity, branch event application, candidate refresh normalisation, ...)
- `Orbital.CampaignEvidence.Common.ReviewServices`: the seam that resolves the registered review services

## Workspace dependencies

`orbital_contacts`, `orbital_lineage`, `orbital_orbit_data`, `orbital_timeline`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Consumes `:campaign_evidence_review_services`: module(s) implementing the review services; provided by `orbital_review`.

## Tests

```sh
tools/gate orbital_campaign_evidence
cd packages/orbital_campaign_evidence && mix test.fast
```
