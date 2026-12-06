# orbital_review

Namespace `Orbital.Review`.

Artifact-only operator review and scheduler handoff: operator review packages, scheduler handoff manifests, operational readiness, timeline feedback reports and the review services campaign evidence calls.

## Main modules

- `Orbital.Review.OperatorReview`
- `Orbital.Review.HandoffManifest`
- `Orbital.Review.OperationalReadiness`
- `Orbital.Review.TimelineFeedbackReport`
- `Orbital.Review.ReviewServices`

## Workspace dependencies

`orbital_campaign_evidence`, `orbital_optimization`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:campaign_evidence_review_services`: `Orbital.Review.ReviewServices`.

## Tests

```sh
tools/gate orbital_review
cd packages/orbital_review && mix test.fast
```
