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

Each new result records its reference data in `run.datasets`. The leap-second role
defaults to the compiled table. To select a publication, add a top-level manifest
object such as the following, substituting your file's lowercase SHA-256.

```json
{"leap_seconds":{"path":"Leap_Second.dat","format":"leap_second_dat","sha256":"<64 hex digits>","retrieved_on":"2027-01-05"}}
```

The path resolves relative to the manifest. The retrieval date is optional.
Use `leap_seconds_list` for NTP publications. The runner also accepts
`leap_seconds: handle` or infers it from a prepared EOP series. A conflicting
series or prebound campaign source fails preparation. The effective digest
binds replay and checkpoint identity. Workers revalidate the supplied bytes
without opening a local file. Before dispatch,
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

## Moving a study

Keep file references relative to the manifest and copy the manifest byte for
byte along with its pinned inputs. Resume checks the raw manifest SHA-256,
dataset lock, study, model and run options. You can move the local checkpoint
and switch local task supervisors. Older checkpoints that include the original
path in their identity must be recreated. The model fingerprint excludes
compiler paths and debug and line information. Checkpoints still require
compatible runtime and implementation versions.

Run metadata identifies manifests, retry inputs and checkpoints by digest.
The CLI prints the working paths separately. Local checkpoint entries record
the execution role `local`. Distributed execution diagnostics in result artifacts
include worker and supervisor node names, which may contain host names.

## Reference-data quality

A study evaluates reference inputs before propagation and checkpoint reuse. The
result records the effective policy, requested TAI intervals (seconds since
J2000), measurements and dispositions in `assumptions.reference_data_checks`.
Warnings are available in that section even when propagation succeeds.
Pass a JSON-shaped map as the runner's `:reference_data_policy` option or set
the same top-level field in a manifest.

```json
{
  "reference_data_policy": {
    "as_of": "2026-12-09",
    "earth_orientation": {
      "predicted": "warn",
      "prediction_lead": {"max_days": 7, "on_exceed": "fail"},
      "snapshot_age": {"max_days": 30, "on_exceed": "warn"}
    },
    "leap_seconds": {"beyond_expiry": "warn"},
    "sgp4_elements": {"element_age": {"max_days": 3, "on_exceed": "warn"}}
  }
}
```

Predicted EOP and leap-table expiry default to `warn` and accept `allow` or
`fail`. Outside EOP coverage, the runner returns the provider's coverage
error. Forecast lead counts days since the start of each quantity's predicted
run, including zero lead when interpolation first uses a future predicted
node. Counts cover the union of scenario intervals and include UT1 nodes used
to derive LOD. Direct EOP queries with `:reject` additionally require observed
celestial-pole offsets. The orientation metadata's `beyond_leap_table_expiry`
describes the EOP file end. The run's leap finding uses the actual UTC-consuming
intervals, including the exact expiry instant.

Age limits are optional and trigger only above the specified number of days.
Snapshot age uses the declared analysis date and the snapshot's retrieval date.
SGP4 reports signed offsets from each element epoch in nominal 86400-second
UTC days and checks the largest absolute offset. Resume verifies the recorded
checks against the inputs supplied for reuse.
