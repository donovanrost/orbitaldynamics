# orbital_campaign_evidence

Namespace `Orbital.CampaignEvidence`.

The campaign evidence stages: the family-specific builders (activity, branch, candidate, collection-latency and other source reports) that feed the generic `orbital_lineage` engine, plus the review-service seam through which `orbital_review` supplies review behaviour. Most of its modules declare one report family each as data over the engine.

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
