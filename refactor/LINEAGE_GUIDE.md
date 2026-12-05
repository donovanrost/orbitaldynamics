# Lineage guide: migrating report families onto `orbital_lineage`

For the agents of D2a-D2f and D3a. Read [AGENT_GUIDE.md](AGENT_GUIDE.md) first. The pilot families
`link_capacity` and `contact_allocation` are fully migrated; copy their shape.

## Design

### What a family is, and the stages

A *family* is one kind of upstream report (link capacity, contact allocation, station calendar, ...).
Every family passes through the same stages. Each stage has one generic engine in `orbital_lineage`
(`packages/orbital_lineage`, namespace `Orbital.Lineage`, depends on `orbital_artifact` only, names no
family and no campaign term) and one declaration per family.

| stage | old code | engine | declaration module (campaign layer) |
|---|---|---|---|
| `collect` | CR `source_reports/`, CP `*_source_reports` | `Orbital.Lineage.Collect` | `Families.<Family>.Collect` |
| `summary` | CR `source_report_summary/` | `Orbital.Lineage.Summary`, `Aggregate` | `Families.<Family>.Summary` |
| `provenance` | CR `replay_summary/` | `Orbital.Lineage.Provenance`, `Project`, `Flags` | `Families.<Family>.Provenance` |
| `risk` | CP `*_replay_risk` | `Orbital.Lineage.Risk` | `Families.<Family>.Risk` |
| `branches` | CP `*_pressure_branches` | `Orbital.Lineage.Branch` (+ `Rows` for events) | `Families.<Family>.Branches` |
| `risk_context` | RecommendationRiskContext | `Orbital.Lineage.Context` | `Families.<Family>.RiskContext` |
| `review_rows` | OperatorReview rows | `Orbital.Lineage.Rows` | `Families.<Family>.ReviewRows` |
| `handoff_rows` | CadenceImport manifest rows | `Orbital.Lineage.Rows` | `Families.<Family>.HandoffRows` |

`Families` is `OrbitalDynamics.CampaignEvidence.Families` (directory
`packages/orbital_dynamics/lib/orbital_dynamics/campaign_evidence/families/`; it becomes
`Orbital.CampaignEvidence.Families` in `orbital_campaign_evidence`). Layout rule (DEC-D1-1):

- `Families.<Stage>` (`families/<stage>.ex`) is the **stage registry**: `@families %{family_atom => declaration_module}`
  (sorted, one per line) and the stage's public API (`Families.Collect.refresh_reports/2`,
  `Families.Provenance.replay/2`, `Families.Risk.rows/3`, ...). Registries exist for collect, summary,
  provenance, risk, risk_context and handoff_rows.
- `Families.<Family>.<Stage>` (`families/<family>/<stage>.ex`) is the **declaration module**: `declaration/0`
  (or `spec/0`) returning plain data, plus the hook functions that data names.

A stage migration edits its registry and the `families/*/<stage>.ex` files, and the call sites that used the
old modules. It never edits another stage's files. Families are never mentioned by the engine.

### Conventions of the engine

- Entries are `{path, report}` everywhere (one tuple order). `path` is dotted (`mission_state.link_capacity_report[1]`).
- Everything is encoded with `Orbital.Artifact.Encoding.encode_value/1` (string keys, atoms by `Identifier.name`,
  keyword lists to maps, tuples to lists). There is no `:maps` / `:lists` / `:string_keys` choice any more.
- `Orbital.Lineage.Profile` carries the application vocabulary: scopes searched before the container itself
  (`accepted_planning_state`, `mission_state`), wrapping artifact keys (`source_result_artifact`, `result_artifact`) and
  contract (`result_artifact.v1`), review container kinds with their row matchers (`operator_review_package`,
  `cadence_import_manifest`), and the trust-boundary policy. The campaign profile is `Families.Collect.profile/0`.
- A report found inside a wrapping artifact inherits the artifact's trust boundary as `provenance.trust_boundary` through
  `profile.inherit` (`ResultArtifactTrustBoundary.inherit/2`). The planner no longer puts it at the report's top level.
- Hooks are plain functions named by the declaration (`&Reader.fun/1`, `{:fun, f}`, `{:acc, f}`). Never thread them
  through a `callbacks:` keyword list. Declarations are built in functions, not module attributes, when they hold
  anonymous functions (attributes cannot hold them; remote captures `&Mod.f/1` and `{:mfa, m, f, args}` can).
- No `String.to_atom`, no private copies of `Encoding` helpers: call `Orbital.Artifact.Encoding`.

### Stage 1: collect (`Orbital.Lineage.Collect`)

`Collect.reports(profile, container, declaration)` finds a family's reports in a candidate refresh request, in this
order: direct keys (in each profile scope, then the root), wrapping artifacts, review containers whose rows are rebuilt
into a report. `Collect.planner_entries(profile, container, prefix, opts)` finds them in a mission state / prior plan.

```elixir
# families/link_capacity/collect.ex
def declaration do
  %{
    refresh: %{
      direct: ~w(source_link_capacity_report link_capacity_report ...),    # keys per scope; {:paths, [...]} for explicit paths
      artifact_fields: [:artifact, "source_link_capacity_summary", ...],   # :artifact | :artifact_as_is | key | [key path]
      rules: [                                                              # tried in order on each encoded map value
        {:summary, %{count: "station_count", model: "artifact_only_link_capacity_summary", contract: "link_capacity_summary.v1"}},
        {:report, [{:rows, [nil, "link_capacity_report.v1"]}, {:field_in, "source_summary_schema_contract", [...]}]}
        # {:fun, &Hook.report_from_summary/1} for values that need code
      ],
      review: %{type: "link_capacity_review", action: "review_link_capacity", rows_key: "source_link_capacity",
                embedded: ["source_link_capacity"],
                defaults: [{"ground_station_id", ["ground_station_id", "subject_id"]}, ...],
                report: %{fields: %{"schema_contract" => ..., "model" => ...}, counts: [{"x_counts", "x"}]}}
      # optional: build_order: :direct_first, scope_copies: {:drop, ["mission_state"]}, entries: fn path, value -> [entry] end
    },
    planner: %{keys: [...], order: :artifact_major | :key_major, report_keys: [...], summary_keys: [...], summary_embedded: %{}}
  }
end
```

Every `:report` rule's predicate is also the final filter (a report built by any rule must pass one of them).
More declaration options (D2a): `direct: {:groups, [keys, ...]}` (each group per scope in turn); predicates
`{:rows, contracts}`, `{:list, fields}`, `{:contract, cs}`, `{:present, fields}`, `{:keys, fields}`, `{:field_in, f, vs}`,
`{:all, [alt]}` and plain functions (see `Collect.report_predicate/1`); rules `{:as_summary, pred[, prepare]}` (a summary kept
as a report), `{:fun, f}`; `entries: fn path, value -> [entry] end` + `report?:` instead of rules; `inherit:` (a family's own
trust-boundary policy for reports inside artifacts); `also: [source, ...]` (more `direct`/`artifact_fields`/`entries`/`inherit`
sources collected after the first, before review containers); `review:` either the declaration below or a function
`(kind, matcher, path, container) -> entry | [entry] | nil` that rebuilds a report its own way (use `Collect.matching_rows/3`,
`review_rows/3`, `embedded_reports/2`, `with_provenance/2`). Review declarations take `defaults: {key, [row key | {:fun, f}]}`,
`row:` (keep/drop/change a rebuilt row) and `report: %{fields, rows: {key, count_key} | nil, counts: [{field, row key[, :values | fun]}], extra: fn rows, source -> map end}`.
The planner part takes `keys` (default `report_keys`), `report_keys`, `summary_keys`, `summary_embedded`, `order`, `fallback`
(keys also searched in artifacts when stored nowhere directly), `prior_direct`, `prior_self`, `prior_lists` (prior plans only) and the
`Collect.planner_entries/4` options `self: {contract, :inherit | :as_is}`, `suffix`, `transform`, `keep`, `inherit`. A family may
have only a `planner` or only a `refresh` part, and one report kind is one family (`candidate_diff`, `candidate_rejection`, ...).
API of the registry: `Families.Collect.refresh_reports/2`, `mission_state_reports/2,3`, `prior_plan_reports/2`,
`prior_plan_direct_reports/2`, `summaries/3`, `mission_state_summaries/2`, `prior_plan_summaries/2`, `keys/1`,
`candidate_refresh_source_inputs/1` (iterates every declared family; it is itself one of the planner source-input modules).
The planner source-report modules (`CampaignPlanner.*SourceReports`) keep their `pressure_rows` / metadata functions and call the
registry through `CampaignPlanner.SourceEntries`, which only swaps the tuple order to `{report, path}` for their consumers.

### Stage 2: summary (`Orbital.Lineage.Summary`, `Aggregate`)

```elixir
%{prepare: &Report.normalize/1,                       # optional per-report normalisation
  header: %{contract: {:derived, "x_report.v1"} | {:constant, "x_report.v1"},
            trust: %{row: ["trust_boundary", ["provenance", "trust_boundary"], ...], report: [["trust_boundary"], {:list, ["trust_boundaries"]}]},
            source_contracts: [{"field", "x_summary.v1"}]},        # optional
  steps: [{:fields, [{"field", merge_kind, &Reader.fun/1}]},       # readers are domain code, merges are the engine
          {:put, "field", fn reports -> value end}, {:merge, fn fields -> map end}, {:acc, fn fields -> fields end}]}
```

Merge kinds (`Aggregate`): `:sum_count :sum_count_or_nil :sum_number :min_number :count_maps :numeric_maps
:nested_numeric_maps :strings :string_lists :nested_string_lists :numeric_lists :numbers`, and `{:or_empty, kind}` for the
old "present but empty" `[]` / `%{}`. Readers are functions or shorthands (`"key"`, `{:token, key}`, `{:rows, key}`,
`{:rows_token, key}`, `{:tokens, key | fun}`); `Aggregate.table/2` expands `{kind, field}` tables (evidence families).
The header adds `paths`, `contract`, `count`, the three `*_counts` (`counts: false` leaves them out), `trust_boundary_status`,
`trust_boundaries` (`trust: :report | {:report, [{:fun, f}]} | %{row:, report:}`). The `{:routes, field, [{key, source, default}],
directions: field}` step builds per-direction route maps. API: `Families.Summary.input_provenance/1` (the whole refresh),
`Families.Summary.report_input_summary/2`; registry entries are `family => {summary key, :plain | :deduplicated, module}`.
Row-based reports share `Families.SourceRows` (`trust_boundaries/3`, `identity_fields/3`).

### Stage 3: provenance (`Provenance`, `Project`, `Flags`)

Two views of one family summary, both declared in `families/<family>/provenance.ex` and dispatched by the
registry `Families.Provenance` (`replay/2`, `source_report_fields/2,3`, `summary/4`). The concept is called the
*provenance projection*; the artifact fields keep their old names (`..._replay_summary` models and assumptions).

```elixir
%{key: "x_report", name: "x",                      # summary key; token of the model, scope and assumptions
  replay: %{contract: "x_report.v1",               # contract_mode: :any keeps any non-nil contract
            assumptions: ["extra", :import_approval],   # common template + these (see the registry moduledoc)
            steps: [{:copy, [{"field", :integer | :count | :fraction | :number | :map | :strict_map | :nonempty_map | :list | :value}
                             | {"out", how, "field"}]},
                    {:fun, fn summary, fields -> map end}, {:merge, fn summary -> map end}],
            flags: [{:helper, [{:positive, "n"}, ...]}, {"branch_local_x_pressure", [{:flag, :helper}, ...]}]},
  projection: %{prefix: "source_report_x_", identity: true, branch: true,
                flags: ["branch_local_x_pressure", {"suffix", "replay_field"}],
                fields: [{"suffix", op}, {"suffix", op, "summary_field"}]},   # or groups: [...] for correlations
  also: fn source_reports -> map end}                # fields that are not a projection of the summary
```

The header (model, source, contract, counts, paths, trust boundaries, assumptions) is built by the engine. Flag
conditions: `:positive :positive_sum :positive_at :nonempty_list :any_nonempty_list :nonempty_map :any_nonempty_map
:map_except :map_key_prefix :member :present :any_present :true :flag :fun`; atom-named flags are helpers and not
emitted; `{name, conditions, :true_or_nil}` flags are `true` or `nil`. Flags read the header too
(`"source_report_row_count"`). Projection operations: see `Orbital.Lineage.Project` (the summary ops plus
`:all_families_count`, `:counts_by_family`, `:merge_numeric_list_maps`); `branch: true` reads the flags from the candidate
source's own summary when the refresh carries one. A family that does not follow the one-summary shape names its own
`input_fun` (which summary to replay), `replay_fun` (`fn refresh -> map`) and/or `fields_fun` (`fn refresh, source_reports -> map`):
`objective_gap`, `storage_downlink_pressure` (several families at once) and the single-state activity families.
`Families.TimelinePreservation.Provenance` reads operator review *packages as data*; the callers that have an artifact
build them (`CandidateRefresh.TimelinePreservationInput`), so the stage has no operator review dependency.

### Stage 4: risk (`Orbital.Lineage.Risk`)

```elixir
%{gate: [[{:true, "branch_local_x_pressure"}], [{:true, "a"}, {:true, "b"}]],     # every group must hold (any-of inside)
  rows: [%{name: :x, fields: %{"type" => {:const, "..."}, "ids" => {:keys, "counts"}, "n" => {:copy, "n"}}},
         %{name: :y, expand: "ids_by_status", bind: %{expiry: {:found_in, "ids_by_expiry"}},
           skip_unless: {:expiry, ["expired"]},
           fields: %{"id" => :item, "status" => :group, "reason" => {:text, ["... ", :item]}}}]}
```
API: `Families.Risk.rows(family, replay_summary, names \\ :all)`.

Risk declarations also take `suppressed_by` (a `Match` spec over `Families.RiskKinds`), row options `copy: [field]`, `keys: %{out => field}`,
`merge: fun`, ordered `bind: [name: expression]` and the expressions `{:union, _}`, `{:first, _}`, `{:priority, expr, order}`,
`{:if_any_in, exprs, values, then, else}`, `{:tokens, _}`, `{:cond, _, default}`, `{:values, _}`, `{:keys_except, _, _}`,
`{:nested_values, _, _}`, `{:fun, f}` (see `Orbital.Lineage.Risk`). Risk context declarations take `Match` specs
(`%{"scope" => "x"}`, lists of alternatives, `{:in, _}`, `:present`) and `{:first, spec, keys}` sources.

### Stage 5: branches (`Orbital.Lineage.Branch`, `Rows`)

The branch shape and the disambiguation are data (`id`, `label`, `metadata`, `disambiguation` with
`{:first_stable, fields, stable?}` or `{:join, fields}` identities); the event is a `Rows` spec. What counts as
pressure and how contacts / windows / sources are found stays as plain functions of the family module (the genuine
threshold and branch logic that D3a keeps). Pilot: `Families.LinkCapacity.Branches`, `Families.ContactAllocation.Branches`.

### Stage 6: risk context (`Orbital.Lineage.Context`)

```elixir
%{prefix: "x_pressure_", match: %{"feedback_scope" => "x", ["type", "risk_type"] => "downlink_completion_gap"},
  fields: [{"ground_station_ids", "ground_station_id"}, {"source_window_ids", ["source_window_id", "source_window_ids"]}]}
```
API: `Families.RiskContext.context/2`, `context_keys/1`.

### Stages 7 and 8: rows (`Orbital.Lineage.Rows`)

```elixir
%{computed: [{"id", {:text, ["cadence_import:x:", {:first, ["id", {:env, :rank}]}]}},
             {"status", {:call, :adapter_import_status, [{:default, "cadence_import_status", "present"}, "approval_status"]}},
             {"source_review_row", :row}, {"source_review_row_id", "id"}] ++ PolicyFields.computed(),
  passthrough: ["a", "b", ...] ++ PolicyFields.passthrough()}
```
Expressions: `"key" {:key,k} {:first,[e]} {:default,k,v} {:path,[k]} {:const,v} {:env,n} :row {:call,name,[e]} {:fun,f}
{:env_fun,f} {:text,[parts]} {:bound,n} {:from,n,k} {:from_path,n,p} {:map,f,e} {:first_where,f,[e]} {:non_empty,e}`.
`env.bound` holds per-row values the caller computed once (the matched approval policy of a review row). The shared
approval-policy block of review rows is `Families.PolicyFields`. Handoff rows: `Families.HandoffRows.build/3`. Review
rows: `Rows.build(spec, row, %{source:, index:, bound:})` inside the family's `ReviewRows` module.

## Recipe per stage

For every stage, for **every** family in your stage's old directory:

1. Read the old module(s). Separate the *variation* (names, key lists, status tokens, thresholds, templates: data) from the
   *genuine logic* (readers of one report, correlation, thresholds that need code: hooks).
2. If the engine lacks an operation your families need, add it to `orbital_lineage` with a unit test in
   `packages/orbital_lineage/test/orbital/lineage/` (and document it in the engine moduledoc). Keep the engine free of
   family and campaign words; vocabulary goes into the profile or the declaration.
3. Write `families/<family>/<stage>.ex` (declaration plus hooks), add the family to the stage registry
   (`@families`, sorted), and point every call site of the old module at the registry API.
4. Delete the old per-family modules (`git rm`); `git mv` hook-only modules into the family directory and rename them with a
   script under `refactor/scripts/<NODE>/` (see `refactor/scripts/D1/move_*.py`). Fix `alias ... as:` forms: after a move the
   last segment changes.
5. `mix format`, `mix compile --warnings-as-errors`, targeted tests, `tools/oracle check`.

Stage specifics:

- **D2a collect (done)**: all 40+ report kinds are declared (`families/<family>/collect.ex`); both `Collection` modules and
  `Families.Collect.reports_fun/1` are gone. Remaining: the `{report, path}` swap in `CampaignPlanner.SourceEntries` (D3c1 removes
  it when the pressure rows take `{path, report}`), and the hook-only summary-to-report modules (`Families.QualityGate.Summaries`,
  `Families.ProviderCounteroffer.Summaries`, `Families.StationReservation.HoldSummary`), which D2b treats like the summary readers.
- **D2b summary (partial, see `refactor/nodes/D2b.md`)**: field lists of `{field, kind, reader}` are already the declaration; move the readers (`git mv`) into
  `families/<family>/summary/`. `Common.merge_*` become `Orbital.Lineage.Aggregate`; delete `Common.AggregateMaps` & co.
  Correlation modules stay hooks (`{:acc, &Corr.fields/1}`) unless several families share one: then generalise it into the
  engine. `report_from_summary` (summary artifact -> report) is a `{:fun, ...}` collect rule.
- **D2c provenance (done)**: every family declares `families/<family>/provenance.ex`; `CandidateRefresh.ReplaySummary` and the
  `SourceReportSummary.Assembly` tree are gone (`CandidateRefresh.*_replay_summary` call `Families.Provenance.replay/2`;
  `SourceReportSummary.build` merges `Families.Provenance.source_report_fields/2`). Hooks that remain are the genuine
  correlations and row-or-compact fallbacks (station calendar/reservation, contact contention and resolution, validation
  safety case, storage/downlink, objective gap, model acceptance, contact intent).
- **D2d risk (done, see `refactor/nodes/D2d.md`)**: every family with risk rows declares `families/<family>/risk.ex` (`Families.Risk`:
  `rows/3`, `indicators/2`), every family with a recommendation context `families/<family>/risk_context.ex` (`Families.RiskContext`),
  and `Families.RiskKinds` is the one table of indicator kinds (`match?/2`, `count/2`) the score terms count and `suppressed_by` refers to.
  `CampaignPlanner.EventRiskIndicator.declarations/0` is the same row language over a branch event. Hooks that remain: the status
  derivations of freshness, refresh budget and validation safety case, the changed timelines of a publication, the event hooks.
- **D2e feedback**: not an engine stage; one normalization shared by CP and CR (see DAG).
- **D2f review / handoff rows**: the main row builders are `Rows` specs over `PolicyFields`; the synthetic issue rows (unmatched,
  invalid input, resolution) and the summary-derived rows are the next candidates for specs. The `review_rows/5` rebuilders
  in collect are already `review:` declarations.
- **D3a branches**: keep thresholds and relay/contact rules as functions, move field shuffling into `Rows` event specs
  and the branch shape into `Branch` declarations. Remove the remaining callback threading in the fanout/suppression modules.

## Pitfalls

- `Enum |> Aggregate.merge(kind)` is wrong: the signature is `merge(kind, values)`. Use `Aggregate.fields/2`.
- Attributes cannot hold anonymous functions (`cannot escape #Function`): build declarations in a function.
- A hook that returns `nil` is dropped by `compact_map`; a hook that must keep `nil` (the old "nil values are kept" projection
  groups) must be declared in a `groups` step, not through `Provenance.summary/4`.
- Correlations take and return maps with intermediate keys; select the output keys with `select:` after correlating.
- Do not weaken a test. Test failures after the move are usually a changed alias (`as:`), a tuple order (`{path, report}`),
  or a missing atom/string key distinction (reports are string-keyed after encoding).
- The planner flags may be `nil` where the old code put `true`/`false`; compare the oracle, not your intuition.
- Merge-order and `Map.merge` ties in correlation hooks are part of the behaviour: keep the order of the `steps`.

## Verifying

- `tools/gate orbital_artifact orbital_lineage` (compiles with `--warnings-as-errors`, format, test compile, layers, packages).
- Unit tests of the engine: `cd packages/orbital_lineage && mix test` (add one per new operation).
- Targeted tests: from `packages/orbital_dynamics`, every test that mentions your families:
  `rg -l -i "<family>" test | rg "campaign_planner|candidate_refresh|operator_review|cadence_import|recommendation|operational_readiness"`
  then `mix test <files>` (about 1.7K tests for the two pilot families, 8 minutes).
- `tools/oracle check`: the diff against the integration corpus must be empty or declared in `refactor/oracle_expected.md`.
- Count lines: `git diff --stat decomp/integration -- <your old paths>`; report deleted vs added.
