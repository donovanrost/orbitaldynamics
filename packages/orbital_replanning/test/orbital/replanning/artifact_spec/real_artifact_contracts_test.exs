defmodule Orbital.Replanning.ArtifactSpec.RealArtifactContractsTest do
  @moduledoc """
  Contract tests of the candidate-refresh, realized-feedback, plan-delta, operator-review,
  readiness and strategy-recommendation specs, on the real artifacts in `study_results/`.

  * The aggregate catalogue resolves each contract to its spec and agrees with it on every real
    artifact; at least one real artifact is valid.
  * Every single-field breakage of a real artifact is rejected
    (`Orbital.Artifact.Spec.Mutations`).
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Mutations
  alias Orbital.Campaign.Validation.Level5ContractFixtures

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

  alias Orbital.Replanning.StrategyRecommendationSpec
  alias Orbital.Review.HandoffManifest.ManifestSpec

  alias Orbital.Campaign.OperationalReadiness.{
    ExecutionBoundarySummarySpec,
    GateSummarySpec,
    ImportEligibilitySummarySpec,
    QualityGateImportReadinessSummarySpec,
    QualityGateOperatorTrainingSummarySpec,
    QualityGateSchemaValidationSummarySpec,
    QualityGateSummarySpec,
    QualityGateUnavailableResourceSummarySpec
  }

  alias Orbital.{
    Campaign.OperatorReview.ExecutionReportSpec,
    Replanning.OperatorReview.PackageSpec
  }

  @study_results Path.expand("../../../../study_results", __DIR__)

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
    {"source_window_lineage.v1", SourceWindowLineageSpec},
    {"scheduler_handoff_manifest.v2", ManifestSpec},
    {"execution_report.v1", ExecutionReportSpec},
    {"operational_execution_boundary_summary.v2", ExecutionBoundarySummarySpec},
    {"operational_import_eligibility_summary.v2", ImportEligibilitySummarySpec},
    {"operational_quality_gate_import_readiness_summary.v2",
     QualityGateImportReadinessSummarySpec},
    {"operational_quality_gate_operator_training_summary.v2",
     QualityGateOperatorTrainingSummarySpec},
    {"operational_quality_gate_schema_validation_summary.v2",
     QualityGateSchemaValidationSummarySpec},
    {"operational_quality_gate_summary.v2", QualityGateSummarySpec},
    {"operational_quality_gate_unavailable_resource_summary.v2",
     QualityGateUnavailableResourceSummarySpec},
    {"operational_readiness_gate_summary.v2", GateSummarySpec},
    {"operational_readiness_report.v2", Orbital.Campaign.OperationalReadiness.ReportSpec},
    {"operator_review_package.v2", PackageSpec},
    {"strategy_recommendation.v2", StrategyRecommendationSpec},
    {"timeline_feedback_report.v2", Orbital.Replanning.TimelineFeedback.ReportSpec}
  ]

  setup_all do
    found =
      Mutations.find_artifacts_by(
        @study_results,
        Map.new(@specs, fn {name, spec} -> {name, &Mutations.matches?(&1, spec)} end)
      )

    {:ok, artifacts: Map.update!(found, "candidate_refresh_execution.v1", &producer_fixture/1)}
  end

  # `study_results/` holds only registry rows for `candidate_refresh_execution.v1`; the
  # execution evidence the candidate refresh runner produces stands in.
  defp producer_fixture(_registry_rows),
    do: [Level5ContractFixtures.candidate_refresh_execution_fixture()]

  for {name, spec} <- @specs do
    test "#{name}: the catalogue resolves the spec and agrees with it on real artifacts",
         %{artifacts: artifacts} do
      name = unquote(name)
      spec = unquote(spec)
      assert {:ok, ^spec, _contract} = Orbital.Artifact.Catalog.fetch(name)

      # Some study fixtures are deliberately malformed; the resolver must agree either way.
      real = Map.fetch!(artifacts, name)
      assert real != []

      for artifact <- real do
        assert valid_artifact?(artifact, contract: name) == (spec.issues(artifact, "$") == [])
      end

      assert Enum.any?(real, &valid_artifact?(&1, contract: name))
    end

    test "#{name}: every single-field breakage of a real artifact is rejected",
         %{artifacts: artifacts} do
      result = Mutations.check(unquote(spec), Map.fetch!(artifacts, unquote(name)))
      assert result.survivors == [], inspect(Enum.take(result.survivors, 5), limit: 8)
      assert result.base != :none
      assert result.total > 0
    end
  end
end
