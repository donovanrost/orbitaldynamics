# F2a Activity facets, introduction
Status: PARTIAL (struct split, synonym collapse, table-derived validation and compat layer done; nested JSON deliberately deferred to F2c, DEC-F2a-3)
## What changed
- `OrbitalDynamics.Activity` (planning) went from 4332 to ~1445 lines. The 226-field struct is now a core of 28 fields plus five facet structs `contact`, `link`, `resource`, `observation`, `thermal_pointing` (`Activity.Contact|Link|Resource|Observation|ThermalPointing`, 32/45/21/40/32 fields). Field to facet table: DEC-F2a-1 in `refactor/DECISIONS.md` (full field lists).
- New `Activity.Facets` (`activity/facets.ex`, ~560 lines, of which ~190 are the field table): one `name: {kind, options}` table drives the struct defaults, option validation (`build!/2`), map decoding and coercion with input aliases (`decode!/2`), the flat codec (`to_flat/2`) and the accessors. `common_fields!` (1.2K lines) and `common_opts_from_map!` (1K lines) are replaced by a 40-line core validator plus the engine.
- Synonym collapse: 26 synonym fields folded into 10 canonical fields (table in DEC-F2a-2); synonyms stay accepted as input names and by `get/put`; `to_map` emits only the canonical key.
- Compat layer (temporary, F2c deletes): `Activity.get/2`, `Activity.put/3` (flat name, synonyms resolve), `Activity.to_map/1`, `to_artifact_map/1`, `from_map!/1` (flat codec, JSON unchanged apart from collapsed synonym keys).
- `PreconditionSummary` reads `activity.resource.*` directly.
- `capabilities().preserved_fields` = core names followed by every flat name from the table (canonical and synonym), deterministic order (a `Map.keys` order is not stable across VM boots); `study_results/capability_catalog_v1.json` regenerated.
- Tests: new `orbital_planning/test/.../activity/facets_test.exs` (6 tests: agreement with the `planned_activity.v1` spec types/ranges, single declaration, synonyms, get/put, codec round trip, validation messages). Existing tests adjusted for the collapse: `activity_test.exs` (struct patterns grouped by facet, `Activity.get`, collapsed-key expectations), `mission_plan_test.exs` (patterns), `study/manifest_test.exs` (`attitude_*` and synonym keys of mission-plan activity maps), `timeline_test.exs` (attitude activity context keys), `strategy_timeline_diff_downlink_pressure_test.exs` (two tests: canonical context keys).
- Scripts (replayable): `refactor/scripts/F2a/{field_table.json, convert_field_access.py, group_struct_patterns.py, update_activity_tests.py, update_manifest_test.py}`.
## Compat call sites for F2b
`Activity.get/put` call sites after this node: orbital_dynamics 20 (all in `test/orbital_dynamics/activity_test.exs`), every other package 0. No library consumer read facet fields from the struct (they use string-keyed rows or `Activity.to_map`); the only library code that did was `Activity.PreconditionSummary`, now on facet access. Consumers still depending on the flat codec: `orbital_dynamics.ex` facade (`from_map!`/`to_artifact_map`, 44 sites), `Activity.Normalize.activity_to_map`, `timeline_feedback.ex`, `orbital_studies` (`mission_plan.ex` `to_map`; `manifest/activity_input.ex` and `activity_schema.ex` build constructor option lists with flat names). Library call sites of the codec (`Activity.from_map!/to_map/to_artifact_map` and the `mission_plan_activity_*` facade): orbital_dynamics 94, orbital_planning 1, orbital_studies 1.
## Gate
`tools/gate orbital_artifact`: GATE PASS, 73 steps.
## Targeted tests
- `packages/orbital_planning`: `mix test`: 85 passed.
- `packages/orbital_dynamics`: the 110 test files that mention a synonym key (plus activity/mission_plan/timeline/manifest/capabilities tests): 1086 run, 1085 passed; failures only `campaign_contact_intents_test.exs:9` (BUG-INT-6, known). `activity_test.exs`, `mission_plan_test.exs`, `timeline_test.exs`, `study/manifest_test.exs`, `capabilities_test.exs`: all pass. The remaining ~650 dynamics files that mention activity/timeline/candidate only by name were not run end-to-end (a full run did not finish in reasonable time; see Follow-ups).
## Oracle
`tools/oracle check`: identical to integration (397 files; only the known `study_mission_plan_checkout` error). No corpus artifact carries a synonym key. Declared in `oracle_expected.md`: collapsed synonym keys in flat activity maps, `preserved_fields` order, catalog fixture.
## Out-of-scope edits
`study_results/capability_catalog_v1.json` regenerated (preserved_fields order); expectations in dynamics tests listed above.
## Bugs logged
None new. BUG-INT-6 still fails (`campaign_contact_intents_test.exs:9`).
## Decisions logged
DEC-F2a-1 (facets, table-derived rather than Spec-derived validation), DEC-F2a-2 (synonym table), DEC-F2a-3 (JSON stays flat; nested switch to F2c).
## Follow-ups / notes for downstream nodes
- JSON is still flat. F2b should make `Normalize` and the rows facet-shaped; F2c then switches the codec to nested facets with version bumps (`planned_activity.v1`, the `activity_context` fragment copied into ~14 specs, timeline/candidate/campaign rows) and declares it.
- `activity.ex` is still ~1.4K lines (capabilities ~300, lifecycle helpers ~350, constructors, helpers); the lifecycle helpers could move into `Activity.Lifecycle` once consumers use facets.
- Core `dependencies` vs `dependency_activity_ids` (and `exclusive_with_*`) are near-synonyms left unchanged (DEC-F2a-1).
- Validation of list kinds now always normalizes (comma strings to lists, same as the old `*_input!` helpers); previously 12 validate-only list fields kept the raw value when set through constructor options.
- Error wording for facet fields set via `attitude_*` now names the canonical `pointing_*` field.
