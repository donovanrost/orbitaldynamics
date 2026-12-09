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
cd packages/orbital_studies && mix test
```

## Replay with pinned reference data

Each new result records its reference data in `run.datasets`. The leap-second and
ERFA coefficient tables are the runtime baseline for every study. Before dispatch,
the coordinator checks the compiled baseline on each participating remote node. Earth-orientation
and campaign table entries describe the snapshots bound during preparation. Each
entry includes the role, content reference, loader selection and dataset descriptor.

To replay a result, supply the source inputs as usual and pass its lock to the runner.

```elixir
{:ok, expected} = Orbital.Studies.DatasetLock.from_result(prior_artifact)
Orbital.Studies.Runner.run(manifest.study, Keyword.put(manifest.run_opts, :expected_datasets, expected))
```

A manifest can also contain a top-level `datasets` array copied from a result.
Only `role`, `ref` and `selection` are needed per expected entry. For finals2000A
the selection includes `column_set`. The existing `earth_orientation.path` and
`sha256` fields locate and verify the file. Moving the same bytes preserves the
dataset reference. A changed role set, content reference or selection stops the run
before propagation. Local checkpoints bind a digest of those same fields.
CLI resume and failed-scenario retry verify the recorded lock before reusing output.
Older results remain readable. Verified replay requires a recorded lock.
