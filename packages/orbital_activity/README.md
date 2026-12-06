# orbital_activity

Namespace `Orbital.Activity` (modules still carry their `OrbitalDynamics.*` names until the R2 rename; see `refactor/renames/orbital_activity.exs`).

The planned-activity model and the vocabulary every operations package shares: `Activity` (struct, facets, `Lifecycle`, `Normalize`), `ActivityTemplateCatalog`, `ContactDirection`, plus the lower layer of the timeline vocabulary (`Timeline.Model`, `Rows`, `Integrity`, `IntegrityAnnotation`, `ActivityState`, `Preservation`, `Report`, `RevisionIdentity` and the normalisation policies) that `Activity.Normalize` and the lifecycle need. The timeline operations stay in orbital_timeline.

Depends on: orbital_artifact, orbital_foundation.

```sh
tools/gate orbital_activity
cd packages/orbital_activity && mix test.fast
```
