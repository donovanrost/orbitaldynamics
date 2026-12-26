# orbital_dynamics

The distribution package of the workspace. It is the one dependency that bundles every runtime
package, and it keeps the `OrbitalDynamics` namespace for the pieces that have no lower owner.
The package map, layering and allowed dependencies are in the root [README](../../README.md)
and `packages.exs`; each package has its own README (purpose, main modules, extension points,
test command) linked from the root package map.

## What lives here

- `OrbitalDynamics`: the thin facade (`run_study/2`, `validate_artifact/2`,
  `schema_validation_report/2`, `artifact_contracts/0`, `artifact_json_schema/1`,
  `artifact_json_schema_bundle/0`, `capability_catalog/0`, `capability_catalog_artifact/0`).
- `OrbitalDynamics.Schema` and `OrbitalDynamics.Validation`: JSON Schema export and lint over the
  artifact catalogue that every package registers under `:artifact_catalogs`.
- No artifact catalogue of its own: the `schema_*` report specs live in `orbital_assurance`, the
  `capability_catalog.v1` spec in `orbital_artifact`, and the generated-identifier scopes
  (`Orbital.Campaign.IdentityScopes`) in `orbital_campaign`.
- The `orbital_dynamics.*` mix tasks (below).
- `studies/` (study manifests), `study_results/` and `schemas/` (symlinks to the shared fixtures in
  `orbital_fixtures`).

Domain code (propagators, studies, timelines, campaigns, ...) lives in the packages listed in the
root README. This package only composes them.

## Commands

Run from `packages/orbital_dynamics`, which has every runtime package on its path. Mix tasks owned
by other packages (for example `orbital.studies.run` in `orbital_studies`, `orbital.replanning.*`
in `orbital_replanning`, `orbital.bench.*` in `orbital_bench`) work from here too.

Tasks defined in this package:

```bash
mix orbital_dynamics.capabilities            # print the capability catalogue
mix orbital_dynamics.schema.publish          # regenerate the published offline bundle
mix orbital_dynamics.schema.export           # inspect inline artifact schemas
mix orbital_dynamics.schema.lint             # validate artifact contracts
mix orbital_dynamics.manifest.schema.export  # export the study manifest JSON Schema
mix orbital_dynamics.manifest.reference      # print the study manifest field reference
```

Study runner (task in `orbital_studies`, glued through `OrbitalDynamics.run_study/2`):

```bash
mix orbital.studies.demo --output study_results/leo_access_demo.json
mix orbital.studies.run --manifest studies/leo_access_demo.json --output /tmp/leo_access_demo.json --format json
mix orbital.study.lint --manifest studies/leo_access_demo.json
mix orbital.study.report --input /tmp/leo_access_demo.json
```

Use `--run-id` and `--generated-at` together when refreshing checked-in artifacts that downstream
golden tests identify by stable IDs. `--resume`, `--checkpoint` and `--resume-checkpoint` are
documented in the task moduledoc (`mix help orbital.studies.run`).

## Documentation

- [docs/README.md](../../docs/README.md): artifact and feature-set documentation (workspace level).
- [Feature set](../../docs/feature_set/README.md): product thesis, capability map, roadmap.
- [Level 5 workflow](../../docs/feature_set/level5_workflow.md): the bounded V1 → V2 → V3 workflow and its
  checked JSON index (validated by `Mix.Tasks.OrbitalDynamics.Level5WorkflowTest`).

## Tests

```bash
mix test
mix orbital.layers     # layer rules from layers.exs
```

Per-package checks for the whole workspace run through `tools/gate <package>` from the root.

## Scoped numerical evidence

Run `MIX_ENV=test mix orbital.evidence.validation_report` here to reproduce
the [model report](../../docs/model_validation_report.md). The geodetic
record lists the sampled shapes, angles and heights. The two CARA records
separate circular probability accuracy from encounter timing and show
reference disagreement separately.
