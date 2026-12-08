defmodule Orbital.Bench.ArtifactSpec.CampaignEquivalenceTest do
  @moduledoc """
  Equivalence of the C5f specs (campaign plan search trace, repair, strategy, strategy branch,
  decision-support reports, request lint, quality gate report, optimizer contract) with the
  hand-written contracts they replaced.

  * The derived JSON Schema equals the checked-in `schemas/<name>.schema.json`.
  * The spec validator agrees with the recorded outcomes of the old validators
    (`test/fixtures/equivalence/<name>.json`, recorded by `refactor/scripts/C5f/record_all.sh`
    before the old code was deleted) on every real artifact in `study_results/` and on a
    generated mutation corpus. Tightening on mutations is allowed; see `refactor/SPEC_GUIDE.md`.
  """

  use ExUnit.Case, async: true

  # The two `slow`-tagged snapshots (campaign_repair.v3 ~8 min, campaign_strategy.v4 ~30 min on a
  # development machine, longer under load) need far more than ExUnit's default; two hours is
  # generous headroom. They stay excluded unless `mix test --include slow`.
  @moduletag timeout: 7_200_000

  alias Orbital.Artifact.Spec.Equivalence

  alias Orbital.{
    Replanning.BranchComparisonReportSpec,
    Replanning.CampaignRepairSpec,
    Replanning.CampaignStrategySpec,
    Campaign.Planner.ConstraintReportSpec,
    Campaign.Planner.ObjectiveSatisfactionReportSpec,
    Campaign.Planner.ObjectiveTradeoffReportSpec,
    Campaign.Planner.OptimizerContractSpec,
    Campaign.Planner.PlanSearchTraceSpec,
    Campaign.Planner.QualityGateReportSpec,
    Campaign.Planner.RequestLintSpec,
    Campaign.Planner.ScoreTermReportSpec,
    Replanning.StrategyBranchSpec
  }

  import Orbital.Artifact.TestHelpers

  @fixtures Path.expand("../../../fixtures/equivalence", __DIR__)
  @study_results Path.expand("../../../../study_results", __DIR__)
  @schemas Path.expand("../../../../schemas", __DIR__)

  @allow [{:new_stricter, ~r/^(?!base:)/}]

  # The old trace validator skipped its enum check on `status` while the trace structure was
  # invalid (cascade); the spec derives it, so every corpus entry of the (malformed) fixtures reports one more path.
  defp allow("campaign_plan_search_trace.v1"), do: [{:path_mismatch, ~r/./} | @allow]

  # The spec types `trust_boundaries` / `model_limits` less strictly than the exported schema did
  # (the old validator never checked them, or checked the whole list); same for `risk_indicators[].value`,
  # `provider_counteroffer_negotiation_state` and `requirement_type` (enums wider than the schema's), so some corpus labels of the
  # snapshot no longer exist (`:missing_in_new`).
  defp allow("strategy_branch.v2"),
    do: [
      {:missing_in_new,
       ~r/trust_boundaries|risk_indicators\[0\]\.value|provider_counteroffer_negotiation_state|requirement_type/}
      | @allow
    ]

  defp allow("constraint_report.v1"),
    do: [{:missing_in_new, ~r/model_limits/} | @allow]

  # Fields the spec relaxed to what the producers emit (DEC-C5f-3) have fewer corpus labels than
  # the snapshot: required drops, enum/type/pattern mutations of the relaxed fields.

  defp allow(name) when name in ["campaign_repair.v3", "campaign_strategy.v4"],
    do: [
      {:missing_in_new,
       ~r/source_candidate_activities\[0\]\.(score|score_terms|source_window_id|source_window)|requirement_type|station_calendar_pressure|contact_intent_pressure_statuses|source_candidate_refresh_model_limits|preconditions|provider_counteroffer_negotiation_state|required_observations|risk_indicators|trust_boundaries|label|derived_source/}
      | @allow
    ]

  defp allow(_name), do: @allow

  @specs [
    {"branch_comparison_report.v1", BranchComparisonReportSpec},
    {"campaign_plan_search_trace.v1", PlanSearchTraceSpec},
    {"campaign_repair.v3", CampaignRepairSpec},
    {"campaign_request_lint.v1", RequestLintSpec},
    {"campaign_strategy.v4", CampaignStrategySpec},
    {"constraint_report.v1", ConstraintReportSpec},
    {"objective_satisfaction_report.v1", ObjectiveSatisfactionReportSpec},
    {"objective_tradeoff_report.v1", ObjectiveTradeoffReportSpec},
    {"optimizer_contract.v1", OptimizerContractSpec},
    {"quality_gate_report.v2", QualityGateReportSpec},
    {"score_term_report.v1", ScoreTermReportSpec},
    {"strategy_branch.v2", StrategyBranchSpec}
  ]

  # Repair and strategy artifacts carry `schema_version`, not `schema_contract`.
  defp matcher("campaign_repair.v3", _spec),
    do:
      &(is_map(&1) and &1["schema_version"] == 3 and is_list(&1["activities"]) and
          is_list(&1["deltas"]) and is_map(&1["realized_state_snapshot"]))

  defp matcher("campaign_strategy.v4", _spec),
    do:
      &(is_map(&1) and &1["schema_version"] == 4 and is_list(&1["branches"]) and
          is_map(&1["recommendation"]) and is_map(&1["strategy_policy"]))

  defp matcher(_name, spec), do: &Equivalence.matches?(&1, spec)

  # The strategy artifact is very large; the snapshot was recorded with a smaller corpus.
  defp corpus_opts("campaign_strategy.v4"), do: [max_artifacts: 1, max_mutations: 800]
  defp corpus_opts(_name), do: []

  for {name, spec} <- @specs do
    test "#{name}: derived schema equals the checked-in schema file" do
      name = unquote(name)
      {:ok, derived} = Orbital.Artifact.JsonExport.json_schema(name)
      expected = @schemas |> Path.join("#{name}.schema.json") |> File.read!() |> JSON.decode!()

      assert Equivalence.schema_diff(expected, derived |> JSON.encode!() |> JSON.decode!()) == []
    end

    test "#{name}: the aggregate catalogue resolves to the spec" do
      assert {:ok, unquote(spec), _contract} = Orbital.Artifact.Catalog.fetch(unquote(name))
    end

    # Excluded by default (test_helper.exs); `mix test --include slow` runs the two artifacts whose
    # corpus takes ~30 minutes.
    @tag slow: name in ["campaign_repair.v3", "campaign_strategy.v4"]
    test "#{name}: validator agrees with the recorded old validator" do
      name = unquote(name)
      spec = unquote(spec)
      artifacts = Equivalence.find_artifacts(@study_results, matcher(name, spec))
      assert artifacts != []

      corpus = Equivalence.corpus(spec, artifacts, corpus_opts(name))
      new = Equivalence.outcomes(corpus, Equivalence.contract_issues(spec, name))
      old = @fixtures |> Path.join("#{name}.json") |> Equivalence.read_snapshot!()

      report = Equivalence.compare(old, new, allow: allow(name))

      assert report.unexpected == [], inspect(Enum.take(report.unexpected, 5), limit: 8)
      assert report.total > length(artifacts)

      for {label, outcome} <- new, String.starts_with?(label, "base:") do
        assert outcome["accept"] == old[label]["accept"],
               "real artifact #{label} changed outcome: #{inspect(outcome["issues"])}"
      end

      if Enum.any?(artifacts, &valid_artifact?(&1, contract: name)),
        do: assert_valid_artifact(Enum.find(artifacts, &valid_artifact?(&1, contract: name)))
    end
  end
end
