# orbital_studies

Namespace `Orbital.Studies`.

Studies and their execution: the study struct, JSON manifest loader, runner, run records, checkpoints, result sets, mission plans and result artifacts, plus the `orbital.studies.run`, `orbital.study.lint` and `orbital.study.report` tasks.

## Main modules

- `Orbital.Studies.Study`, `Manifest`, `Runner`, `Run`
- `Orbital.Studies.ResultSet`, `ResultArtifact`, `Checkpoint`, `MissionPlan`

## Workspace dependencies

`orbital_activity`, `orbital_artifact`, `orbital_assurance`, `orbital_astro`, `orbital_events`, `orbital_foundation`, `orbital_optimization`, `orbital_orbit_data`, `orbital_resources`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Studies.ArtifactCatalog`, the contract modules this package owns.
- Consumes `:study_manifest_sections`: modules implementing `Orbital.Studies.Manifest.Section` (e.g. campaign candidate refresh).
- Consumes `:study_result_artifact_extensions`: modules implementing `ResultArtifact.Extension`.

## Tests

```sh
tools/gate orbital_studies
cd packages/orbital_studies && mix test.fast
```
