# orbital_fixtures

Namespace `Orbital.Fixtures`. Dev/test only: depend on it with `only: [:dev, :test]` (or just link
the directories, see below). Depends on nothing in the workspace.

Owns the checked-in fixtures shared by docs, golden tests and the tests of many packages:

- `studies/`: example study manifests and campaign requests;
- `study_results/`: regenerated results and other artifact fixtures;
- `schemas/`: the exported JSON Schemas.

## Reading them from a package

Each package whose tests read `study_results/x.json`, `studies/x.json` or `schemas/x.json` by relative
path has a symlink of that name in its root:

```sh
# from the repository root (creates and stages the links):
tools/link_fixtures orbital_replanning study_results studies
```

`packages/orbital_dynamics` has all three, so the commands in its README work unchanged and write
through to this package. `mix test` here checks that every link resolves and that no package keeps
a copy. Code that needs an absolute path calls `Orbital.Fixtures.path/1`.

```sh
tools/gate orbital_fixtures
cd packages/orbital_fixtures && mix test
```

## Strategy fixtures: reduced artifacts, full request

`studies/leo_constellation_campaign_strategy_v3.json` is the full V3 strategy request. Run as is it
derives 27 branches and produces a 34 MB artifact (about 2.2 s to validate), so that artifact is
**not checked in**. The tests use two reduced requests and their checked-in results instead:

| request (`studies/`) | artifact (`study_results/`) | size | branches | used for |
| --- | --- | --- | --- | --- |
| `leo_constellation_campaign_strategy_v3_small.json` | `leo_constellation_campaign_strategy_v3_small.json` | 2.6 MB | 3: `baseline`, `operator_station_outage`, `operator_placeholder_urgent` | golden, facade, mix task, fixture and conformance tests; the default |
| `leo_constellation_campaign_strategy_v3_mid.json` | `leo_constellation_campaign_strategy_v3_mid.json` | 6.2 MB | 6: the three above plus derived urgent-target, downlink-constrained and combined branches | only the produced-surface contract checks that need derived, ranked and combined branches |

The small request is the full one with `derive_branches` and `combine_derived_branches` off, so only
the three explicit branches remain. The mid request keeps derivation on but trims the mission state
(only the downlink-completion and urgent-target objectives, healthy fuel and storage margins, one
nominal spacecraft, one ground station, feedback rates above the policy thresholds) and reads
`study_results/leo_constellation_campaign_minimal_plan.json` as its source plan (see below), so the
prior-plan pressure branches are not derived. Both requests are otherwise the full request.

A strategy artifact cannot get much below 2.5 MB: every branch carries about 60 score-term rows that
are re-embedded in the scheduler handoff manifest and the operator review package.

Regenerate the strategy artifacts with the campaign run task, from `packages/orbital_replanning`
(its `studies` and `study_results` links point here):

```sh
cd packages/orbital_replanning
mix orbital.replanning.run --type strategy \
  --request studies/leo_constellation_campaign_strategy_v3_small.json \
  --output study_results/leo_constellation_campaign_strategy_v3_small.json
mix orbital.replanning.run --type strategy \
  --request studies/leo_constellation_campaign_strategy_v3_mid.json \
  --output study_results/leo_constellation_campaign_strategy_v3_mid.json
```

`leo_constellation_campaign_minimal_plan.json` is `leo_constellation_campaign.json` without the six
campaign-plan reports that seed derived pressure branches. Regenerate it, from this directory, with:

```sh
elixir -e 'drop = ~w(objective_satisfaction_report operational_readiness_report quality_gate_report station_calendar_report operator_review_package scheduler_handoff_manifest); d = "study_results/leo_constellation_campaign.json" |> File.read!() |> :json.decode(); d = update_in(d["campaign_plan"], &Map.drop(&1, drop)); File.write!("study_results/leo_constellation_campaign_minimal_plan.json", [:json.encode(d), "\n"])'
```

Anything derived from the artifacts must be refreshed after regenerating them (the tests fail until
it is): the strategy reference fixture expectations in
`packages/orbital_evidence/priv/reference_fixtures/campaign_planning.json`, then
`study_results/validation_reference_fixtures.json` and the batch report
(`cd packages/orbital_dynamics && mix orbital_dynamics.schema.lint --all --input-dir study_results --output study_results/schema_validation_batch_report_v1.json`).

To exercise the full scale (27 branches) on demand, write the artifact outside the repo:

```sh
cd packages/orbital_replanning
mix orbital.replanning.run --type strategy --request studies/leo_constellation_campaign_strategy_v3.json --output /tmp/strategy_full.json
```

The Vallado suite pins the reference distribution and TEME outputs used to verify the Rust SGP4 kernel.

### Geodetic reference grid

Run `python packages/orbital_fixtures/standard_suites/geodetic/grid.py` twice
in the [pinned environment](standard_suites/geodetic/dataset.json). From
`packages/orbital_artifact`, run
`mix orbital.dataset.seal --check "$(cd ../orbital_fixtures/standard_suites/geodetic && pwd)"`
after each run. Both generations must match the sealed bytes. The 60-digit
calculation rounds the forward position to binary64 before solving the tangent
equation for the inverse. A row holds XYZ in km, inverse latitude and longitude
in radians and height in km, then optional PyERFA XYZ in km. For each height,
visit the listed latitudes in order. Cycle longitude continuously within each
band. Every input satisfies h > −a(1−f)², so its normal has yet to reach the
equatorial medial disc. Exact poles use x = y = 0.

The [CARA member index](standard_suites/cara/member_sources.json) links unit
vectors and derived products to their source locks and agreements.
