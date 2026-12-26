# orbital_evidence

Namespace `Orbital.Evidence`.

Dev/test-only evidence for the workspace (dependents use `only: [:dev, :test]`): curated reference-fixture expected values, a generic observation extractor driven by per-contract JSON declarations, frozen Orekit external-truth checks and the test-suite profiling formatter and shard task.

## Main modules

- `Orbital.Evidence.ReferenceFixtures`, `ReferenceFixtureReport`, `ReferenceFixtureVerification`
- `Orbital.Evidence.Observations`
- `Orbital.Evidence.ExternalTruth`, `EventSearchCheck`, `AccessTimingContract`
- `mix orbital.test.shard`, `Orbital.Evidence.TestSuite.ProfileFormatter`

## Workspace dependencies

`orbital_artifact`, `orbital_astro`, `orbital_events`, `orbital_foundation`, `orbital_mission_analysis`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

None registered or consumed.

## Tests

```sh
tools/gate orbital_evidence
cd packages/orbital_evidence && mix test
```

## Reference trajectories

`Orbital.Evidence.TrajectoryComparison.compare/6` compares independent and observed rows on
the same ordered epoch grid. Supply both series' frame, time scale, epoch origin and SI units,
the actual run parameters, and a constant tolerance policy. An aligned comparison returns a
case summary even when a bound is exceeded. Check its status. Missing or misaligned samples
return an error. Inertial cases can request absolute RIC position residuals with `ric: true`.

Three offline runners produce registered trajectory comparison artifacts.
`ExternalTruth.OrekitJ2DragEnvelope.trajectory_comparison/0` covers the eight matched drag
cases under the v1 constant policy. `ExternalTruth.ItrfMissionBaseline.verify/0` emits v2 for a physical Earth-fixed mission
baseline. These modules live under `Orbital.Evidence`. The
[physical fixture](priv/validation/external_truth/orekit_13_1_7_itrf_eop_mission_baseline/README.md)
documents regeneration, error budgets and the zero-EOP sensitivity check.

Run `Orbital.Evidence.ExternalTruth.GmatMissionBaseline.verify()` offline for the
[GMAT cross-check](priv/validation/external_truth/gmat_r2026a_mission_baseline/README.md).
It returns `{:ok, report, swaps}` on success. The v2 report compares matched gravity,
frames and station geometry and gives raw and model-adjusted differences against the
retained Orekit trajectory. The swaps isolate changes to the gravity pole, frame bias,
Earth orientation interpolation and reduction.

For a v2 comparison pass `version: 2` to `compare/6`. A linear policy supplies an explicit
origin in seconds and a floor and rate with units for each bounded quantity. The comparison
retains the raw peak and epoch as well as the limiting residual, epoch, bound and ratio.
An exact match at zero bound has ratio zero. A nonzero error at zero bound fails and has a
null ratio. Diagnostic quantities have null limiting fields.

## Reference events

`Orbital.Evidence.EventComparison.compare/5` takes reference and observed lists of
`EventComparison.Event`, policies keyed by kind, a closed window in seconds and a common
time scale. The caller aligns the epoch origin and units. Each row names a condition
(`kind`), a direction (`:entry`, `:exit` or `:extremum`) and an `epoch_s`. Order must be
nondecreasing within each kind on both sides. Unknown kinds, invalid directions, times
outside the window and invalid policies return an error. Check the status of a successful
call even when all rows paired.

```elixir
alias Orbital.Evidence.EventComparison
alias EventComparison.Event

rise = %Event{kind: "access", direction: :entry, epoch_s: 12.0}
policy = %{"pairing_bound_s" => 1.0, "absolute_s" => 0.001,
           "rationale" => "One millisecond for the interpolated rise time."}
{:ok, report} = EventComparison.compare([rise], [%{rise | epoch_s: 12.0005}],
  %{"access" => policy}, {0, 60}, "TAI")
```

Only equal directions within the inclusive pairing bound are candidates. For each kind,
the matcher maximizes the number of one-to-one pairs in input order across directions,
then minimizes the sum of absolute time errors. Ties favor the earliest final reference
index, then observed index, recursively. Duplicate epochs keep input order. Unambiguous
ordered rows pair directly. Ambiguous rows use a sparse prefix search over candidate edges.

A policy declares a rationale and an absolute budget in seconds, a geometric budget
(`"geometric" => %{"value" => g, "unit" => "deg"}`), or both. The tolerance is
`absolute_s + g / abs(reference.rate)` with absent terms omitted. This first-order
conversion uses the reference crossing rate in the declared units per second. A missing
or zero required rate fails the pair. The effective tolerance must be positive and strictly
below the pairing bound. Optional `max_bracket_s` also requires the observed solver bracket
to contain the estimate and meet the width limit. Peak and duration are metadata only.

A producer can mark a clipped entry at the start or exit at the end with `truncated`
set to `:start` or `:end`. These endpoints are recorded separately and never paired.
The first applicable rule classifies each remaining missing or extra event.

1. A nearby unpaired opposite direction fails as `direction_mismatch`.
2. A nearby paired event on the same side with the same direction fails as `duplicate`.
3. An explicit `edge_guard_s` allows an event within that distance of either endpoint.
4. A missing reference with geometric depth `margin` strictly below `grazing_margin`
   is allowed. Both use the same fixture units. An observed extra cannot excuse itself.
5. Any other unmatched event fails.

The [event_comparison.v1 schema](../orbital_fixtures/schemas/event_comparison.v1.schema.json)
records the window, time scale, overall status and one rule result per kind. Each result
contains the policy, counts, pairs, missing and extra lists with reasons and allowances,
and clipped rows. Event records carry zero-based original indices and candidate counts.
Pairs report observed minus reference seconds, absolute error, tolerance, ratio and status.
Only policies with a bracket limit produce a bracket verdict. Worst indices refer to the reference rows with greatest absolute error
and greatest ratio. Empty lists pass only with `expect_empty`, which requires both lists
to be empty. Catalog validation reconstructs the inputs and replays the comparison.

The native six-hour `validation_reference_report.v1` stores comparisons in its open
`event_comparisons` extension. `ModelReport.FixtureSummary` validates these artifacts
before summarizing the scalar checks. This keeps the assurance package independent of
the evidence harness.

The six-hour search uses 1 ms for both families to cover the coarse interpolation request.
The native propagated case uses 1 ms for access and 10 µs for cylindrical eclipse. Both
use a ten-second identity bound. Finite-Sun comparisons use a 10 ms identity bound and
10 µs timing budget. Frozen regimes 1 ms before and after each contact determine direction.

## Model validation report

See [cross-platform residuals](../../docs/cross_platform_residuals.md) for measured regression allowances and the manual rerun procedure.

From `packages/orbital_dynamics`, run `MIX_ENV=test mix orbital.evidence.validation_report`
to load every workspace model provider and regenerate the [model index](../../docs/model_validation_report.md)
and its linked JSON. The generator runs the pinned Orekit comparisons offline and reads the
model checks from the curated fixture rollup. Trajectory and curated sources embed one copy of their artifact
and its canonical JSON SHA-256. The scalar access/eclipse source carries grouped check counts,
maximum errors and tolerances plus the SHA-256 of the full native verifier output. Case associations list all participating models for composite
comparisons. Declared levels come from the registry. An observed failure or a validated claim
without a passing external comparison fails the report.

### Exact validation samples

The report checks each region against an isolated, passing case from a declared
dataset. A different input map, tolerance or case binding fails the claim.
The comparison uses the actual trajectory grid, initial state and captured
force settings for `propagator.j2_drag.orekit_envelope`. Only the eight listed
configurations qualify. Agreement at 200 states measures the implementation of
the same RK4 discretisation. Physical drag accuracy remains outside the claim.

`environment.earth_rotation.cio.reference_samples` covers one PyERFA GCRF state
and the 25 EME2000 states in the Orekit frame-only comparison. The PyERFA
generator differentiates the ERFA position rotation with fixed pole offsets and
LOD-adjusted UT1. The Orekit region pins the Bulletin B and reference state bytes
by SHA-256 and selects an empty sub-daily set to match simple EOP. Including the
celestial and terrestrial rotation derivatives reduced peak frame-only velocity
error from 40.77 to 0.87 µm/s. The 2 µm/s bound covers differences in spin and
polar rate conventions on these samples. The combined propagation and frame
peak is 18.68 µm/s against 52 µm/s. Position errors remain 0.49 mm for the
isolated frame and 15.64 mm combined. The sealed source bundle documents the
original spin-only run. These comparisons do not validate other epochs, radii,
predictions, sub-daily corrections or nominal EOP.

### Resolving external evidence

Each external source and its comparison carry the same `dataset` object with a content
`ref` and a revision `version`. A model's `datasets` list includes every linked external
comparison and may include additional independent test data. Curated checks do not
require external data. Record validation is pure. Catalog replay of the model report
checks the source associations, resolves each distinct reference through the
[offline index](../orbital_fixtures/standard_suites/index.json) and verifies the
descriptor and member bytes. Report paths cannot select files.

Use `Orbital.Evidence.Truth.load!/1` with a registered id to inspect a bundle. For
regeneration and the two digest scopes, see the
[collection format](../orbital_artifact/README.md#sealed-reference-collections).
The retained source manifests for the two drag generators are generator inputs whose
digests are embedded in the original outputs. The CARA lock describes upstream files.
Local payload integrity always comes from the shared descriptor.

### Reference inputs by comparison

A source passed to `ModelReport.build/3` can include `reference_data_checks` with a
`findings` list and `case_inputs` mapping every case ID to a list of `role` and
`ref` pairs. Use an empty list for an independent case. Supply only artifact findings
for those inputs. The binder rejects unknown cases, duplicate roles, invalid references
and findings with no dependent case. An evidence link carries the case inputs and the
warnings and failures for those exact content references. The Markdown index counts
warnings and failures separately per comparison link. Each role must be declared by
at least one model associated with the case. Scoped records retain their base model’s
input roles. Numerical status is independent of input quality.

`input_binding_sha256` covers the comparison artifact digest, case inputs and checks.
Catalog replay recomputes the digest and projections. The offline ITRF baseline runs
the shared orientation checker directly. Its frame, end-to-end and station cases
use observed Bulletin B columns, which have no published errors. Its inertial
propagation case has no EOP dependency.

### Geodetic and encounter residuals

The Markdown index lists peak errors, counts and bounds for each scoped
external fixture. The geodetic grid has 21 regions across seven shapes.
Each uses Euclidean Cartesian error, absolute height error and separate
latitude and wrapped longitude errors. Longitude is omitted on the axis.
Pinned ERFA routine vectors retain their original tolerances. PyERFA supplies
a second forward comparison for three shapes. Its inverse loses accuracy
at depth, so the grid uses a high-precision solve of the rounded coordinates.

The PcCircle source binds both the CARA input and the independently integrated
probability dataset. It checks the generator’s input digest before comparing
values. The published probability spread has no status. Encounter intervals
have their own record with endpoint, window and exact outcome groups.
