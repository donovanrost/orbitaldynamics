defmodule Orbital.Replanning.ArtifactSpec.CandidateRefreshEquivalenceTest do
  @moduledoc """
  Equivalence of the C5e specs (candidate refresh, candidate rows and reports, realized
  feedback, plan delta) with the hand-written contracts they replaced.

  * The derived JSON Schema equals the checked-in `schemas/<name>.schema.json`.
  * The spec validator agrees with the recorded outcomes of the old validator
    (`test/fixtures/equivalence/<name>.json`) on every real artifact in `study_results/` and on
    a generated mutation corpus. Tightening on mutations is allowed; see `refactor/SPEC_GUIDE.md`.
  """

  use ExUnit.Case, async: true

  alias Orbital.Artifact.Spec.Equivalence

  alias Orbital.{
    Replanning.PlanDeltaSpec,
    Campaign.Planner.RealizedActivitySpec,
    Campaign.Planner.RealizedStateSnapshotSpec
  }

  alias Orbital.{
    Campaign.CandidateRefresh.CandidateActivitySpec,
    Campaign.CandidateRefresh.CandidateDiffReportSpec,
    Campaign.CandidateRefresh.CandidateDiffRowSpec,
    Campaign.CandidateRefresh.CandidateRefreshExecutionSpec,
    Campaign.CandidateRefresh.CandidateRefreshSpec,
    Campaign.CandidateRefresh.CandidateRejectionReportSpec,
    Campaign.CandidateRefresh.FreshnessReportSpec,
    Replanning.CandidateRefresh.InvalidatedCandidateSpec,
    Campaign.CandidateRefresh.RefreshBudgetReportSpec,
    Campaign.CandidateRefresh.RefreshedWindowSpec,
    Campaign.CandidateRefresh.RemainingHorizonSpec,
    Campaign.CandidateRefresh.SourceWindowLineageSpec
  }

  import Orbital.Artifact.TestHelpers

  @fixtures Path.expand("../../../fixtures/equivalence", __DIR__)
  @study_results Path.expand("../../../../study_results", __DIR__)
  @schemas Path.expand("../../../../schemas", __DIR__)

  @allow [{:new_stricter, ~r/^(?!base:)/}]

  @specs [
    {"candidate_activity.v2", CandidateActivitySpec},
    {"candidate_diff_report.v1", CandidateDiffReportSpec},
    {"candidate_diff_row.v1", CandidateDiffRowSpec},
    {"candidate_refresh.v2", CandidateRefreshSpec},
    {"candidate_refresh_execution.v1", CandidateRefreshExecutionSpec},
    {"candidate_rejection_report.v2", CandidateRejectionReportSpec},
    {"freshness_report.v1", FreshnessReportSpec},
    {"invalidated_candidate.v1", InvalidatedCandidateSpec},
    {"plan_delta.v2", PlanDeltaSpec},
    {"realized_activity.v1", RealizedActivitySpec},
    {"realized_state_snapshot.v2", RealizedStateSnapshotSpec},
    {"refresh_budget_report.v1", RefreshBudgetReportSpec},
    {"refreshed_window.v1", RefreshedWindowSpec},
    {"remaining_horizon.v1", RemainingHorizonSpec},
    {"source_window_lineage.v1", SourceWindowLineageSpec}
  ]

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

    test "#{name}: validator agrees with the recorded old validator" do
      name = unquote(name)
      spec = unquote(spec)
      artifacts = Equivalence.find_artifacts(@study_results, &Equivalence.matches?(&1, spec))
      assert artifacts != []

      corpus = Equivalence.corpus(spec, artifacts)
      new = Equivalence.outcomes(corpus, Equivalence.contract_issues(spec, name))
      old = @fixtures |> Path.join("#{name}.json") |> Equivalence.read_snapshot!()

      report = Equivalence.compare(old, new, allow: @allow)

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
