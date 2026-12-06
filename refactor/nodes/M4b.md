# M4b Package graph and documentation
Status: DONE
## What changed
- `mix orbital.packages --strict` passes ("Packages OK: 29 projects, 97 dependencies"). `packages.exs`: `orbital_dynamics` is now an explicit non-legacy entry (its `mix.exs` deps, including dev/test-only bench, evidence and mission_reference); the two `transitional` entries of `orbital_contacts` are gone.
- `command_delivery_test.exs` moved from `orbital_contacts` to `orbital_bench` (`test/orbital/bench/scheduling/command_delivery_test.exs`, module `Orbital.Bench.Scheduling.CommandDeliveryTest`): it needs the contacts API, the reference mission and the plan checker, which no lower package may combine. `orbital_bench` gained `orbital_contacts`; `orbital_contacts` lost its test-only mission_reference/verification deps and its shared-support `elixirc_paths`. Test unchanged apart from the module name.
- No `mix.exs` deps trimmed in `orbital_dynamics`: the top package is the distribution that bundles every runtime package, so the unused-by-lib ones (cadence, replanning, mission_analysis) are intentional.
- READMEs for all 28 packages (generator `refactor/scripts/M4b/readmes.py`; mission_reference and dynamics edited in place), root README package map with mermaid graph and layer table, stale test paths and layering text in the top package README fixed.
- `refactor/milestones/M4b.md` note appended.
## Gate
`tools/gate orbital_artifact`: PASS (113 steps, 518s), after deleting stale builds.
## Targeted tests
`orbital_bench` command_delivery_test: 14 passed.
## Oracle
Not run: no lib code changed.
## Out-of-scope edits
None.
## Follow-ups / notes for downstream nodes
- Top package README still carries long pre-decomposition prose (current-slice description).
- Remaining per-package `namespace_cycles: false` entries (see R3 report).
