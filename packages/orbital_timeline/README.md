# orbital_timeline

Namespace `Orbital.Timeline`.

The operational timeline: reports, diffs, transitions, preservation checks, publication summaries and planned-versus-realized feedback reconciliation.

## Main modules

- `Orbital.Timeline` (facade)
- `Orbital.Timeline.Transitions.Diff`, `DiffRow`
- `Orbital.Timeline.Feedback`, `FeedbackVocabulary`
- `Orbital.Timeline.Publication`

## Workspace dependencies

`orbital_activity`, `orbital_governance`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Timeline.ArtifactCatalog`, the contract modules this package owns.

## Tests

```sh
tools/gate orbital_timeline
cd packages/orbital_timeline && mix test.fast
```
