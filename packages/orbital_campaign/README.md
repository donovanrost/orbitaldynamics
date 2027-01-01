# orbital_campaign

Namespace `Orbital.Campaign`.

The campaign planner for LEO constellation studies and its report families: the deterministic planner, hard-feasibility and constraint evaluation, candidate refresh (`candidate_refresh.v2`), and the campaign-side study manifest and result sections. Largest by module count because it owns the per-artifact contract modules of the campaign families.

Mix builds the [hard-feasibility adapter](native/feasibility/) with Rust
1.91 or later. Campaign validates evidence before batching numerical
checks. The feasibility library converts link capacity from bits to decimal MB
with the [portable recorder](../../crates/orbital_data_storage_recorder/src/lib.rs).
See [units, replay and rollback](../../docs/rust.md#campaign-feasibility)
and the [standalone example](../../examples/campaign_feasibility_consumer/README.md).

Mix also builds the [strategy adapter](native/strategy/) for
[ordered branch scoring](../../docs/rust.md#strategic-branch-scoring).
See the [external caller](../../examples/campaign_strategy_consumer/README.md).

## Main modules

- `Orbital.Campaign.Planner` (and `Planner.HardFeasibility`, `Planner.GreedyOptimizerContract`)
- `Orbital.Campaign.Constraint` behaviour and `Constraints.*`
- `Orbital.Campaign.CandidateRefresh`
- `Orbital.Campaign.ResultArtifactExtension`, `CandidateRefresh.ManifestSection`
- `Orbital.Campaign.Evidence.*`: the evidence code only campaign uses (candidate diff report, feedback source readers, source-window lineage, source-report summary dispatch)

## Workspace dependencies

`orbital_campaign_evidence`, `orbital_optimization`, `orbital_review`, `orbital_studies`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Campaign.ArtifactCatalog`, the contract modules this package owns.
- Provides `:study_result_artifact_extensions`: `Orbital.Campaign.ResultArtifactExtension`.
- Provides `:study_manifest_sections`: `Orbital.Campaign.CandidateRefresh.ManifestSection`.

## Tests

```sh
tools/gate orbital_campaign
cd packages/orbital_campaign && mix test
```

Use `Orbital.Campaign.Planner.data_budget(plan, policy)` to reduce the selected plan and its resource projection into a standalone [data budget](../orbital_data_storage/README.md). The interval ledger models known-duration collections uniformly and preserves instantaneous effects.

A scoring policy can select `"contact_window_policy": "inner"` when its access events
carry covariance margins. The contact uses the inner interval for timing, duration and
throughput. The source window records the nominal times and producing margins. An empty or
existence-uncertain inner window produces no contact candidate. Selecting the inner
policy for an access event without margins raises `MissingWindowMarginsError` with the
scenario and station identifiers. The default policy uses nominal times.

## Ingest execution feedback

Pin the same planned activities that will be reconciled before exporting a
scheduler handoff. Each JSON Lines record follows `realized_activity.v2`.

```elixir
manifest = Orbital.Review.HandoffManifest.pin_plan(manifest, activities)
reopen = fn -> File.stream!(path, 65_536) end
{:ok, summary, count} =
  Orbital.Campaign.FeedbackInput.reduce(activities, manifest, reopen, 0,
    fn _row, count -> count + 1 end)
```

Bound rows repeat the manifest's `manifest_id` and `plan_revision`, the row's
`id` as `handoff_row_id`, and its `activity_id` as `planned_activity_id`.
Use `completed`, `partial` or `failed` with ordered `actual_starts_at_s` and
`actual_ends_at_s` in the plan's time basis. Omit both for `missed`, `canceled`
or `rejected`. Include `completed_fraction` for partial work. Optional
`deviations` contain a stable `kind` and optional free-text `detail`.

The first pass validates and indexes the delivery. The second checks each
line digest and emits groups at their last occurrence, then planned-only rows
in key order. Use a pure sink. A changed file can invalidate earlier callbacks.
Delivery errors return `{:error, %{line: line, pointer: pointer, reason: reason, message: message}}`.
Manifest validation and stale plan errors identify `source: :manifest` and a JSON Pointer in the manifest, without a delivery line.
Memory includes the plan, index, digests, open duplicate groups and output.
The summary can grow with the number of distinct observation sources.
