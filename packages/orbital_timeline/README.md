# orbital_timeline

Namespace `Orbital.Timeline`.

The operational timeline: reports, diffs, transitions, preservation checks, publication summaries and planned-versus-realized feedback reconciliation.

## Main modules

- `Orbital.Timeline` (facade)
- `Orbital.Timeline.Transitions.Diff`, `DiffRow`
- `Orbital.Timeline.Feedback`, `FeedbackVocabulary`
- `Orbital.Timeline.Publication`

## Shadow observation research

[Shadow observation specification](../orbital_resources/docs/shadow_observation.md)

The study treats blocked and review-required preconditions as inhibits. Timeline publication and execution feedback are unchanged.

## Workspace dependencies

`orbital_activity`, `orbital_governance`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Timeline.ArtifactCatalog`, the contract modules this package owns.

## Tests

```sh
tools/gate orbital_timeline
cd packages/orbital_timeline && mix test
```

## Execution evidence

`Orbital.Timeline.Feedback.reconciliation/3` collects the same rows and
summaries as the [campaign JSON Lines reader](../orbital_campaign/README.md#ingest-execution-feedback)
and sorts the rows by activity id. Use that reader to check an external
delivery against a pinned manifest. A bound row matches its planned activity
id exactly. Unbound review evidence can also match by timeline or activity
id. Ambiguous matches and rejected raw input remain visible in the report.
