# orbital_lineage

Namespace `Orbital.Lineage`.

The generic lineage engine: how the reports of an upstream family are collected, summarised, projected, turned into risks, branches, review rows and handoff rows. A family is described as data by the package that owns it; this package knows no family.

## Writing a family

A family is one kind of upstream report (link capacity, contact allocation, ...). Every family passes through the same stages. Each stage has one generic engine here and one declaration per family, written as plain data plus hook functions, in the package that owns the family (today `orbital_campaign_evidence`, under `Families.<Family>.<Stage>`).

| stage | engine | declares |
|---|---|---|
| collect | `Collect` | where a family's reports are found in a refresh request, mission state or prior plan |
| summary | `Summary`, `Aggregate` | header, per-field readers and merge kinds |
| provenance | `Provenance`, `Project`, `Flags` | the replay summary and its projection into source-report fields |
| risk | `Risk` | gates and risk rows |
| branches | `Branch`, `Rows` | branch shape, disambiguation, event rows |
| risk context | `Context` | recommendation context matches and fields |
| review / handoff rows | `Rows` | row computed fields and passthroughs |

`Families.<Stage>` is the stage registry (`@families %{family_atom => declaration_module}`, sorted) and the stage's public API. `Families.<Family>.<Stage>` is the declaration module: `declaration/0` (or `spec/0`) returning data, plus the hook functions the data names. A stage change edits its registry and declarations only, and the engine never names a family or a campaign term; vocabulary goes into `Lineage.Profile` (scopes searched, wrapping artifact keys, review container kinds, trust-boundary policy) or the declaration.

Conventions:
- Entries are `{path, report}` everywhere; `path` is dotted (`mission_state.link_capacity_report[1]`).
- Everything is encoded with `Orbital.Artifact.Encoding.encode_value/1` (string keys); never `String.to_atom`, never private copies of encoding helpers.
- Hooks are plain functions (`&Reader.fun/1`, `{:fun, f}`, `{:acc, f}`), not `callbacks:` keyword lists. Declarations holding anonymous functions are built in functions, because module attributes cannot hold them (remote captures and `{:mfa, m, f, args}` can).
- A report found inside a wrapping artifact inherits the artifact's trust boundary as `provenance.trust_boundary` through `profile.inherit`.

Per stage, separate the variation (names, key lists, status tokens, thresholds, templates: data) from the genuine logic (readers of one report, correlations, thresholds that need code: hooks). If the engine lacks an operation, add it here with a unit test in `test/orbital/lineage/` and document it in the module doc.

- **Collect**: `Collect.reports(profile, container, declaration)` searches direct keys (per profile scope, then the root), wrapping artifacts, then review containers whose rows are rebuilt into a report; `Collect.planner_entries/4` searches mission state and prior plans. A declaration has a `refresh` part (`direct`, `artifact_fields`, `rules`, `review`) and/or a `planner` part (`keys`, `report_keys`, `summary_keys`, `order`). Rules are tried in order on each encoded map value: `{:summary, ...}`, `{:report, predicates}`, `{:as_summary, pred}`, `{:fun, f}`; every `:report` predicate is also the final filter. Predicates: `{:rows, contracts}`, `{:list, fields}`, `{:contract, cs}`, `{:present, fields}`, `{:keys, fields}`, `{:field_in, f, vs}`, `{:all, alts}` or a function (`Collect.report_predicate/1`).
- **Summary**: `%{prepare:, header:, steps:}`. Steps are `{:fields, [{field, merge_kind, reader}]}`, `{:put, ...}`, `{:merge, ...}`, `{:acc, ...}`, `{:routes, ...}`. Merge kinds live in `Aggregate` (`:sum_count`, `:sum_number`, `:min_number`, `:count_maps`, `:numeric_maps`, `:strings`, `:string_lists`, ... and `{:or_empty, kind}`); the signature is `Aggregate.merge(kind, values)`. Readers are functions or shorthands (`"key"`, `{:token, key}`, `{:rows, key}`, `{:tokens, key | fun}`). Domain code is the readers; merging is the engine.
- **Provenance**: two views of one summary, `replay` (contract, assumptions, `steps` of `{:copy, ...}` / `{:fun, ...}` / `{:merge, ...}`, `flags`) and `projection` (prefix, `identity`, `branch`, `flags`, `fields`). Flag conditions are listed in `Orbital.Lineage.Flags`; atom-named flags are helpers and not emitted. A family that does not follow the one-summary shape names its own `input_fun`, `replay_fun` and/or `fields_fun`. A hook that returns `nil` is dropped by `compact_map`; one that must keep `nil` belongs in a `groups` step.
- **Risk**: `%{gate: [...], rows: [%{name:, fields:}, ...]}` with expressions such as `{:const, _}`, `{:keys, _}`, `{:copy, _}`, `{:union, _}`, `{:cond, ...}`, `{:fun, f}` (see `Orbital.Lineage.Risk`). `suppressed_by` refers to the shared table of indicator kinds.
- **Branches**: branch shape and disambiguation are data (`id`, `label`, `metadata`, `disambiguation`); the event is a `Rows` spec. What counts as pressure and how contacts, windows and sources are found stay plain functions of the family module.
- **Risk context**: `%{prefix:, match:, fields:}` with `Match` specs.
- **Rows**: `%{computed: [...], passthrough: [...]}` with expressions `"key"`, `{:first, [e]}`, `{:default, k, v}`, `{:path, [k]}`, `{:const, v}`, `{:call, name, [e]}`, `{:text, parts}`, `{:bound, n}`, `{:fun, f}` and more (`Orbital.Lineage.Rows`). Row builders call `Rows.build(spec, row, %{source:, index:, bound:})`.

Pitfalls:
- Correlation hooks take and return maps with intermediate keys; select output keys with `select:` afterwards. Keep the order of `steps`: merge order and `Map.merge` ties are part of the behaviour.
- Reports are string-keyed after encoding; tuple order and atom/string keys are the usual cause of failures after moving a stage.
- Planner flags may be `nil` where older code put `true`/`false`.

## Main modules

- `Orbital.Lineage` and `Lineage.Profile` (the vocabulary an engine run is parameterised with)
- `Orbital.Lineage.Collect`, `Summary`, `Project`, `Provenance`, `Risk`, `Context`, `Branch`, `Rows`
- `Orbital.Lineage.Match`, `Flags`, `Aggregate`: declarative helpers

## Workspace dependencies

`orbital_artifact`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

None registered or consumed.

## Tests

```sh
tools/gate orbital_lineage
cd packages/orbital_lineage && mix test
```
