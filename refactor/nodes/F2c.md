# F2c Drop the Activity compatibility layer
Status: DONE
## What changed
- Removed `Activity.get/2`, `Activity.put/3`, `Facets.fetch!/2`. The 20 call sites in `orbital_dynamics/test/.../activity_test.exs` now read `activity.<facet>.<field>` (script `refactor/scripts/F2c/activity_get_to_facets.py`; 3 duplicate synonym assertions dropped). `facets_test.exs`: removed the get/put test and 2 get assertions.
- `Activity` moduledoc documents `to_map/1`, `to_artifact_map/1`, `from_map!/1` as the activity JSON codec.
- Codec call sites reviewed. Library call sites: orbital_dynamics 28 (24 `from_map!` and 1 `to_artifact_map` in the `mission_plan_activity_*` facade, which take/return maps, plus 1 `to_map` in timeline_feedback), planning 1 (Normalize), studies 1 (mission_plan). (The earlier "94" counted every facade function name.) All are real JSON boundaries (map ingress or row emission); none round-trips just to read fields, so none changed. Before: 94 grep hits; after: 94 grep hits, 0 avoidable.
- `PlannedActivitySpec`: facet fields derive type/range from the `Facets` table (DEC-F2c-1); `*_success_factor`, `cloud_cover_fraction`, `blur_score` now `:unit_interval` in the table, matching the spec.
## Gate
`tools/gate orbital_artifact`: GATE PASS, 73 steps.
## Targeted tests
planning `mix test`: 84 passed. dynamics activity/mission_plan/timeline/manifest tests: 214 passed.
## Oracle
`tools/oracle check`: identical to integration (397 files; known `study_mission_plan_checkout` error only). Schema output unchanged.
## Out-of-scope edits
None.
## Bugs logged
None.
## Decisions logged
DEC-F2c-1.
## Follow-ups
- Constructors now reject out-of-range values for the six newly unit-interval fields.
- `suppressed_activity_types` differs between table (id list) and spec (strings).
