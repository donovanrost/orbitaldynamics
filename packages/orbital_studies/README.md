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

## Eclipse ephemerides

For an Earth-centred study requesting `"eclipses"`, add this top-level
manifest field to enable lunar occultation without a kernel.

```json
{"eclipse_ephemeris":{"analytic":["moon"]}}
```

Omitting this field keeps the default Sun and Earth-only occultation.
Select `["sun","moon"]` for two prepared analytic handles. For precision,
use `{"path":"de440s.bsp","sha256":"<64 lowercase hex digits>","bodies":["sun","moon"]}`
as the field value. To mix sources, select `"bodies":["sun"]` with the
same file pin and add `"analytic":["moon"]` in that object. Each body
can appear only once. Kernel paths resolve relative to the manifest.

The runner prepares the complete scenario span. The run and result assumptions
record `eclipse_ephemerides` with the identities and source evidence. Only
file-backed ephemerides have dataset pins. See the [analytic Moon model and
sampled errors](../orbital_astro/docs/analytic_moon.md).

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
dataset lock, study, model, run options and implementation. You can move the
local checkpoint and change concurrency, task chunk size or run ID. A changed
timeout can affect stored failures and prevents reuse. Recreate v1 checkpoints
with `--checkpoint` at a new path. See the [v2 identity format](../../docs/artifacts/canonical_term.md)
for the portable encoding, worker checks and their limits.

Run metadata identifies manifests, retry inputs and checkpoints by digest.
The CLI prints the working paths separately. Local checkpoint entries record
the execution role `local`. Distributed execution diagnostics in result artifacts
include worker and supervisor node names, which may contain host names.

## Scenario accounting and retry

The execution report counts each propagated scenario once even when the study
omits trajectories or finds no events. A propagation or event error marks the
scenario failed, including when other products succeeded. All errors remain in
the artifact. `failed_scenarios` keeps the first error per scenario in evidence
order and retry selects those indexes in source manifest order.

Placement follows the propagation result. Reused checkpoints report `local`,
and task exits and timeouts report the coordinator when no worker result arrived.
Run metadata still counts individual products and error rows. Earlier reports
could omit completions or count several failures for one scenario. Rerun the
source study if inconsistent totals prevent retry.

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
      "formal_error": {"xp_arcsec": {"max": 0.001, "on_exceed": "warn"}},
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

### Formal error limits

Each series produces a finding per quantity over the union of requested TAI spans.
Use `xp_arcsec`, `yp_arcsec`, `ut1_utc_s`, `lod_s`, and either `dx_mas`, `dy_mas` or
`dpsi_mas`, `deps_mas` for IAU 1980. An incompatible pole key or a limit without a
series is an error. Equality passes. Any unavailable portion or a maximum above the
limit invokes `on_exceed` (`warn` or `fail`). Without a limit the measurement passes
and still records gaps, including absent pole values and unpublished errors.

The bound on published standard errors is Σ |wᵢ| σᵢ. It follows from the
[NIST propagation law](https://www.nist.gov/pml/nist-technical-note-1297/nist-tn-1297-appendix-law-propagation-uncertainty)
with correlations bounded by one. It uses the value's actual TAI weights. At a node only
that node contributes. A mixed observed/predicted bracket uses linear weights. A centred
cubic uses four like-status nodes. We evaluate the endpoints and interior stationary
points of the resulting cubic. Daily LOD interpolates linearly when published. Otherwise
the bound is the sum of adjacent UT1 errors times 86400 divided by elapsed TAI seconds.
A missing node uses the interval to its right except at the last node.

`max` covers available portions. `by_status` gives each supremum and its limiting TAI
epoch, which can be an open interval endpoint. Exact nodes are assessed separately.
`unavailable` lists gaps with endpoint openness and reason. The bound excludes
interpolation truncation, the listed sub-daily corrections and all rates, including
the differentiated rotation rate. It does not quantify total transform error.

### Validation inputs

Registered validation records declare direct `input_roles`. When a selected record
uses a bound input, `assumptions.model_validation_inputs` lists each record's resolved
roles, content references and matching warnings or failures. For example, station
access and target visibility use Earth orientation, while an inertial crossing
does not. Physical body-fixed crossings use the selected rotation. Conical eclipse
calculations on the UTC axis use the leap table for solar ephemeris time. Empirical drag
locks file-backed space weather in `run.datasets`. Constant indices and element ages
remain scenario measurements without dataset references. The complete measurements,
including passes and explicitly allowed inputs, stay in `reference_data_checks`.
