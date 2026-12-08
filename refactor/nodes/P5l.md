# P5l: Validation facade builders below the top package

Status: DONE (merged by the orchestrator; the agent stalled before writing its report, so this summary comes from the diff and the gate).

## What changed
- `OrbitalDynamics.Validation` is now a pure facade. The model-acceptance, safety-case and schema-migration builders take their vocabulary and registry hooks from `orbital_assurance` (`Orbital.Assurance.Validation.*`). `DependencyPolicy` moved to `orbital_astro` (`Orbital.Astro.Propagators.DependencyPolicy`), which owns the propagator registry.
- The generated-identifier scope registry is now in `orbital_artifact` (`Orbital.Artifact.ExportPolicy`), and campaign registers its scopes there (`identity_scopes_test.exs`).
- The tests this freed moved out of `orbital_dynamics` (classification in `refactor/analysis/P5l_test_classification.txt`):
  - into orbital_bench: equivalence, validation and schema-compatibility tests;
  - into orbital_campaign: c5c equivalence and source-report tests;
  - into orbital_replanning: operator review, handoff, model acceptance and safety case;
  - into orbital_optimization: policy evidence;
  - into orbital_studies: model acceptance fixtures.
- Test-support modules were renamed per `refactor/renames/p5l_test_support.exs`. Symlinks to `orbital_fixtures` were added for bench, campaign, optimization and replanning.
- New `validation_facade_test.exs` in orbital_dynamics checks the delegation.

## Verification
- No test was deleted or skipped. The diff against the merge base adds 5 test blocks and removes none; every moved file shows as a rename.
- `tools/gate orbital_artifact`: PASS, 117 steps, after the merge into integration.
- The full suites and the oracle run at M5c.
