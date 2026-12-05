# orbital_studies

Namespace `Orbital.Studies`. Studies and their execution: `Study`, the JSON
`Study.Manifest` loader, `StudyRunner`, `StudyRun`, `StudyCheckpoint`, `ResultSet`,
`MissionPlan` and `StudyResultArtifact`, plus the `manifest.lint` and `study.report` mix tasks.

## Extension points

Both are registered through application environment keys that every loaded application is read for.

- `:study_manifest_sections`: modules implementing `OrbitalDynamics.Study.Manifest.Section`. The
  core manifest handles explicit scenarios, mission plans, campaigns, search and Monte Carlo; any
  other top-level section (for example `candidate_refresh`, owned by `orbital_dynamics`)
  contributes scenarios, study metadata and optional ground station and target catalogs.
- `:study_result_artifact_extensions`: modules implementing
  `OrbitalDynamics.StudyResultArtifact.Extension`. They add result-artifact sections (campaign
  plan, candidate refresh, constraint results) and validate artifacts against the contract catalogue.

Depends on: orbital_assurance, orbital_astro, orbital_events, orbital_foundation,
orbital_optimization, orbital_orbit_data, and (transitionally, removed by F7) orbital_planning.

```sh
tools/gate orbital_studies
cd packages/orbital_studies && mix test.fast
```
